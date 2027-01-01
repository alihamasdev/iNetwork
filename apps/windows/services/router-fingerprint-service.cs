using System.Net;
using System.Runtime.InteropServices;
using System.Text.Json;
using INetwork.Models;

namespace INetwork.Services;

public enum RouterCompatibilityKind
{
    SupportedTenda,
    UnsupportedRouter,
    MobileHotspot,
    Offline
}

public sealed record RouterCompatibility(
    RouterCompatibilityKind Kind,
    string? Brand = null,
    string? Model = null,
    string GatewayIP = "",
    bool IsTendaModel = false)
{
    public static RouterCompatibility SupportedTenda { get; } = new(RouterCompatibilityKind.SupportedTenda, Brand: "Tenda", IsTendaModel: true);
    public static RouterCompatibility Offline { get; } = new(RouterCompatibilityKind.Offline);
    public static RouterCompatibility MobileHotspot(string gatewayIP) => new(RouterCompatibilityKind.MobileHotspot, GatewayIP: gatewayIP);
    public static RouterCompatibility Unsupported(string? brand, string? model, string gatewayIP, bool isTendaModel) =>
        new(RouterCompatibilityKind.UnsupportedRouter, brand, model, gatewayIP, isTendaModel);
}

public sealed class CachedRouterRecord
{
    public RouterCompatibilityKind Kind { get; set; }
    public string? Brand { get; set; }
    public string? Model { get; set; }
    public bool IsTendaModel { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public static class RouterCompatibilityCache
{
    private static readonly string CachePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "iNetwork",
        "router-compatibility.json");

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true
    };

    public static CachedRouterRecord? Load(string mac)
    {
        var normalized = NetworkFormatting.NormalizeMAC(mac);
        if (string.IsNullOrEmpty(normalized)) return null;
        return LoadAll().TryGetValue(normalized, out var record) ? record : null;
    }

    public static void Save(RouterCompatibility compatibility, string mac)
    {
        var normalized = NetworkFormatting.NormalizeMAC(mac);
        if (string.IsNullOrEmpty(normalized) || compatibility.Kind == RouterCompatibilityKind.Offline) return;

        var record = new CachedRouterRecord
        {
            Kind = compatibility.Kind,
            Brand = compatibility.Kind == RouterCompatibilityKind.SupportedTenda ? "Tenda" : compatibility.Brand,
            Model = compatibility.Model,
            IsTendaModel = compatibility.Kind == RouterCompatibilityKind.SupportedTenda || compatibility.IsTendaModel,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        DeviceStore.WithStoreLock(() =>
        {
            try
            {
                var all = LoadAllUnlocked();
                all[normalized] = record;

                var dir = Path.GetDirectoryName(CachePath);
                if (!string.IsNullOrEmpty(dir))
                {
                    Directory.CreateDirectory(dir);
                }

                var json = JsonSerializer.Serialize(all, JsonOptions);
                var tmpPath = $"{CachePath}.{Environment.ProcessId}.tmp";
                File.WriteAllText(tmpPath, json);
                File.Move(tmpPath, CachePath, overwrite: true);
            }
            catch
            {
                // Ignore cache write errors gracefully.
            }
            return true;
        });
    }

    public static RouterCompatibility ToCompatibility(CachedRouterRecord record, string gatewayIP) =>
        record.Kind switch
        {
            RouterCompatibilityKind.SupportedTenda => RouterCompatibility.SupportedTenda,
            RouterCompatibilityKind.MobileHotspot => RouterCompatibility.MobileHotspot(gatewayIP),
            RouterCompatibilityKind.UnsupportedRouter => RouterCompatibility.Unsupported(
                record.Brand, record.Model, gatewayIP, record.IsTendaModel),
            _ => RouterCompatibility.Offline
        };

    private static Dictionary<string, CachedRouterRecord> LoadAll() =>
        DeviceStore.WithStoreLock(LoadAllUnlocked);

    private static Dictionary<string, CachedRouterRecord> LoadAllUnlocked()
    {
        try
        {
            if (File.Exists(CachePath))
            {
                var json = File.ReadAllText(CachePath);
                var decoded = JsonSerializer.Deserialize<Dictionary<string, CachedRouterRecord>>(json, JsonOptions);
                if (decoded is not null) return decoded;
            }
        }
        catch
        {
            // Fall back to empty cache on corrupt file.
        }
        return new Dictionary<string, CachedRouterRecord>(StringComparer.OrdinalIgnoreCase);
    }
}

public static class RouterFingerprintService
{
    private static readonly HttpClient ProbeHttp = new(new HttpClientHandler
    {
        AllowAutoRedirect = true,
        UseCookies = false
    })
    {
        Timeout = TimeSpan.FromSeconds(3.5)
    };

