using System.Text.Json;
using INetwork.Models;

namespace INetwork.Services;

public static class DeviceStore
{
    private const string StoreMutexName = @"Local\iNetwork.StoreLock";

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
        return WithStoreLock(() =>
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
        });
    }

    public static void Save(IEnumerable<KnownDevice> devices)
    {
        var snapshot = devices.ToList();
        WithStoreLock(() =>
        {
            try
            {
                var dir = Path.GetDirectoryName(DevicesPath);
                if (!string.IsNullOrEmpty(dir))
                {
                    Directory.CreateDirectory(dir);
                }

                var json = JsonSerializer.Serialize(snapshot, JsonOptions);
                var tmpPath = $"{DevicesPath}.{Environment.ProcessId}.tmp";
                File.WriteAllText(tmpPath, json);
                File.Move(tmpPath, DevicesPath, overwrite: true);
            }
            catch
            {
                // Ignore write errors gracefully.
            }
            return true;
        });
    }

    internal static T WithStoreLock<T>(Func<T> action)
    {
        using var mutex = new Mutex(false, StoreMutexName);
        var acquired = false;
        try
        {
            try
            {
                acquired = mutex.WaitOne(TimeSpan.FromSeconds(2));
            }
            catch (AbandonedMutexException)
            {
                acquired = true;
            }

            return action();
        }
        finally
        {
            if (acquired)
            {
                try { mutex.ReleaseMutex(); } catch { }
            }
        }
    }
}
