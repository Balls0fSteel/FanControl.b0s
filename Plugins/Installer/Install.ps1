<#
.SYNOPSIS
    Installs, updates or removes the FanControl.b0s plugins.

.DESCRIPTION
    Double-click Install.cmd to get a window: it finds FanControl, lists the plugins in this package,
    and installs the ticked ones / removes the unticked ones that are installed.
    FanControl is closed while files are copied and started again afterwards.

    Command-line use (no window):
        Install.ps1 -NoGui                                  install / update every plugin in the package
        Install.ps1 -NoGui -Install FanControl.LoadPower    install / update the named plugins
        Install.ps1 -NoGui -Uninstall FanControl.LoadPower  remove the named plugins
    Add -FanControlPath "D:\Apps\FanControl" if FanControl isn't found automatically,
    and -NoRestart to leave FanControl closed afterwards.
#>
[CmdletBinding()]
param(
    [string]$FanControlPath,
    [string[]]$Install = @(),
    [string[]]$Uninstall = @(),
    [switch]$NoGui,
    [switch]$NoRestart,
    # Internal: build the window without showing it (used by CI).
    [switch]$SmokeTestGui
)

$ErrorActionPreference = 'Stop'

# "-Install a,b" arrives as one string when run through -File: split it.
$Install = @($Install | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$Uninstall = @($Uninstall | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

# ---------------------------------------------------------------- elevation

function Test-Admin {
    $principal = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not $SmokeTestGui -and -not (Test-Admin)) {
    # FanControl runs elevated and usually lives in Program Files: closing it and writing there needs admin.
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    if (-not $NoGui) { $argList += @('-WindowStyle', 'Hidden') }
    $argList += @('-File', "`"$PSCommandPath`"")
    if ($FanControlPath) { $argList += @('-FanControlPath', "`"$FanControlPath`"") }
    if ($Install.Count) { $argList += @('-Install', ($Install -join ',')) }
    if ($Uninstall.Count) { $argList += @('-Uninstall', ($Uninstall -join ',')) }
    if ($NoGui) { $argList += '-NoGui' }
    if ($NoRestart) { $argList += '-NoRestart' }

    try {
        $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList -Wait -PassThru
        exit $p.ExitCode
    }
    catch {
        Write-Host 'Administrator rights are needed to install plugins into FanControl. Nothing was changed.'
        exit 1
    }
}

# ---------------------------------------------------------------- logging

$script:LogBox = $null

function Write-Log([string]$Message) {
    if ($script:LogBox) {
        $script:LogBox.AppendText($Message + [Environment]::NewLine)
        [System.Windows.Forms.Application]::DoEvents()
    }
    else {
        Write-Host $Message
    }
}

# ---------------------------------------------------------------- package contents

function Get-FileVersion([string]$Path) {
    if (Test-Path -LiteralPath $Path) { return (Get-Item -LiteralPath $Path).VersionInfo.FileVersion }
    return $null
}

function Get-PackagePlugins {
    $source = Join-Path $PSScriptRoot 'plugins'
    if (-not (Test-Path -LiteralPath $source)) { return @() }

    $result = @()
    foreach ($folder in Get-ChildItem -LiteralPath $source -Directory | Sort-Object Name) {
        $manifestPath = Join-Path $folder.FullName 'plugin.json'
        if (-not (Test-Path -LiteralPath $manifestPath)) { continue }

        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        $files = @($manifest.files)
        $result += [pscustomobject]@{
            Id          = $folder.Name
            Name        = [string]$manifest.name
            Description = [string]$manifest.description
            Files       = $files
            Settings    = [string]$manifest.settings
            SourceDir   = $folder.FullName
            Version     = Get-FileVersion (Join-Path $folder.FullName $files[0])
        }
    }
    return $result
}

# ---------------------------------------------------------------- finding FanControl

function Test-FanControlDir([string]$Dir) {
    if (-not $Dir) { return $false }
    try { return Test-Path -LiteralPath (Join-Path $Dir 'FanControl.exe') -PathType Leaf }
    catch { return $false }
}

function Get-FanControlServices {
    return @(Get-CimInstance -ClassName Win32_Service -ErrorAction SilentlyContinue |
        Where-Object { $_.PathName -match 'FanControl' })
}

function Get-ServiceDir($Service) {
    $path = [string]$Service.PathName
    $exe = $null
    if ($path -match '^\s*"([^"]+)"') { $exe = $Matches[1] }
    elseif ($path -match '^\s*(.+?\.exe)') { $exe = $Matches[1] }
    if ($exe) { return (Split-Path -Parent $exe).TrimEnd('\') }
    return $null
}

function Find-FanControl {
    $candidates = New-Object System.Collections.Generic.List[string]

    # 1. A running FanControl (GUI or service).
    foreach ($proc in @(Get-Process -Name 'FanControl', 'FanControl.Service' -ErrorAction SilentlyContinue)) {
        if ($proc.Path) { $candidates.Add((Split-Path -Parent $proc.Path)) }
    }
    foreach ($svc in Get-FanControlServices) {
        $dir = Get-ServiceDir $svc
        if ($dir) { $candidates.Add($dir) }
    }

    # 2. The installer's uninstall entry.
    $uninstallKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($key in $uninstallKeys) {
        foreach ($entry in @(Get-ItemProperty -Path $key -ErrorAction SilentlyContinue)) {
            $name = [string]$entry.DisplayName
            if ($name -notlike 'Fan Control*' -and $name -notlike 'FanControl*') { continue }
            if ($entry.InstallLocation) { $candidates.Add(([string]$entry.InstallLocation).Trim('"')) }
            if ($entry.DisplayIcon) {
                $icon = (([string]$entry.DisplayIcon).Trim('"') -replace ',\s*-?\d+$', '').Trim('"')
                if ($icon) { $candidates.Add((Split-Path -Parent $icon)) }
            }
        }
    }

    # 3. Usual places (installer, Scoop, Chocolatey, portable).
    $candidates.Add((Join-Path $env:ProgramFiles 'FanControl'))
    $candidates.Add((Join-Path $env:ProgramFiles 'Fan Control'))
    if (${env:ProgramFiles(x86)}) { $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'FanControl')) }
    if ($env:LOCALAPPDATA) { $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\FanControl')) }
    if ($env:USERPROFILE) {
        $candidates.Add((Join-Path $env:USERPROFILE 'scoop\apps\fancontrol\current'))
        $candidates.Add((Join-Path $env:USERPROFILE 'Desktop\FanControl'))
        $candidates.Add((Join-Path $env:USERPROFILE 'Downloads\FanControl'))
    }
    if ($env:ProgramData) { $candidates.Add((Join-Path $env:ProgramData 'chocolatey\lib\fancontrol\tools')) }
    $candidates.Add('C:\FanControl')

    foreach ($candidate in $candidates) {
        if (Test-FanControlDir $candidate) { return (Resolve-Path -LiteralPath $candidate).ProviderPath.TrimEnd('\') }
    }
    return $null
}

# ---------------------------------------------------------------- state and changes

function Get-PluginState($Plugin, [string]$PluginsDir) {
    $present = 0
    $same = 0
    foreach ($file in $Plugin.Files) {
        $target = Join-Path $PluginsDir $file
        if (-not (Test-Path -LiteralPath $target)) { continue }
        $present++
        $source = Join-Path $Plugin.SourceDir $file
        if ((Get-FileHash -LiteralPath $target).Hash -eq (Get-FileHash -LiteralPath $source).Hash) { $same++ }
    }
    if ($present -eq 0) { return 'NotInstalled' }
    if ($same -eq $Plugin.Files.Count) { return 'Current' }
    return 'Outdated'
}

# $Wanted: plugin id -> $true (install/update) or $false (remove). Plugins not in it are left alone.
function Get-ChangePlan([string]$Dir, [hashtable]$Wanted) {
    $pluginsDir = Join-Path $Dir 'Plugins'
    $toInstall = @()
    $toRemove = @()
    foreach ($plugin in $script:Plugins) {
        if (-not $Wanted.ContainsKey($plugin.Id)) { continue }
        $state = Get-PluginState $plugin $pluginsDir
        if ($Wanted[$plugin.Id] -and $state -ne 'Current') { $toInstall += $plugin }
        elseif (-not $Wanted[$plugin.Id] -and $state -ne 'NotInstalled') { $toRemove += $plugin }
    }
    return [pscustomobject]@{ Install = $toInstall; Remove = $toRemove }
}

function Get-RunningFanControl([string]$Dir) {
    $Dir = $Dir.TrimEnd('\')
    $procs = @(Get-Process -Name 'FanControl', 'FanControl.Service' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and ((Split-Path -Parent $_.Path) -eq $Dir) })
    $services = @(Get-FanControlServices | Where-Object { $_.State -eq 'Running' -and (Get-ServiceDir $_) -eq $Dir })
    return [pscustomobject]@{
        Processes = $procs
        Services  = $services
        GuiWasUp  = [bool](@($procs | Where-Object { $_.ProcessName -eq 'FanControl' }).Count)
        Any       = [bool]($procs.Count + $services.Count)
    }
}

function Stop-FanControl($Running) {
    foreach ($svc in $Running.Services) {
        Write-Log "Stopping service $($svc.Name)..."
        Stop-Service -Name $svc.Name -Force
    }
    foreach ($proc in $Running.Processes) {
        if ($proc.HasExited) { continue }
        Write-Log "Closing $($proc.ProcessName) (PID $($proc.Id))..."
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
    foreach ($proc in $Running.Processes) {
        try { [void]$proc.WaitForExit(15000) } catch { }
    }
}

function Start-FanControl([string]$Dir, $Running) {
    foreach ($svc in $Running.Services) {
        Write-Log "Starting service $($svc.Name)..."
        Start-Service -Name $svc.Name
    }
    if ($Running.GuiWasUp) {
        Write-Log 'Starting FanControl...'
        Start-Process -FilePath (Join-Path $Dir 'FanControl.exe') -WorkingDirectory $Dir
    }
}

# Files can stay locked for a moment after FanControl exits.
function Invoke-WithRetry([scriptblock]$Action) {
    for ($attempt = 1; ; $attempt++) {
        try { & $Action; return }
        catch {
            if ($attempt -ge 20) { throw }
            Start-Sleep -Milliseconds 500
        }
    }
}

function Invoke-Changes([string]$Dir, $Plan, [bool]$Restart) {
    $pluginsDir = Join-Path $Dir 'Plugins'
    $running = Get-RunningFanControl $Dir
    if ($running.Any) { Stop-FanControl $running }

    try {
        foreach ($plugin in $Plan.Install) {
            Write-Log "Installing $($plugin.Name) $($plugin.Version)..."
            if (-not (Test-Path -LiteralPath $pluginsDir)) { New-Item -ItemType Directory -Path $pluginsDir | Out-Null }
            foreach ($file in $plugin.Files) {
                $source = Join-Path $plugin.SourceDir $file
                $target = Join-Path $pluginsDir $file
                Invoke-WithRetry { Copy-Item -LiteralPath $source -Destination $target -Force }
                # Downloaded files carry the "from the internet" mark; FanControl refuses blocked plugin DLLs.
                Unblock-File -LiteralPath $target -ErrorAction SilentlyContinue
            }
        }
        foreach ($plugin in $Plan.Remove) {
            Write-Log "Removing $($plugin.Name)..."
            foreach ($file in $plugin.Files) {
                $target = Join-Path $pluginsDir $file
                if (Test-Path -LiteralPath $target) { Invoke-WithRetry { Remove-Item -LiteralPath $target -Force } }
            }
        }
    }
    finally {
        if ($Restart -and $running.Any) { Start-FanControl $Dir $running }
    }
}

# ---------------------------------------------------------------- command line

$script:Plugins = @(Get-PackagePlugins)

if ($NoGui) {
    if (-not $script:Plugins.Count) { Write-Host "No plugins found next to the installer (expected a 'plugins' folder)."; exit 1 }

    $dir = $FanControlPath
    if (-not $dir) { $dir = Find-FanControl }
    if (-not (Test-FanControlDir $dir)) {
        Write-Host 'FanControl.exe was not found. Pass its folder with -FanControlPath "C:\path\to\FanControl".'
        exit 1
    }
    $dir = (Resolve-Path -LiteralPath $dir).ProviderPath.TrimEnd('\')

    $known = @($script:Plugins | ForEach-Object { $_.Id })
    $unknown = @(@($Install) + @($Uninstall) | Where-Object { $known -notcontains $_ })
    if ($unknown.Count) {
        Write-Host "Unknown plugin(s): $($unknown -join ', '). Available: $($known -join ', ')."
        exit 1
    }

    $wanted = @{}
    if (-not $Install.Count -and -not $Uninstall.Count) { foreach ($id in $known) { $wanted[$id] = $true } }
    foreach ($id in $Install) { $wanted[$id] = $true }
    foreach ($id in $Uninstall) { $wanted[$id] = $false }

    Write-Host "FanControl: $dir"
    $plan = Get-ChangePlan $dir $wanted
    if (-not ($plan.Install.Count + $plan.Remove.Count)) {
        Write-Host 'Nothing to change: everything requested is already up to date.'
        exit 0
    }
    try {
        Invoke-Changes $dir $plan (-not $NoRestart)
    }
    catch {
        Write-Host "ERROR: $_"
        exit 1
    }
    Write-Host 'Done.'
    exit 0
}

# ---------------------------------------------------------------- window

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:CheckedIds = @{}
foreach ($plugin in $script:Plugins) { $script:CheckedIds[$plugin.Id] = $true }

function Get-SelectedDir { return $script:PathBox.Text.Trim().Trim('"').TrimEnd('\') }

function Update-PluginList {
    $dir = Get-SelectedDir
    $valid = Test-FanControlDir $dir
    $pluginsDir = Join-Path $(if ($dir) { $dir } else { '.' }) 'Plugins'

    $script:Refreshing = $true
    $script:List.Items.Clear()
    foreach ($plugin in $script:Plugins) {
        $state = 'NotInstalled'
        if ($valid) { $state = Get-PluginState $plugin $pluginsDir }
        switch ($state) {
            'Current' { $status = 'installed' }
            'Outdated' { $status = 'installed, update available' }
            default { $status = 'not installed' }
        }
        $label = "$($plugin.Name)  (v$($plugin.Version))  -  $status"
        [void]$script:List.Items.Add($label, [bool]$script:CheckedIds[$plugin.Id])
    }
    $script:Refreshing = $false
    $script:SettingsButton.Enabled = $false

    $script:ApplyButton.Enabled = $valid -and $script:Plugins.Count -gt 0
    if ($valid) {
        $script:PathStatus.Text = 'FanControl found.'
        $script:PathStatus.ForeColor = [System.Drawing.Color]::DarkGreen
    }
    else {
        $script:PathStatus.Text = 'FanControl.exe is not in this folder. Use Browse... to pick the folder FanControl runs from.'
        $script:PathStatus.ForeColor = [System.Drawing.Color]::DarkRed
    }
}

function New-InstallerForm {
    $font = New-Object System.Drawing.Font('Segoe UI', 9)

    $script:Form = New-Object System.Windows.Forms.Form
    $script:Form.Text = 'FanControl.b0s plugins'
    $script:Form.ClientSize = New-Object System.Drawing.Size(600, 470)
    $script:Form.StartPosition = 'CenterScreen'
    $script:Form.FormBorderStyle = 'FixedDialog'
    $script:Form.MaximizeBox = $false
    $script:Form.Font = $font

    $pathLabel = New-Object System.Windows.Forms.Label
    $pathLabel.Text = 'FanControl folder:'
    $pathLabel.Location = New-Object System.Drawing.Point(12, 12)
    $pathLabel.AutoSize = $true
    $script:Form.Controls.Add($pathLabel)

    $script:PathBox = New-Object System.Windows.Forms.TextBox
    $script:PathBox.Location = New-Object System.Drawing.Point(12, 32)
    $script:PathBox.Size = New-Object System.Drawing.Size(486, 23)
    $script:Form.Controls.Add($script:PathBox)

    $browse = New-Object System.Windows.Forms.Button
    $browse.Text = 'Browse...'
    $browse.Location = New-Object System.Drawing.Point(506, 31)
    $browse.Size = New-Object System.Drawing.Size(82, 25)
    $script:Form.Controls.Add($browse)

    $script:PathStatus = New-Object System.Windows.Forms.Label
    $script:PathStatus.Location = New-Object System.Drawing.Point(12, 60)
    $script:PathStatus.Size = New-Object System.Drawing.Size(576, 20)
    $script:Form.Controls.Add($script:PathStatus)

    $listLabel = New-Object System.Windows.Forms.Label
    $listLabel.Text = 'Tick the plugins you want. Untick an installed one to remove it.'
    $listLabel.Location = New-Object System.Drawing.Point(12, 88)
    $listLabel.AutoSize = $true
    $script:Form.Controls.Add($listLabel)

    $script:List = New-Object System.Windows.Forms.CheckedListBox
    $script:List.Location = New-Object System.Drawing.Point(12, 108)
    $script:List.Size = New-Object System.Drawing.Size(576, 130)
    $script:List.CheckOnClick = $true
    $script:Form.Controls.Add($script:List)

    $script:Description = New-Object System.Windows.Forms.Label
    $script:Description.Location = New-Object System.Drawing.Point(12, 244)
    $script:Description.Size = New-Object System.Drawing.Size(576, 48)
    $script:Description.ForeColor = [System.Drawing.Color]::DimGray
    $script:Description.Text = 'Select a plugin to see what it does.'
    $script:Form.Controls.Add($script:Description)

    $script:RestartBox = New-Object System.Windows.Forms.CheckBox
    $script:RestartBox.Text = 'Start FanControl again when done (it is closed while files are copied)'
    $script:RestartBox.Location = New-Object System.Drawing.Point(12, 296)
    $script:RestartBox.AutoSize = $true
    $script:RestartBox.Checked = $true
    $script:Form.Controls.Add($script:RestartBox)

    $script:LogBox = New-Object System.Windows.Forms.TextBox
    $script:LogBox.Location = New-Object System.Drawing.Point(12, 324)
    $script:LogBox.Size = New-Object System.Drawing.Size(576, 96)
    $script:LogBox.Multiline = $true
    $script:LogBox.ReadOnly = $true
    $script:LogBox.ScrollBars = 'Vertical'
    $script:Form.Controls.Add($script:LogBox)

    $script:ApplyButton = New-Object System.Windows.Forms.Button
    $script:ApplyButton.Text = 'Apply'
    $script:ApplyButton.Location = New-Object System.Drawing.Point(416, 432)
    $script:ApplyButton.Size = New-Object System.Drawing.Size(82, 28)
    $script:Form.Controls.Add($script:ApplyButton)
    $script:Form.AcceptButton = $script:ApplyButton

    $script:SettingsButton = New-Object System.Windows.Forms.Button
    $script:SettingsButton.Text = 'Edit settings...'
    $script:SettingsButton.Location = New-Object System.Drawing.Point(12, 432)
    $script:SettingsButton.Size = New-Object System.Drawing.Size(120, 28)
    $script:SettingsButton.Enabled = $false
    $script:Form.Controls.Add($script:SettingsButton)

    $close = New-Object System.Windows.Forms.Button
    $close.Text = 'Close'
    $close.Location = New-Object System.Drawing.Point(506, 432)
    $close.Size = New-Object System.Drawing.Size(82, 28)
    $close.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $script:Form.Controls.Add($close)
    $script:Form.CancelButton = $close

    # ---- events

    $script:List.add_ItemCheck({
            param($sender, $e)
            if ($script:Refreshing) { return }
            $id = $script:Plugins[$e.Index].Id
            $script:CheckedIds[$id] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked)
        })

    $script:List.add_SelectedIndexChanged({
            $i = $script:List.SelectedIndex
            if ($i -ge 0) { $script:Description.Text = $script:Plugins[$i].Description }
            $script:SettingsButton.Enabled = ($i -ge 0) -and [bool]$script:Plugins[$i].Settings -and (Test-FanControlDir (Get-SelectedDir))
        })

    $script:PathBox.add_TextChanged({ Update-PluginList })

    $browse.add_Click({
            $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
            $dialog.Description = 'Pick the folder that contains FanControl.exe'
            if (Test-FanControlDir (Get-SelectedDir)) { $dialog.SelectedPath = Get-SelectedDir }
            if ($dialog.ShowDialog($script:Form) -eq [System.Windows.Forms.DialogResult]::OK) { $script:PathBox.Text = $dialog.SelectedPath }
        })

    $script:ApplyButton.add_Click({
            $dir = Get-SelectedDir
            try {
                $plan = Get-ChangePlan $dir $script:CheckedIds
                if (-not ($plan.Install.Count + $plan.Remove.Count)) {
                    Write-Log 'Nothing to change: the ticked plugins are installed and up to date.'
                    return
                }

                if ((Get-RunningFanControl $dir).Any) {
                    $answer = [System.Windows.Forms.MessageBox]::Show($script:Form,
                        'FanControl is running and will be closed while the plugins are copied. Continue?',
                        'FanControl.b0s plugins', 'OKCancel', 'Question')
                    if ($answer -ne [System.Windows.Forms.DialogResult]::OK) { return }
                }

                $script:Form.UseWaitCursor = $true
                $script:ApplyButton.Enabled = $false
                Invoke-Changes $dir $plan $script:RestartBox.Checked
                Write-Log 'Done.'
            }
            catch {
                Write-Log "ERROR: $_"
                [void][System.Windows.Forms.MessageBox]::Show($script:Form, "Something went wrong:`r`n$_", 'FanControl.b0s plugins', 'OK', 'Error')
            }
            finally {
                $script:Form.UseWaitCursor = $false
                Update-PluginList
            }
        })

    $script:SettingsButton.add_Click({
            $i = $script:List.SelectedIndex
            if ($i -lt 0) { return }
            $plugin = $script:Plugins[$i]
            $dir = Get-SelectedDir
            $file = Join-Path (Join-Path $dir 'Plugins') $plugin.Settings
            try {
                if (-not (Test-Path -LiteralPath $file)) {
                    [void][System.Windows.Forms.MessageBox]::Show($script:Form,
                        "The settings file is created the first time FanControl loads $($plugin.Name). Install it, start FanControl once, then try again.",
                        'FanControl.b0s plugins', 'OK', 'Information')
                    return
                }

                Write-Log "Opening $file..."
                # The installer runs as admin, so Notepad can save into Program Files.
                Start-Process -FilePath 'notepad.exe' -ArgumentList "`"$file`"" -Wait

                $running = Get-RunningFanControl $dir
                if ($running.Any) {
                    $answer = [System.Windows.Forms.MessageBox]::Show($script:Form,
                        'Restart FanControl now so the new settings take effect?',
                        'FanControl.b0s plugins', 'YesNo', 'Question')
                    if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
                        $script:Form.UseWaitCursor = $true
                        Stop-FanControl $running
                        Start-FanControl $dir $running
                        Write-Log 'FanControl restarted.'
                    }
                }
                else {
                    Write-Log 'Saved settings apply the next time FanControl starts.'
                }
            }
            catch {
                Write-Log "ERROR: $_"
            }
            finally {
                $script:Form.UseWaitCursor = $false
            }
        })

    return $script:Form
}

try {
    $form = New-InstallerForm

    if (-not $script:Plugins.Count) { Write-Log "No plugins found next to the installer (expected a 'plugins' folder)." }

    $found = $FanControlPath
    if (-not $found) { $found = Find-FanControl }
    if ($found) { $script:PathBox.Text = $found } else { Update-PluginList }
    if (-not $found) { Write-Log 'FanControl was not found automatically. Use Browse... to pick its folder.' }

    if ($SmokeTestGui) {
        Write-Host "Window built OK: $($script:List.Items.Count) plugin(s) listed."
        $form.Dispose()
        exit 0
    }

    [void]$form.ShowDialog()
}
catch {
    if ($SmokeTestGui) { Write-Host "ERROR: $_"; exit 1 }
    [void][System.Windows.Forms.MessageBox]::Show("The plugin installer failed:`r`n$_", 'FanControl.b0s plugins', 'OK', 'Error')
    exit 1
}
