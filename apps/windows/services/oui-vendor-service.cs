using System.Text.Json;
using INetwork.Models;

namespace INetwork.Services;

public sealed class OuiVendorService
{
    public static readonly OuiVendorService Shared = new();
    private readonly Dictionary<string, string> _vendors = new(StringComparer.OrdinalIgnoreCase);

    private static readonly HashSet<string> IgnoredHostnames = new(StringComparer.OrdinalIgnoreCase)
    {
        "unknown", "wlan0", "localhost", "android", "dhcp", "host", ""
    };

    private OuiVendorService()
    {
        try
        {
            var path = Path.Combine(AppContext.BaseDirectory, "shared", "oui-vendors.json");
            if (File.Exists(path))
            {
                var json = File.ReadAllText(path);
                var decoded = JsonSerializer.Deserialize<Dictionary<string, string>>(json);
                if (decoded is not null)
                {
                    foreach (var kv in decoded)
                    {
                        _vendors[kv.Key.ToUpperInvariant()] = kv.Value;
                    }
                }
            }
        }
        catch
        {
            // Continue gracefully if vendor file cannot be read.
        }
    }

    public string? LookupVendor(string mac)
    {
        var normalized = NetworkFormatting.NormalizeMAC(mac);
        var parts = normalized.Split(':');
        if (parts.Length < 3) return null;
        var prefix = $"{parts[0]}:{parts[1]}:{parts[2]}";
        return _vendors.TryGetValue(prefix, out var vendor) ? vendor : null;
    }

    public string InferModel(string hostname, string? vendor, bool isThisDevice)
    {
        if (isThisDevice) return "Windows PC";
        var trimmed = (hostname ?? string.Empty).Trim();
        var lower = trimmed.ToLowerInvariant();
        if (IgnoredHostnames.Contains(lower) || lower.StartsWith("android-", StringComparison.Ordinal))
        {
            return vendor ?? string.Empty;
        }

        var tokens = trimmed
            .Replace('-', ' ')
            .Replace('_', ' ')
            .Split(' ', StringSplitOptions.RemoveEmptyEntries)
            .Select(token =>
            {
                var l = token.ToLowerInvariant();
                return l switch
                {
                    "iphone" => "iPhone",
                    "ipad" => "iPad",
                    "macbook" => "MacBook",
                    "imac" => "iMac",
                    "oppo" => "OPPO",
                    "vivo" => "Vivo",
                    "redmi" => "Redmi",
                    "galaxy" => "Galaxy",
                    "pro" => "Pro",
                    "max" => "Max",
                    "ultra" => "Ultra",
                    "plus" => "Plus",
                    "air" => "Air",
                    "mini" => "Mini",
                    "tv" => "TV",
                    _ when token.Any(char.IsDigit) => token.ToUpperInvariant(),
                    _ => token
                };
            });

        return string.Join(' ', tokens);
    }

    public DeviceCategory GuessCategory(string hostname, string? vendor, bool isThisDevice)
    {
        if (isThisDevice) return DeviceCategory.Laptop;
        var h = (hostname ?? string.Empty).ToLowerInvariant();
        var v = (vendor ?? string.Empty).ToLowerInvariant();

        if (h.Contains("iphone") || h.Contains("galaxy") || h.Contains("oppo") || h.Contains("pixel") ||
            h.Contains("redmi") || h.Contains("vivo") || h.Contains("oneplus") || h.Contains("android") ||
            h.Contains("realme") || h.Contains("xiaomi") || h.Contains("tecno") || h.Contains("infinix"))
            return DeviceCategory.Phone;

        if (h.Contains("ipad") || h.Contains("tab")) return DeviceCategory.Tablet;
        if (h.Contains("macbook") || h.Contains("laptop") || h.Contains("thinkpad") || h.Contains("xps") || h.Contains("surface")) return DeviceCategory.Laptop;
        if (h.Contains("imac") || h.Contains("desktop") || h.Contains("pc")) return DeviceCategory.Desktop;
        if (h.Contains("tv") || h.Contains("roku") || h.Contains("chromecast") || h.Contains("firetv")) return DeviceCategory.Tv;
        if (h.Contains("playstation") || h.Contains("ps5") || h.Contains("ps4") || h.Contains("xbox") || h.Contains("nintendo") || v.Contains("nintendo")) return DeviceCategory.Console;
        if (v.Contains("espressif") || v.Contains("philips hue") || v.Contains("sonos") || h.Contains("esp") || h.Contains("cam")) return DeviceCategory.Iot;
        if (v.Contains("tenda") || v.Contains("tp-link") || v.Contains("ubiquiti")) return DeviceCategory.Router;

        return DeviceCategory.Unknown;
    }
}
