using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using INetwork.Models;

namespace INetwork.Services;

public sealed class TendaRouterAdapter : IDisposable
{
    private readonly CookieContainer _cookies = new();
    private readonly HttpClient _http;
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNameCaseInsensitive = true
    };

    public string Host { get; private set; }
    private string? _password;

    public TendaRouterAdapter(string host = AppConfig.DefaultRouterHost, string? password = null)
    {
        Host = host;
        _password = password;

        var handler = new HttpClientHandler
        {
            CookieContainer = _cookies,
            UseCookies = true,
            AllowAutoRedirect = false
        };

        _http = new HttpClient(handler)
        {
            Timeout = TimeSpan.FromSeconds(6)
        };
    }

    public void Configure(string host, string? password)
    {
        Host = host.Trim();
        _password = password;
    }

    public async Task<RouterStatusSnapshot> FetchStatusAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getStatus", "internetStatus,deviceStatistics", ct);
        var payload = JsonSerializer.Deserialize<TendaStatusResponse>(json, JsonOptions)
            ?? throw new InvalidOperationException("Invalid response from router.");

        var stats = payload.DeviceStastics;
        var wanStatus = payload.InternetStatus?.WanConnectStatus ?? string.Empty;
        var hasInternet = wanStatus.Length >= 3 && wanStatus[2] == '1';

        _ = int.TryParse(stats?.StatusOnlineNumber, NumberStyles.Integer, CultureInfo.InvariantCulture, out var onlineCount);
        _ = int.TryParse(stats?.StatusBlackNum, NumberStyles.Integer, CultureInfo.InvariantCulture, out var blockedCount);
        _ = double.TryParse(stats?.StatusDownSpeed, NumberStyles.Float, CultureInfo.InvariantCulture, out var downSpeed);
        _ = double.TryParse(stats?.StatusUpSpeed, NumberStyles.Float, CultureInfo.InvariantCulture, out var upSpeed);

        var overview = new RouterOverview(
            OnlineCount: onlineCount,
            BlockedCount: blockedCount,
            TotalDownloadKBps: downSpeed,
            TotalUploadKBps: upSpeed,
            IsConnected: true,
            HasInternet: hasInternet);

        return new RouterStatusSnapshot(overview, DateTimeOffset.Now);
    }

    public async Task<RouterQosSnapshot> FetchQosAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getQos", "localhost,onlineList,blackList", ct);
        var payload = JsonSerializer.Deserialize<TendaQosResponse>(json, JsonOptions)
            ?? throw new InvalidOperationException("Invalid QoS response from router.");

        var localhostIP = payload.Localhost?.Localhost ?? string.Empty;

        var onlineDevices = (payload.OnlineList ?? []).Select(item =>
        {
            var mac = NetworkFormatting.NormalizeMAC(item.QosListMac ?? string.Empty);
            _ = double.TryParse(item.QosListDownLimit, NumberStyles.Float, CultureInfo.InvariantCulture, out var rawDownLim);
            _ = double.TryParse(item.QosListUpLimit, NumberStyles.Float, CultureInfo.InvariantCulture, out var rawUpLim);
            var downLim = rawDownLim >= AppConfig.TendaUnlimitedKBps ? 0 : Math.Max(0, (int)rawDownLim);
            var upLim = rawUpLim >= AppConfig.TendaUnlimitedKBps ? 0 : Math.Max(0, (int)rawUpLim);
            var ip = item.QosListIP ?? string.Empty;

            _ = double.TryParse(item.QosListDownSpeed, NumberStyles.Float, CultureInfo.InvariantCulture, out var downSpd);
            _ = double.TryParse(item.QosListUpSpeed, NumberStyles.Float, CultureInfo.InvariantCulture, out var upSpd);

            return new LiveDevice(
                MacAddress: mac,
                IpAddress: ip,
                RouterHostname: item.QosListHostname ?? "Unknown",
                RouterRemark: item.QosListRemark ?? string.Empty,
                ConnectType: item.QosListConnectType ?? "wifi",
                DownloadSpeedKBps: downSpd,
                UploadSpeedKBps: upSpd,
                DownloadLimitKBps: downLim,
                UploadLimitKBps: upLim,
                IsBlocked: string.Equals(item.QosListAccess, "false", StringComparison.OrdinalIgnoreCase),
                IsThisDevice: !string.IsNullOrEmpty(localhostIP) && ip == localhostIP);
        }).Where(d => !string.IsNullOrEmpty(d.MacAddress)).ToList();

        var blockedDevices = (payload.BlackList ?? []).Select(item =>
        {
            var mac = NetworkFormatting.NormalizeMAC(item.QosListMac ?? string.Empty);
            return new LiveDevice(
                MacAddress: mac,
                IpAddress: item.QosListIP ?? string.Empty,
                RouterHostname: item.QosListHostname ?? "Unknown",
                RouterRemark: item.QosListRemark ?? string.Empty,
                ConnectType: item.QosListConnectType ?? "wifi",
                DownloadSpeedKBps: 0,
                UploadSpeedKBps: 0,
                DownloadLimitKBps: 0,
                UploadLimitKBps: 0,
                IsBlocked: true,
                IsThisDevice: false);
        }).Where(d => !string.IsNullOrEmpty(d.MacAddress)).ToList();

        return new RouterQosSnapshot(onlineDevices, blockedDevices, localhostIP, DateTimeOffset.Now);
    }

    public async Task ApplyDevicePolicyAsync(DevicePolicyUpdate update, CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getQos", "localhost,onlineList,blackList", ct);
        var payload = JsonSerializer.Deserialize<TendaQosResponse>(json, JsonOptions)
            ?? throw new InvalidOperationException("Invalid QoS response from router.");

        var targetMac = NetworkFormatting.NormalizeMAC(update.MacAddress);
        var allItems = new List<TendaQosDeviceItem>();
        if (payload.OnlineList is not null) allItems.AddRange(payload.OnlineList);
        if (payload.BlackList is not null) allItems.AddRange(payload.BlackList);

        var rows = new List<string>();
        var foundTarget = false;

        foreach (var item in allItems)
        {
            var mac = NetworkFormatting.NormalizeMAC(item.QosListMac ?? string.Empty);
            if (string.IsNullOrEmpty(mac)) continue;
            var hostname = SanitizeField(item.QosListHostname ?? "Unknown");

            if (mac == targetMac)
            {
                foundTarget = true;
                var remark = SanitizeRemark(update.CustomName, hostname);
                var access = update.IsBlocked ? "false" : "true";
                var upVal = EncodeLimit(update.UploadLimitKBps, update.IsBlocked);
                var downVal = EncodeLimit(update.DownloadLimitKBps, update.IsBlocked);
                rows.Add($"{hostname}\t{remark}\t{mac.ToLowerInvariant()}\t{upVal}\t{downVal}\t{access}");
            }
            else
            {
                var remark = SanitizeRemark(item.QosListRemark ?? string.Empty, hostname);
                var isBlocked = string.Equals(item.QosListAccess, "false", StringComparison.OrdinalIgnoreCase);
                _ = double.TryParse(item.QosListUpLimit, NumberStyles.Float, CultureInfo.InvariantCulture, out var upRaw);
                _ = double.TryParse(item.QosListDownLimit, NumberStyles.Float, CultureInfo.InvariantCulture, out var downRaw);
                var upVal = EncodeLimit(upRaw >= AppConfig.TendaUnlimitedKBps ? 0 : (int)upRaw, isBlocked);
                var downVal = EncodeLimit(downRaw >= AppConfig.TendaUnlimitedKBps ? 0 : (int)downRaw, isBlocked);
                var access = isBlocked ? "false" : "true";
                rows.Add($"{hostname}\t{remark}\t{mac.ToLowerInvariant()}\t{upVal}\t{downVal}\t{access}");
            }
        }

        if (!foundTarget)
        {
            var remark = SanitizeRemark(update.CustomName, "Device");
            var access = update.IsBlocked ? "false" : "true";
            var upVal = EncodeLimit(update.UploadLimitKBps, update.IsBlocked);
            var downVal = EncodeLimit(update.DownloadLimitKBps, update.IsBlocked);
            rows.Add($"Unknown\t{remark}\t{targetMac.ToLowerInvariant()}\t{upVal}\t{downVal}\t{access}");
        }

        var qosBody = string.Join("\n", rows);
        var form = new Dictionary<string, string>
        {
            ["module1"] = "qosList",
            ["qosList"] = qosBody
        };
        await PostFormAsync("/goform/setQos", form, ct);
    }

    private static string EncodeLimit(int kbps, bool isBlocked)
    {
        if (isBlocked) return "0";
        if (kbps <= 0 || kbps >= AppConfig.TendaUnlimitedKBps) return AppConfig.TendaUnlimitedKBps.ToString(CultureInfo.InvariantCulture);
        return kbps.ToString(CultureInfo.InvariantCulture);
    }

    private static string SanitizeField(string input)
    {
        return input.Replace('\t', ' ').Replace('\n', ' ').Replace('\r', ' ').Trim();
    }

    private static string SanitizeRemark(string remark, string fallbackHostname)
    {
        var clean = SanitizeField(remark);
        if (clean.Equals(fallbackHostname, StringComparison.OrdinalIgnoreCase))
        {
            return string.Empty;
        }
        return clean.Length > 32 ? clean[..32] : clean;
    }

    private async Task<string> GetModulesAsync(string path, string modules, CancellationToken ct, bool allowAuthRetry = true)
    {
        var random = Random.Shared.NextDouble().ToString("0.################", CultureInfo.InvariantCulture);
        var uri = new Uri($"http://{Host}{path}?random={random}&modules={modules}");

        using var response = await _http.GetAsync(uri, ct);

        if (response.StatusCode is HttpStatusCode.Found or HttpStatusCode.Redirect or HttpStatusCode.Unauthorized)
        {
            if (allowAuthRetry && !string.IsNullOrEmpty(_password))
            {
                await LoginAsync(ct);
                return await GetModulesAsync(path, modules, ct, allowAuthRetry: false);
            }
            throw new RouterAuthRequiredException();
        }

        response.EnsureSuccessStatusCode();
        var body = (await response.Content.ReadAsStringAsync(ct)).Trim();

        if (body.StartsWith('<'))
        {
            if (allowAuthRetry && !string.IsNullOrEmpty(_password))
            {
                await LoginAsync(ct);
                return await GetModulesAsync(path, modules, ct, allowAuthRetry: false);
            }
            throw new RouterAuthRequiredException();
        }

        return body;
    }

    private async Task PostFormAsync(string path, Dictionary<string, string> fields, CancellationToken ct, bool allowAuthRetry = true)
    {
        var encoded = string.Join("&", fields.Select(kv => $"{Uri.EscapeDataString(kv.Key)}={Uri.EscapeDataString(kv.Value)}"));
        using var content = new StringContent(encoded, Encoding.UTF8, "application/x-www-form-urlencoded");
        using var response = await _http.PostAsync(new Uri($"http://{Host}{path}"), content, ct);

        if (response.StatusCode is HttpStatusCode.Found or HttpStatusCode.Redirect or HttpStatusCode.Unauthorized)
        {
            if (allowAuthRetry && !string.IsNullOrEmpty(_password))
            {
                await LoginAsync(ct);
                await PostFormAsync(path, fields, ct, allowAuthRetry: false);
                return;
            }
            throw new RouterAuthRequiredException();
        }

        response.EnsureSuccessStatusCode();
    }

    private async Task LoginAsync(CancellationToken ct)
    {
        var encoded = Convert.ToBase64String(Encoding.UTF8.GetBytes(_password ?? string.Empty));
        using var content = new StringContent($"password={Uri.EscapeDataString(encoded)}", Encoding.UTF8, "application/x-www-form-urlencoded");
        using var response = await _http.PostAsync(new Uri($"http://{Host}/login/Auth"), content, ct);
        if ((int)response.StatusCode >= 400)
        {
            throw new RouterAuthRequiredException();
        }
    }

    public void Dispose()
    {
        _http.Dispose();
    }

    private sealed class TendaStatusResponse
    {
        [JsonPropertyName("internetStatus")]
        public TendaInternetStatus? InternetStatus { get; set; }

        [JsonPropertyName("deviceStastics")]
        public TendaDeviceStatistics? DeviceStastics { get; set; }
    }

    private sealed class TendaInternetStatus
    {
        [JsonPropertyName("wanConnectStatus")]
        public string? WanConnectStatus { get; set; }
    }

    private sealed class TendaDeviceStatistics
    {
        [JsonPropertyName("statusOnlineNumber")]
        public string? StatusOnlineNumber { get; set; }

        [JsonPropertyName("statusBlackNum")]
        public string? StatusBlackNum { get; set; }

        [JsonPropertyName("statusDownSpeed")]
        public string? StatusDownSpeed { get; set; }

        [JsonPropertyName("statusUpSpeed")]
        public string? StatusUpSpeed { get; set; }
    }

    private sealed class TendaQosResponse
    {
        [JsonPropertyName("localhost")]
        public TendaLocalhost? Localhost { get; set; }

        [JsonPropertyName("onlineList")]
        public List<TendaQosDeviceItem>? OnlineList { get; set; }

        [JsonPropertyName("blackList")]
        public List<TendaQosDeviceItem>? BlackList { get; set; }
    }

    private sealed class TendaLocalhost
    {
        [JsonPropertyName("localhost")]
        public string? Localhost { get; set; }
    }

    private sealed class TendaQosDeviceItem
    {
        [JsonPropertyName("qosListHostname")]
        public string? QosListHostname { get; set; }

        [JsonPropertyName("qosListRemark")]
        public string? QosListRemark { get; set; }

        [JsonPropertyName("qosListIP")]
        public string? QosListIP { get; set; }

        [JsonPropertyName("qosListMac")]
        public string? QosListMac { get; set; }

        [JsonPropertyName("qosListConnectType")]
        public string? QosListConnectType { get; set; }

        [JsonPropertyName("qosListDownSpeed")]
        public string? QosListDownSpeed { get; set; }

        [JsonPropertyName("qosListUpSpeed")]
        public string? QosListUpSpeed { get; set; }

        [JsonPropertyName("qosListDownLimit")]
        public string? QosListDownLimit { get; set; }

        [JsonPropertyName("qosListUpLimit")]
        public string? QosListUpLimit { get; set; }

        [JsonPropertyName("qosListAccess")]
        public string? QosListAccess { get; set; }
    }
}
