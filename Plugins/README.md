# FanControl.b0s plugins

| Plugin | What it adds |
|---|---|
| [Load & Power](FanControl.LoadPower/README.md) | CPU/GPU load (%) and power draw (W) as curve sensors |

## Install

1. Open the repository's **Actions** tab → latest **Build plugins** run → download the **FanControl.b0s-Plugins** artifact
   (or the `FanControl.b0s-Plugins.zip` asset of a `plugins-v*` release).
2. Extract it, double-click `Install.cmd`, allow the administrator prompt.
3. Tick the plugins you want (untick installed ones to remove them), click **Apply**.

The installer finds FanControl (running process, service, installer entry, Scoop, Chocolatey or common folders),
closes it while copying, unblocks the DLLs and starts FanControl again. Run it again any time to update or remove plugins.

Command line: `Install.cmd -NoGui` installs/updates everything; see the top of `Installer/Install.ps1` for more options.

## Adding a plugin

Create `Plugins/<AssemblyName>/` with `<AssemblyName>.csproj` and a `plugin.json`:

```json
{
  "name": "Display name",
  "description": "One line shown in the installer.",
  "files": [ "<AssemblyName>.dll" ]
}
```

The **Build plugins** workflow builds every such folder, packs the listed files with the installer, and tests the installer.
Pushing a tag named `plugins-v<something>` also publishes the package as a GitHub release.
