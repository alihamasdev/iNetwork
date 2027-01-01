using System.Text.Json;
using INetwork.Models;

namespace INetwork.Services;

public sealed class AppSettingsData
{
    public SpeedUnit SpeedUnit { get; set; } = SpeedUnit.Mixed;
    public double PollingIntervalSeconds { get; set; } = AppConfig.DefaultPollingIntervalSeconds;
    public bool ShowStaticIPPin { get; set; } = true;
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
        try
        {
            if (File.Exists(SettingsPath))
            {
                var json = File.ReadAllText(SettingsPath);
                var data = JsonSerializer.Deserialize<AppSettingsData>(json, JsonOptions);
                if (data is not null)
                {
                    data.PollingIntervalSeconds = Math.Clamp(data.PollingIntervalSeconds, 1.0, 5.0);
                    return data;
                }
            }
        }
        catch
        {
            // Fall back to defaults on corrupted file.
        }

        return new AppSettingsData();
    }

    public static void Save(AppSettingsData data)
    {
        try
        {
            var dir = Path.GetDirectoryName(SettingsPath);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }

            var json = JsonSerializer.Serialize(data, JsonOptions);
            File.WriteAllText(SettingsPath, json);
        }
        catch
        {
            // Ignore write failures cleanly.
        }
    }
}
