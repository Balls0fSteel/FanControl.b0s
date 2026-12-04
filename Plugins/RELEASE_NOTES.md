**Download `FanControl.b0s-Plugins.zip` below, extract it, double-click `Install.cmd`**, tick the plugins you want and click **Apply**.

### Load & Power 1.1.0
Fan curves driven by CPU/GPU load and power draw instead of only temperature.

- `CPU Total [%]` and `CPU Core Max [%]` (busiest logical core), `GPU Core [%]`
- Every CPU/GPU power sensor in **W**, plus a **`[% of N W]`** twin for curves: FanControl's curves stop at 100, so set N (`CpuMaxWatts` / `GpuMaxWatts`) to the wattage where fans should be at full speed. Change it with the installer's **Edit settings...** button.
- FanControl labels plugin sensors in °C; read them as % or W (the unit is in the sensor name).

### Installer
Finds FanControl automatically, closes it while copying, unblocks the DLLs and starts it again. Run it again to update or remove plugins.

See [Plugins/README.md](https://github.com/Balls0fSteel/FanControl.b0s/blob/master/Plugins/README.md) for details.
