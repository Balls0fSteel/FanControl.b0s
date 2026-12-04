# FanControl.b0s plugins

| Plugin | What it adds |
|---|---|
| [Load & Power](FanControl.LoadPower/README.md) | CPU/GPU load (%) and power draw (W) as curve sensors |

## Install

1. Download **[FanControl.b0s-Plugins.zip](https://github.com/Balls0fSteel/FanControl.b0s/releases/latest/download/FanControl.b0s-Plugins.zip)**
   (always the newest; all versions are on the [Releases](https://github.com/Balls0fSteel/FanControl.b0s/releases) page).
2. Extract it, double-click `Install.cmd`, allow the administrator prompt.
3. Tick the plugins you want (untick installed ones to remove them), click **Apply**.

The installer finds FanControl (running process, service, installer entry, Scoop, Chocolatey or common folders),
closes it while copying, unblocks the DLLs and starts FanControl again. Run it again any time to update or remove plugins.

**Edit settings...** opens a selected plugin's settings file (in Program Files, so it needs the installer's admin rights) and can restart FanControl afterwards.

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
To publish a release, bump the plugin's `<Version>` and push a tag named `plugins-v<version>`:
the workflow attaches `FanControl.b0s-Plugins.zip` to a new GitHub release.

Optional `plugin.json` field: `"settings": "<file in the Plugins folder>"` enables **Edit settings...** for that plugin.
