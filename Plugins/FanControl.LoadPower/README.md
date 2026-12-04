# FanControl.LoadPower

A FanControl plugin that lets fan curves react to **CPU/GPU load** and **CPU/GPU power draw**, not only temperature.

Why: a big cooler soaks up heat, so CPU core temperatures rise slowly and say little about what the VRMs, chipset and
case air are going through. Load and power react immediately and track how much heat goes into the case.

## Sensors it adds

FanControl only accepts plugin sensors as *temperatures*, so these show up with a °C label.
**Read the number as % or W**: the unit is in the sensor name. All of them end in `- Load & Power` in the sensor list.

| Sensor (example name) | Meaning |
|---|---|
| `<CPU> - CPU Total [%]` | Overall CPU load |
| `<CPU> - CPU Core Max [%]` | Highest load of any single logical core (thread) |
| `<CPU> - CPU Package [W]` / `Package [W]` | CPU package power (Intel / AMD naming) |
| `<CPU> - CPU Package [% of 250 W]` | The same power as a percentage of a wattage you choose (see below) |
| `<CPU> - CPU Cores [W]`, etc. | Any other CPU power sensor LibreHardwareMonitor reports, each with a `[% of N W]` twin |
| `<GPU> - GPU Core [%]` | GPU load |
| `<GPU> - GPU Package [W]`, etc. | GPU power sensors, each with a `[% of N W]` twin |

Values come from the same LibreHardwareMonitor library FanControl already uses, so the plugin needs no extra driver
or background app.

## Power above 100 W: the `[% of N W]` sensors

FanControl's curve editor only goes up to 100, so a `[W]` sensor can't map, say, 125 W on a graph. Use the
`[% of N W]` twin instead: it reads **100 at N watts**. Set N to the wattage where you want the fans at full speed.

N is set in `FanControl.LoadPower.ini` in FanControl's `Plugins` folder (created on first run):

```ini
CpuMaxWatts=250
GpuMaxWatts=400
```

To edit it: run the installer, select **Load & Power** and click **Edit settings...** (it can offer to restart
FanControl for you). Or open the file in Notepad started as administrator, then restart FanControl.
Curves stay attached to the sensors when you change N; only the name changes.

## Install

Download `FanControl.b0s-Plugins.zip` from the [latest release](https://github.com/Balls0fSteel/FanControl.b0s/releases/latest),
extract it, double-click `Install.cmd`, tick **Load & Power** and click **Apply**.

Manual install: copy only `FanControl.LoadPower.dll` into FanControl's `Plugins` folder, unblock it
(right-click → Properties → Unblock) and restart FanControl. Don't copy a `LibreHardwareMonitorLib.dll` along with it:
the plugin uses the one FanControl ships.

## Build

```bash
dotnet build Plugins/FanControl.LoadPower -c Release
```

## Example: "125 W on the CPU = fans at 100 %"

1. Set `CpuMaxWatts=125`.
2. **Graph** curve on `CPU Package [% of 125 W]`: e.g. 25 → 30 %, 65 → 60 %, 100 → 100 %
   (that's 31 W, 81 W and 125 W).
3. **Graph** curve on `CPU Core Max [%]` or `CPU Total [%]`, for load-based ramping.
4. Optionally a GPU power curve on `GPU Package [% of N W]`.
5. A **Mix** curve with function **Max** over the curves above plus your normal temperature curve.
   Point the case and CPU fans at the Mix curve.

Load and power jump around far more than temperatures do. To keep fans from surging on every short spike, either:

- set **Response time** / **Step up / Step down** on the curve or the fan, or
- wrap the sensor in a **Time average** custom sensor (e.g. 10–20 s) and build the curve on that.

## Notes and limitations

- FanControl must run as administrator (it normally does). CPU power needs the same driver access as its temperatures.
- CPU power is read from RAPL/SMU. Some CPUs and virtual machines don't report it; then that sensor is missing or empty.
- The plugin runs its own LibreHardwareMonitor instance (CPU and GPU only) next to FanControl's. It deliberately never
  closes it, because closing it would free state that FanControl's own instance shares. That costs a little memory and
  does no harm across plugin refreshes.
- Uninstalling with the installer keeps `FanControl.LoadPower.ini`, so your settings survive a reinstall.
- Built against LibreHardwareMonitorLib 0.9.6, the version in FanControl V287. If a future FanControl ships a version
  with breaking API changes, rebuild against that version.
