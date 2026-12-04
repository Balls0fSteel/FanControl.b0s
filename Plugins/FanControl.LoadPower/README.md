# FanControl.LoadPower

A FanControl plugin that lets fan curves react to **CPU/GPU load** and **CPU/GPU power draw**, not only temperature.

Why: a big cooler soaks up heat, so CPU core temperatures rise slowly and say little about what the VRMs, chipset and
case air are going through. Load and power react immediately and track how much heat goes into the case.

## Sensors it adds

FanControl only accepts plugin sensors as *temperatures*, so these show up with a °C label.
**Read the number as % or W**: the unit is in the sensor name.

| Sensor (example name) | Meaning |
|---|---|
| `<CPU> - CPU Total [%]` | Overall CPU load |
| `<CPU> - CPU Core Max [%]` | Highest load of any single logical core (thread) |
| `<CPU> - Package [W]` / `CPU Package [W]` | CPU package power (AMD / Intel naming) |
| `<CPU> - Cores [W]`, etc. | Any other CPU power sensor LibreHardwareMonitor reports |
| `<GPU> - GPU Core [%]` | GPU load |
| `<GPU> - GPU Package [W]` / `GPU Board [W]`, etc. | GPU power sensors LibreHardwareMonitor reports |

Values come from the same LibreHardwareMonitor library FanControl already uses, so the plugin needs no extra driver
or background app.

## Build

Needs the .NET SDK (8 or newer) on any OS:

```bash
dotnet build Plugins/FanControl.LoadPower -c Release
```

The output is `Plugins/FanControl.LoadPower/bin/Release/netstandard2.0/FanControl.LoadPower.dll`.
The repository's GitHub Actions workflow *Build LoadPower plugin* builds the same file and attaches it to the run as an artifact.

## Install

1. Close FanControl.
2. Copy **only** `FanControl.LoadPower.dll` into FanControl's `Plugins` folder.
   Do not copy a `LibreHardwareMonitorLib.dll` along with it: the plugin uses the one FanControl ships.
3. Right-click the DLL → Properties → tick **Unblock** if Windows shows it.
4. Start FanControl. The new sensors appear in the sensor list of every curve.

## Example: "125 W on the CPU = fans at 100 %"

1. **Graph** curve, sensor `CPU Package [W]`: points such as 30 → 30 %, 80 → 60 %, 125 → 100 %.
   If the graph's horizontal axis can't reach the wattage you need, use a **Linear** curve instead
   (minimum 30, maximum 125, 30 % → 100 %).
2. **Graph** curve, sensor `CPU Core Max [%]` or `CPU Total [%]`, for load-based ramping.
3. Optionally a GPU power curve, e.g. `GPU Package [W]`.
4. A **Mix** curve with function **Max** over the curves above plus your normal temperature curve.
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
- Built against LibreHardwareMonitorLib 0.9.6, the version in FanControl V287. If a future FanControl ships a version
  with breaking API changes, rebuild against that version.
