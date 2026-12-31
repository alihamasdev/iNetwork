using System.Text.Json;
using INetwork.Models;

namespace INetwork.Services;

public static class DeviceStore
{
    private static readonly string DevicesPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "iNetwork",
        "devices.json");

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true
    };

    public static List<KnownDevice> Load()
    {
        try
        {
            if (File.Exists(DevicesPath))
            {
                var json = File.ReadAllText(DevicesPath);
                var list = JsonSerializer.Deserialize<List<KnownDevice>>(json, JsonOptions);
                if (list is not null)
                {
                    foreach (var d in list)
                    {
                        d.MacAddress = NetworkFormatting.NormalizeMAC(d.MacAddress);
                    }
                    return list;
                }
            }
        }
        catch
        {
            // Return empty list if file is missing or corrupt.
        }

        return [];
    }

    public static void Save(IEnumerable<KnownDevice> devices)
    {
        try
        {
            var dir = Path.GetDirectoryName(DevicesPath);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }
            var json = JsonSerializer.Serialize(devices, JsonOptions);
            File.WriteAllText(DevicesPath, json);
        }
        catch
        {
            // Ignore write errors gracefully.
        }
    }
}
