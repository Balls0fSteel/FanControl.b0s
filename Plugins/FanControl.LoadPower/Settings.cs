using System;
using System.Globalization;
using System.IO;

namespace FanControl.LoadPower
{
    /// <summary>
    /// FanControl.LoadPower.ini, next to the plugin DLL (FanControl's Plugins folder).
    /// Created with defaults on first run; FanControl must be restarted after editing it.
    /// </summary>
    internal sealed class Settings
    {
        public const string FileName = "FanControl.LoadPower.ini";

        private const float DefaultCpuMaxWatts = 250;
        private const float DefaultGpuMaxWatts = 400;

        private static readonly string DefaultContent =
            "# FanControl.LoadPower settings. Restart FanControl after editing." + Environment.NewLine +
            "#" + Environment.NewLine +
            "# FanControl's curves only go up to 100, so every power sensor also has a \"[% of N W]\" twin:" + Environment.NewLine +
            "# 100 on that sensor means N watts. Set N to the wattage where you want the fans at full speed," + Environment.NewLine +
            "# then put the top of the curve at 100." + Environment.NewLine +
            "# Example: CpuMaxWatts=125 -> 125 W reads as 100, 62.5 W reads as 50." + Environment.NewLine +
            Environment.NewLine +
            "CpuMaxWatts=" + DefaultCpuMaxWatts.ToString(CultureInfo.InvariantCulture) + Environment.NewLine +
            "GpuMaxWatts=" + DefaultGpuMaxWatts.ToString(CultureInfo.InvariantCulture) + Environment.NewLine;

        public float CpuMaxWatts { get; private set; } = DefaultCpuMaxWatts;

        public float GpuMaxWatts { get; private set; } = DefaultGpuMaxWatts;

        public static Settings Load(Action<string> log)
        {
            var settings = new Settings();

            string path;
            try
            {
                string dir = Path.GetDirectoryName(typeof(Settings).Assembly.Location);
                if (string.IsNullOrEmpty(dir))
                    return settings;
                path = Path.Combine(dir, FileName);
            }
            catch (Exception)
            {
                return settings;
            }

            try
            {
                if (!File.Exists(path))
                {
                    File.WriteAllText(path, DefaultContent);
                    log($"Created {path} with default settings.");
                    return settings;
                }

                foreach (string rawLine in File.ReadAllLines(path))
                {
                    string line = rawLine.Trim();
                    if (line.Length == 0 || line[0] == '#' || line[0] == ';')
                        continue;

                    int eq = line.IndexOf('=');
                    if (eq < 0)
                        continue;

                    string key = line.Substring(0, eq).Trim();
                    string text = line.Substring(eq + 1).Trim().Replace(',', '.');

                    if (!float.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out float value) || value <= 0)
                    {
                        log($"Ignoring '{line}' in {FileName}: expected a number of watts above 0.");
                        continue;
                    }

                    if (key.Equals("CpuMaxWatts", StringComparison.OrdinalIgnoreCase))
                        settings.CpuMaxWatts = value;
                    else if (key.Equals("GpuMaxWatts", StringComparison.OrdinalIgnoreCase))
                        settings.GpuMaxWatts = value;
                    else
                        log($"Ignoring unknown setting '{key}' in {FileName}.");
                }
            }
            catch (Exception ex)
            {
                log($"Could not read or create {path}, using defaults: {ex.Message}");
            }

            return settings;
        }
    }
}