    private static readonly (string Keyword, string Display)[] KnownBrands =
    [
        ("tp-link", "TP-Link"),
        ("tplink", "TP-Link"),
        ("archer", "TP-Link"),
        ("tl-wr", "TP-Link"),
        ("mercusys", "Mercusys"),
        ("huawei", "Huawei"),
        ("echolife", "Huawei"),
        ("hg8245", "Huawei"),
        ("hg8145", "Huawei"),
        ("zte", "ZTE"),
        ("zxhn", "ZTE"),
        ("ptcl", "PTCL"),
        ("fiberhome", "FiberHome"),
        ("nokia", "Nokia"),
        ("asus", "ASUS"),
        ("netgear", "Netgear"),
        ("d-link", "D-Link"),
        ("linksys", "Linksys"),
        ("mikrotik", "MikroTik"),
        ("ubiquiti", "Ubiquiti"),
        ("unifi", "Ubiquiti"),
        ("tenda", "Tenda")
    ];

    private static readonly HashSet<string> GenericTitles = new(StringComparer.OrdinalIgnoreCase)
    {
        "", "login", "router", "wireless router", "index", "home", "welcome", "error"
    };

    private static readonly string[] PhoneVendors =
    [
        "apple", "samsung", "oppo", "xiaomi", "google", "vivo", "realme"
    ];

    public static async Task<RouterCompatibility> DetectAsync(string? gatewayIP, CancellationToken ct = default)
    {
        var ip = gatewayIP?.Trim();
        if (string.IsNullOrEmpty(ip))
        {
            return RouterCompatibility.Offline;
        }

        // 1. Lookup gateway MAC via native ARP -> OUI manufacturer
        var gatewayMAC = LookupGatewayMAC(ip);
        var ouiVendor = gatewayMAC is not null ? OuiVendorService.Shared.LookupVendor(gatewayMAC) : null;
        var isRandomizedMAC = gatewayMAC is not null && NetworkFormatting.IsRandomizedMAC(gatewayMAC);

        // 2. Quick HTTP probe on http://<gatewayIP>/
        var probe = await ProbeHttpAsync(ip, ct);

        RouterCompatibility result;
        if (probe.IsTendaGoAhead)
        {
            result = RouterCompatibility.SupportedTenda;
        }
        else if (probe.Reached)
        {
            var combined = $"{probe.ServerHeader} {probe.PageTitle} {probe.BodySnippet}".ToLowerInvariant();
            var inferredBrand = InferBrand(combined, ouiVendor);
            var inferredModel = InferModel(probe.PageTitle, inferredBrand);
            var isTenda = (inferredBrand?.Contains("tenda", StringComparison.OrdinalIgnoreCase) ?? false)
                || (ouiVendor?.Contains("tenda", StringComparison.OrdinalIgnoreCase) ?? false);
            result = RouterCompatibility.Unsupported(inferredBrand ?? ouiVendor, inferredModel, ip, isTenda);
        }
        else
        {
            if (IsLikelyHotspot(ip, ouiVendor, isRandomizedMAC))
            {
                result = RouterCompatibility.MobileHotspot(ip);
            }
            else if (!string.IsNullOrEmpty(ouiVendor))
            {
                var isTenda = ouiVendor.Contains("tenda", StringComparison.OrdinalIgnoreCase);
                result = RouterCompatibility.Unsupported(ouiVendor, null, ip, isTenda);
            }
            else
            {
                result = RouterCompatibility.Unsupported(null, null, ip, false);
            }
        }

        if (gatewayMAC is not null)
        {
            RouterCompatibilityCache.Save(result, gatewayMAC);
        }

        return result;
    }

