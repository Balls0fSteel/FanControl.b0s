using System;
using System.Collections.Generic;
using FanControl.Plugins;
using LibreHardwareMonitor.Hardware;

namespace FanControl.LoadPower
{
    /// <summary>
    /// Exposes CPU/GPU load (%) and power draw (W) as "temperature" sensors so they can drive fan curves.
    /// FanControl treats every plugin sensor as a temperature, so the numbers show up with a °C label:
    /// read 100 °C as 100 % (load sensors) or 100 W (power sensors).
    /// </summary>
    public sealed class LoadPowerPlugin : IPlugin2
    {
        // One LibreHardwareMonitor Computer for the whole process lifetime.
        //
        // It is deliberately never closed. LibreHardwareMonitor keeps some driver state in static fields
        // (the CPUID/RDTSC code buffer in OpCode and the bus mutexes in Mutexes). FanControl's own
        // LibreHardwareMonitor instance lives in the same process and uses that same static state, so
        // calling Computer.Close() here would free memory and handles FanControl is still using.
        // Plugin refreshes (Close -> Initialize -> Load) reuse this instance instead.
        private static readonly object Gate = new object();
        private static Computer _computer;
        private static bool _openFailed;

        private readonly IPluginLogger _logger;
        private readonly List<IHardware> _hardware = new List<IHardware>();
        private bool _updateErrorLogged;

        public LoadPowerPlugin(IPluginLogger logger)
        {
            _logger = logger;
        }

        public string Name => "Load & Power";

        public void Initialize()
        {
            lock (Gate)
            {
                if (_computer != null || _openFailed)
                    return;

                try
                {
                    var computer = new Computer
                    {
                        IsCpuEnabled = true,
                        IsGpuEnabled = true,
                    };
                    computer.Open();
                    _computer = computer;
                }
                catch (Exception ex)
                {
                    // Don't retry on every refresh: a half-opened Computer can't be cleaned up safely (see above).
                    _openFailed = true;
                    Log($"Could not open LibreHardwareMonitor: {ex}");
                }
            }
        }

        public void Load(IPluginSensorsContainer container)
        {
            _hardware.Clear();
            _updateErrorLogged = false;

            Computer computer;
            lock (Gate)
                computer = _computer;

            if (computer == null)
                return;

            Settings settings = Settings.Load(Log);

            int added = 0;
            foreach (IHardware hardware in computer.Hardware)
            {
                if (!IsCpu(hardware) && !IsGpu(hardware))
                    continue;

                try
                {
                    // Some sensors only appear after the first update.
                    UpdateRecursive(hardware);
                }
                catch (Exception ex)
                {
                    Log($"Skipping {hardware.Name}: {ex.Message}");
                    continue;
                }

                _hardware.Add(hardware);

                foreach (ISensor sensor in AllSensors(hardware))
                {
                    if (!TryDescribe(hardware, sensor, out string unit))
                        continue;

                    container.TempSensors.Add(new LhmSensor(sensor, $"{hardware.Name} - {sensor.Name} [{unit}]"));
                    added++;

                    if (sensor.SensorType == SensorType.Power)
                    {
                        // FanControl's curves stop at 100, so watts above 100 can't be used on a graph directly.
                        // This twin reports the power as a percentage of a full-scale wattage the user picks.
                        float fullScale = IsCpu(hardware) ? settings.CpuMaxWatts : settings.GpuMaxWatts;
                        container.TempSensors.Add(new LhmSensor(
                            sensor,
                            $"{hardware.Name} - {sensor.Name} [% of {fullScale:0.#} W]",
                            idSuffix: "/percent",
                            scale: 100f / fullScale));
                        added++;
                    }
                }
            }

            Log($"Loaded {added} sensor(s) from {_hardware.Count} device(s).");
        }

        public void Update()
        {
            foreach (IHardware hardware in _hardware)
            {
                try
                {
                    UpdateRecursive(hardware);
                }
                catch (Exception ex)
                {
                    if (!_updateErrorLogged)
                    {
                        _updateErrorLogged = true;
                        Log($"Update failed for {hardware.Name}: {ex.Message}");
                    }
                }
            }
        }

        public void Close()
        {
            // Stop updating; keep the Computer open (see the comment on _computer).
            _hardware.Clear();
        }

        /// <summary>Which sensors to publish, and their unit.</summary>
        private static bool TryDescribe(IHardware hardware, ISensor sensor, out string unit)
        {
            unit = null;

            switch (sensor.SensorType)
            {
                case SensorType.Power:
                    // Every CPU/GPU power sensor: "Package"/"CPU Package", "Cores", "GPU Package", "GPU Board", ...
                    unit = "W";
                    return true;

                case SensorType.Load when IsCpu(hardware):
                    // "CPU Total" = overall load. "CPU Core Max" = highest load of any single logical core (thread).
                    // Per-thread sensors are skipped: "CPU Core Max" already covers "any core is pegged".
                    if (sensor.Name == "CPU Total" || sensor.Name == "CPU Core Max")
                    {
                        unit = "%";
                        return true;
                    }
                    return false;

                case SensorType.Load when IsGpu(hardware):
                    if (sensor.Name == "GPU Core")
                    {
                        unit = "%";
                        return true;
                    }
                    return false;

                default:
                    return false;
            }
        }

        private static bool IsCpu(IHardware hardware) => hardware.HardwareType == HardwareType.Cpu;

        private static bool IsGpu(IHardware hardware) =>
            hardware.HardwareType == HardwareType.GpuNvidia ||
            hardware.HardwareType == HardwareType.GpuAmd ||
            hardware.HardwareType == HardwareType.GpuIntel;

        private static void UpdateRecursive(IHardware hardware)
        {
            hardware.Update();
            foreach (IHardware sub in hardware.SubHardware)
                UpdateRecursive(sub);
        }

        private static IEnumerable<ISensor> AllSensors(IHardware hardware)
        {
            foreach (ISensor sensor in hardware.Sensors)
                yield return sensor;

            foreach (IHardware sub in hardware.SubHardware)
            {
                foreach (ISensor sensor in AllSensors(sub))
                    yield return sensor;
            }
        }

        private void Log(string message) => _logger?.Log($"[{Name}] {message}");

        private sealed class LhmSensor : IPluginSensor
        {
            private readonly ISensor _sensor;

            private readonly float _scale;

            public LhmSensor(ISensor sensor, string name, string idSuffix = "", float scale = 1f)
            {
                _sensor = sensor;
                _scale = scale;
                // LibreHardwareMonitor identifiers are stable across restarts, e.g. "/amdcpu/0/power/0",
                // so curves keep pointing at the right sensor. The id doesn't include the full-scale wattage,
                // so changing it in the settings file keeps existing curves attached.
                Id = "LoadPower" + sensor.Identifier + idSuffix;
                Name = name;
            }

            public string Id { get; }

            public string Name { get; }

            public float? Value
            {
                get
                {
                    float? value = _sensor.Value;
                    if (!value.HasValue || float.IsNaN(value.Value) || float.IsInfinity(value.Value))
                        return null;
                    return value.Value * _scale;
                }
            }

            // Values are refreshed once per cycle in LoadPowerPlugin.Update().
            public void Update()
            {
            }
        }
    }
}
