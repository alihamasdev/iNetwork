using System.Text.Json;
using INetwork.Models;

namespace INetwork.Services;

public sealed class AppSettingsData
{
    public SpeedUnit SpeedUnit { get; set; } = SpeedUnit.Mixed;
    public double PollingIntervalSeconds { get; set; } = AppConfig.DefaultPollingIntervalSeconds;
    public bool ShowStaticIPPin { get; set; } = true;
    public bool HasInitializedLaunchAtLogin { get; set; }
    public bool NotifyOnUnknownDevice { get; set; } = true;
    public int BackgroundPollingIntervalSeconds { get; set; } = 60;
    public double LastBackgroundCheckUnixSeconds { get; set; }
}

public static class SettingsStore
{
    private static readonly string SettingsPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "iNetwork",
        "settings.json");

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true
    };

    public static AppSettingsData Load()
    {
        return DeviceStore.WithStoreLock(() =>
        {
            try
            {
                if (File.Exists(SettingsPath))
                {
                    var json = File.ReadAllText(SettingsPath);
                    var data = JsonSerializer.Deserialize<AppSettingsData>(json, JsonOptions);
                    if (data is not null)
                    {
                        data.PollingIntervalSeconds = Math.Clamp(data.PollingIntervalSeconds, 1.0, 5.0);
                        data.BackgroundPollingIntervalSeconds = NormalizeBackgroundInterval(data.BackgroundPollingIntervalSeconds);
                        return data;
                    }
                }
            }
            catch
            {
                // Fall back to defaults on corrupted file.
            }

            return new AppSettingsData();
        });
    }

    public static int NormalizeBackgroundInterval(int seconds)
    {
        int[] valid = [60, 90, 120, 150, 180, 210];
        if (valid.Contains(seconds)) return seconds;
        if (seconds > 210) return 210;
        return 60;
    }

    public static void Save(AppSettingsData data)
    {
        DeviceStore.WithStoreLock(() =>
        {
            try
            {
                var dir = Path.GetDirectoryName(SettingsPath);
                if (!string.IsNullOrEmpty(dir))
                {
                    Directory.CreateDirectory(dir);
                }

                var json = JsonSerializer.Serialize(data, JsonOptions);
                var tmpPath = $"{SettingsPath}.{Environment.ProcessId}.tmp";
                File.WriteAllText(tmpPath, json);
                File.Move(tmpPath, SettingsPath, overwrite: true);
            }
            catch
            {
                // Ignore write failures cleanly.
            }
            return true;
        });
    }
}