    public static string? LookupGatewayMAC(string ip)
    {
        if (!IPAddress.TryParse(ip, out var address) || address.AddressFamily != System.Net.Sockets.AddressFamily.InterNetwork)
        {
            return null;
        }

        try
        {
            var destIp = BitConverter.ToInt32(address.GetAddressBytes(), 0);
            var macAddr = new byte[6];
            var macAddrLen = (uint)macAddr.Length;
            var res = SendARP(destIp, 0, macAddr, ref macAddrLen);
            if (res != 0 || macAddrLen != 6)
            {
                return null;
            }

            return string.Join(":", macAddr.Select(b => b.ToString("X2")));
        }
        catch
        {
            return null;
        }
    }

    private sealed record HttpProbeResult(bool Reached, bool IsTendaGoAhead, string ServerHeader, string PageTitle, string BodySnippet);

    private static async Task<HttpProbeResult> ProbeHttpAsync(string host, CancellationToken ct)
    {
        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, $"http://{host}/");
            req.Headers.CacheControl = new System.Net.Http.Headers.CacheControlHeaderValue { NoCache = true };

            using var resp = await ProbeHttp.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
            var server = resp.Headers.TryGetValues("Server", out var srvVals) ? string.Join(" ", srvVals) : string.Empty;
            var setCookie = resp.Headers.TryGetValues("Set-Cookie", out var ckVals) ? string.Join(" ", ckVals) : string.Empty;

            var body = string.Empty;
            try
            {
                var full = await resp.Content.ReadAsStringAsync(ct);
                body = full.Length > 4096 ? full[..4096] : full;
            }
            catch { }

            var title = ExtractHtmlTitle(body) ?? string.Empty;

            var isGoAheadTenda = server.Contains("GoAhead-Webs", StringComparison.OrdinalIgnoreCase)
                || setCookie.Contains("ecos_pw", StringComparison.OrdinalIgnoreCase)
                || (body.Contains("tenda", StringComparison.OrdinalIgnoreCase)
                    && body.Contains("goform", StringComparison.OrdinalIgnoreCase));

            if (isGoAheadTenda)
            {
                return new HttpProbeResult(true, true, server, title, string.Empty);
            }

            var snippet = body.Length > 1024 ? body[..1024] : body;
            return new HttpProbeResult(true, false, server, title, snippet);
        }
        catch
        {
            return new HttpProbeResult(false, false, string.Empty, string.Empty, string.Empty);
        }
    }

    private static string? ExtractHtmlTitle(string html)
    {
        var start = html.IndexOf("<title>", StringComparison.OrdinalIgnoreCase);
        if (start < 0) return null;
        start += 7;
        var end = html.IndexOf("</title>", start, StringComparison.OrdinalIgnoreCase);
        if (end < 0) return null;
        var raw = html[start..end].Trim();
        return string.IsNullOrEmpty(raw) ? null : raw;
    }

    private static string? InferBrand(string lowerText, string? ouiVendor)
    {
        foreach (var (keyword, display) in KnownBrands)
        {
            if (lowerText.Contains(keyword, StringComparison.Ordinal))
            {
                return display;
            }
        }
        return ouiVendor;
    }

    private static string? InferModel(string title, string? brand)
    {
        var cleaned = title.Trim();
        if (GenericTitles.Contains(cleaned)) return null;
        if (brand is not null && cleaned.Equals(brand, StringComparison.OrdinalIgnoreCase)) return null;
        return cleaned.Length > 40 ? cleaned[..40] : cleaned;
    }

    private static bool IsLikelyHotspot(string ip, string? ouiVendor, bool isRandomizedMAC)
    {
        if (ip is "172.20.10.1" or "192.168.43.1" or "192.168.137.1" || ip.StartsWith("10.", StringComparison.Ordinal))
        {
            return true;
        }
        if (isRandomizedMAC)
        {
            return true;
        }
        if (!string.IsNullOrEmpty(ouiVendor))
        {
            foreach (var pv in PhoneVendors)
            {
                if (ouiVendor.Contains(pv, StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
        }
        return false;
    }

    [DllImport("iphlpapi.dll", ExactSpelling = true)]
    private static extern int SendARP(int destIp, int srcIp, byte[] macAddr, ref uint physicalAddrLen);
}
