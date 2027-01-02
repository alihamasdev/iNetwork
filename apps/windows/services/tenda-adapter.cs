using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using INetwork.Models;

namespace INetwork.Services;

public sealed class RouterQuickSetupRequiredException(Uri setupUri)
    : Exception($"Router requires initial setup at {setupUri.AbsoluteUri}.")
{
    public Uri SetupUri { get; } = setupUri;
}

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
        var internetStatus = new InternetConnectionStatus(wanStatus);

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
            HasInternet: internetStatus.Tone == InternetConnectionTone.Connected,
            WanConnectStatus: wanStatus);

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

    // ==================== Static IP & DHCP Pool ====================

    public async Task<(List<StaticIPReservation> Reservations, DhcpPoolConfig Pool)> FetchStaticIPsAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getNAT", "staticIPList,lanCfg", ct);
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        var pool = ParseLanCfg(root);
        var list = new List<StaticIPReservation>();
        if (root.TryGetProperty("staticIPList", out var arr) && arr.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in arr.EnumerateArray())
            {
                var ip = GetStr(item, "staticIP").Trim();
                var mac = NetworkFormatting.NormalizeMAC(GetStr(item, "staticMac"));
                var remark = GetStr(item, "staticRemark").Trim();
                if (!string.IsNullOrEmpty(ip) && !string.IsNullOrEmpty(mac))
                {
                    list.Add(new StaticIPReservation(ip, mac, remark));
                }
            }
        }
        return (list, pool);
    }

    public async Task SaveStaticIPsAsync(IEnumerable<StaticIPReservation> reservations, CancellationToken ct = default)
    {
        var rows = reservations.Select(r =>
            $"{r.IpAddress}\t{NetworkFormatting.NormalizeMAC(r.MacAddress).ToLowerInvariant()}\t{SanitizeField(r.Remark)}\t");
        await PostFormAsync("/goform/setNAT", new Dictionary<string, string>
        {
            ["module1"] = "staticIPList",
            ["staticList"] = string.Join("\n", rows)
        }, ct);
    }

    // ==================== Port Forwarding ====================

    public async Task<(List<PortForwardingRule> Rules, DhcpPoolConfig Pool)> FetchPortForwardingAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getNAT", "portList,lanCfg", ct);
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        var pool = ParseLanCfg(root);
        var list = new List<PortForwardingRule>();
        if (root.TryGetProperty("portList", out var arr) && arr.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in arr.EnumerateArray())
            {
                var ip = GetStr(item, "portListIntranetIP").Trim();
                var inP = int.TryParse(GetStr(item, "portListIntranetPort").Trim(), out var ipn) ? ipn : 0;
                var extP = int.TryParse(GetStr(item, "portListExtranetPort").Trim(), out var epn) ? epn : 0;
                var proto = GetStr(item, "portListProtocol").Trim().ToLowerInvariant();
                if (string.IsNullOrEmpty(proto)) proto = "both";
                if (!string.IsNullOrEmpty(ip) && inP > 0 && extP > 0)
                {
                    list.Add(new PortForwardingRule(ip, inP, extP, proto));
                }
            }
        }
        return (list, pool);
    }

    public async Task SavePortForwardingAsync(IEnumerable<PortForwardingRule> rules, CancellationToken ct = default)
    {
        var rows = rules.Select(r => $"{r.InternalIP};{r.InternalPort};{r.ExternalPort};{r.Protocol}");
        await PostFormAsync("/goform/setNAT", new Dictionary<string, string>
        {
            ["module1"] = "portList",
            ["portList"] = string.Join("~", rows)
        }, ct);
    }

    // ==================== Remote Access ====================

    public async Task<RemoteAccessSettings> FetchRemoteAccessAsync(CancellationToken ct = default)
    {
        var sysJson = await GetModulesAsync("/goform/getSysTools", "remoteWeb,lanCfg", ct);
        using var sysDoc = JsonDocument.Parse(sysJson);
        var root = sysDoc.RootElement;

        var enabled = false;
        var accessType = "any";
        var customIP = string.Empty;
        var port = 8080;
        var lanIP = Host;
        var lanMask = "255.255.255.0";

        if (root.TryGetProperty("remoteWeb", out var rw))
        {
            enabled = GetStr(rw, "remoteWebEn").Equals("true", StringComparison.OrdinalIgnoreCase);
            var rawType = GetStr(rw, "remoteWebType").Trim().ToLowerInvariant();
            accessType = rawType == "specified" ? "specified" : "any";
            customIP = GetStr(rw, "remoteWebIP").Trim();
            if (int.TryParse(GetStr(rw, "remoteWebPort").Trim(), out var parsedPort) && parsedPort > 0)
            {
                port = parsedPort;
            }
        }
        if (root.TryGetProperty("lanCfg", out var lan))
        {
            var l = GetStr(lan, "lanIP").Trim();
            if (!string.IsNullOrEmpty(l)) lanIP = l;
            var m = GetStr(lan, "lanMask").Trim();
            if (!string.IsNullOrEmpty(m)) lanMask = m;
        }

        var wanIP = string.Empty;
        try
        {
            var wanJson = await GetModulesAsync("/goform/getWAN", "wanBasicCfg", ct);
            using var wanDoc = JsonDocument.Parse(wanJson);
            if (wanDoc.RootElement.TryGetProperty("wanBasicCfg", out var wb))
            {
                wanIP = GetStr(wb, "wanIP").Trim();
            }
        }
        catch { }

        return new RemoteAccessSettings(enabled, accessType, customIP, port, wanIP, lanIP, lanMask);
    }

    public async Task SaveRemoteAccessAsync(RemoteAccessSettings settings, CancellationToken ct = default)
    {
        await PostFormAsync("/goform/setSysTools", new Dictionary<string, string>
        {
            ["module1"] = "remoteWeb",
            ["remoteWebEn"] = settings.IsEnabled ? "true" : "false",
            ["remoteWebType"] = settings.AccessType,
            ["remoteWebIP"] = settings.AccessType == "specified" ? settings.CustomIP.Trim() : string.Empty,
            ["remoteWebPort"] = settings.Port.ToString(CultureInfo.InvariantCulture)
        }, ct);
    }

    // ==================== Wireless ====================

    public async Task<WifiSettings> FetchWifiSettingsAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getWifi", "wifiEn,wifiBasicCfg,wifiAdvCfg,wifiPower", ct);
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        var isEnabled = !root.TryGetProperty("wifiEn", out var we) || !GetStr(we, "wifiEn").Equals("false", StringComparison.OrdinalIgnoreCase);
        var ssid = root.TryGetProperty("wifiBasicCfg", out var wb) ? GetStr(wb, "wifiSSID") : string.Empty;
        var rawSec = (root.TryGetProperty("wifiBasicCfg", out wb) ? GetStr(wb, "wifiSecurityMode") : "wpa&wpa2")
            .Trim()
            .ToLowerInvariant();
        var sec = rawSec == "wpawpa2-psk" ? "wpa&wpa2" : (string.IsNullOrEmpty(rawSec) ? "wpa&wpa2" : rawSec);
        var pwd = root.TryGetProperty("wifiBasicCfg", out wb) ? GetStr(wb, "wifiPwd") : string.Empty;
        var hide = root.TryGetProperty("wifiBasicCfg", out wb) && GetStr(wb, "wifiHideSSID").Equals("true", StringComparison.OrdinalIgnoreCase);

        var mode = root.TryGetProperty("wifiAdvCfg", out var wa) ? GetStr(wa, "wifiMode") : "bgn";
        var ch = root.TryGetProperty("wifiAdvCfg", out wa) ? GetStr(wa, "wifiChannel") : "0";
        var curCh = root.TryGetProperty("wifiAdvCfg", out wa) ? GetStr(wa, "wifiChannelCurrent") : "—";
        var bw = root.TryGetProperty("wifiAdvCfg", out wa) ? GetStr(wa, "wifiBandwidth") : "auto";
        var curBw = root.TryGetProperty("wifiAdvCfg", out wa) ? GetStr(wa, "wifiBandwidthCurrent") : "—";

        var power = root.TryGetProperty("wifiPower", out var wp) ? GetStr(wp, "wifiPower") : "high";

        return new WifiSettings(
            isEnabled,
            ssid,
            string.IsNullOrEmpty(sec) ? "wpa2-psk" : sec.ToLowerInvariant(),
            pwd,
            hide,
            string.IsNullOrEmpty(mode) ? "bgn" : mode,
            string.IsNullOrEmpty(ch) ? "0" : ch,
            string.IsNullOrEmpty(curCh) ? "—" : curCh,
            string.IsNullOrEmpty(bw) ? "auto" : bw,
            string.IsNullOrEmpty(curBw) ? "—" : curBw,
            string.IsNullOrEmpty(power) ? "high" : power.ToLowerInvariant());
    }

    public async Task SaveWifiSettingsAsync(WifiSettings settings, CancellationToken ct = default)
    {
        await PostFormAsync("/goform/setWifi", new Dictionary<string, string>
        {
            ["module1"] = "wifiEn",
            ["wifiEn"] = settings.IsEnabled ? "true" : "false",
            ["module2"] = "wifiBasicCfg",
            ["wifiSSID"] = settings.Ssid,
            ["wifiSecurityMode"] = settings.SecurityMode,
            ["wifiPwd"] = settings.SecurityMode == "none" ? string.Empty : settings.Password,
            ["wifiHideSSID"] = settings.HideSsid ? "true" : "false",
            ["module3"] = "wifiAdvCfg",
            ["wifiMode"] = settings.Mode,
            ["wifiChannel"] = settings.Channel,
            ["wifiBandwidth"] = settings.Bandwidth,
            ["module4"] = "wifiPower",
            ["wifiPower"] = settings.PowerLevel
        }, ct);
    }

    // ==================== Internet (WAN) ====================

    public async Task<InternetSettingsSnapshot> FetchInternetSettingsAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getWAN", "lanCfg,wanBasicCfg,wanAdvCfg,internetStatus", ct);
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        var activeType = InternetConnectionType.Dhcp;
        var profiles = new Dictionary<InternetConnectionType, InternetProfileConfig>();

        if (root.TryGetProperty("wanBasicCfg", out var wb))
        {
            activeType = InternetConnectionTypeExtensions.FromRaw(GetStr(wb, "wanType"));

            var p1 = wb.TryGetProperty("pppoe", out var e1) ? e1 : wb;
            profiles[InternetConnectionType.Pppoe] = new InternetProfileConfig
            {
                UserName = GetStr(p1, "wanPPPoEUser"),
                Password = GetStr(p1, "wanPPPoEPwd"),
                Mtu = NonEmpty(GetStr(p1, "wanMtu"), "1480"),
                ServerName = GetStr(p1, "wanServerName"),
                ServiceName = GetStr(p1, "wanServiceName")
            };

            var p2 = wb.TryGetProperty("pppoe2", out var e2) ? e2 : default;
            profiles[InternetConnectionType.Pppoe2] = new InternetProfileConfig
            {
                UserName = GetStr(p2, "wanPPPoEUser"),
                Password = GetStr(p2, "wanPPPoEPwd"),
                Mtu = NonEmpty(GetStr(p2, "wanMtu"), "1480"),
                ServerName = GetStr(p2, "wanServerName"),
                ServiceName = GetStr(p2, "wanServiceName"),
                IpType = NonEmpty(GetStr(p2, "ipType").ToLowerInvariant(), "auto"),
                IpAddress = GetStr(p2, "manualIp"),
                SubnetMask = GetStr(p2, "manualMask"),
                DefaultGateway = GetStr(p2, "manualGateway"),
                PreferredDns = GetStr(p2, "manualPrimaryDns"),
                AlternateDns = GetStr(p2, "manualSecondaryDns")
            };

            var ps = wb.TryGetProperty("static", out var es) ? es : wb;
            profiles[InternetConnectionType.StaticIP] = new InternetProfileConfig
            {
                Mtu = NonEmpty(GetStr(ps, "wanMtu"), "1500"),
                IpAddress = NonEmpty(GetStr(ps, "wanIP"), GetStr(wb, "wanIP")),
                SubnetMask = NonEmpty(GetStr(ps, "wanMask"), GetStr(wb, "wanMask")),
                DefaultGateway = NonEmpty(GetStr(ps, "wanGateway"), GetStr(wb, "wanGateway")),
                PreferredDns = NonEmpty(GetStr(ps, "wanDns1"), GetStr(wb, "wanDns1")),
                AlternateDns = NonEmpty(GetStr(ps, "wanDns2"), GetStr(wb, "wanDns2"))
            };

            var pd = wb.TryGetProperty("dhcp", out var ed) ? ed : default;
            profiles[InternetConnectionType.Dhcp] = new InternetProfileConfig
            {
                Mtu = NonEmpty(GetStr(pd, "wanMtu"), "1500")
            };

            var pp = wb.TryGetProperty("pptp", out var ep) ? ep : default;
            profiles[InternetConnectionType.Pptp] = new InternetProfileConfig
            {
                ServerAddr = GetStr(pp, "pptpServerAddr"),
                UserName = GetStr(pp, "pptpUserName"),
                Password = GetStr(pp, "pptpUserPassword"),
                Mtu = NonEmpty(GetStr(pp, "wanMtu"), "1452"),
                IpType = NonEmpty(GetStr(pp, "ipType").ToLowerInvariant(), "auto"),
                IpAddress = GetStr(pp, "manualIp"),
                SubnetMask = GetStr(pp, "manualMask"),
                DefaultGateway = GetStr(pp, "manualGateway"),
                PreferredDns = GetStr(pp, "manualPrimaryDns"),
                AlternateDns = GetStr(pp, "manualSecondaryDns")
            };

            var pl = wb.TryGetProperty("l2tp", out var el) ? el : default;
            profiles[InternetConnectionType.L2tp] = new InternetProfileConfig
            {
                ServerAddr = GetStr(pl, "l2tpServerAddr"),
                UserName = GetStr(pl, "l2tpUserName"),
                Password = GetStr(pl, "l2tpUserPassword"),
                Mtu = NonEmpty(GetStr(pl, "wanMtu"), "1452"),
                IpType = NonEmpty(GetStr(pl, "ipType").ToLowerInvariant(), "auto"),
                IpAddress = GetStr(pl, "manualIp"),
                SubnetMask = GetStr(pl, "manualMask"),
                DefaultGateway = GetStr(pl, "manualGateway"),
                PreferredDns = GetStr(pl, "manualPrimaryDns"),
                AlternateDns = GetStr(pl, "manualSecondaryDns")
            };
        }

        var lanIP = Host;
        var lanMask = "255.255.255.0";
        if (root.TryGetProperty("lanCfg", out var lan))
        {
            lanIP = NonEmpty(GetStr(lan, "lanIP"), Host);
            lanMask = NonEmpty(GetStr(lan, "lanMask"), "255.255.255.0");
        }

        var hostMac = root.TryGetProperty("wanAdvCfg", out var wa) ? GetStr(wa, "macHost").Trim() : string.Empty;
        var status = root.TryGetProperty("internetStatus", out var st) ? GetStr(st, "wanConnectStatus").Trim() : string.Empty;

        return new InternetSettingsSnapshot(activeType, profiles, lanIP, lanMask, hostMac, status);
    }

    public async Task SaveInternetSettingsAsync(InternetConnectionType type, InternetProfileConfig p, CancellationToken ct = default)
    {
        var ipTypeValue = type.SupportsAddressType() ? p.IpType : "auto";
        var isStatic = type == InternetConnectionType.StaticIP;
        var isManual = type.SupportsAddressType() && p.IpType == "manual";

        var form = new Dictionary<string, string>
        {
            ["module1"] = "wanBasicCfg",
            ["wanType"] = type.RawValue(),
            ["ipType"] = ipTypeValue,
            ["wanPPPoEUser"] = type is InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2 ? p.UserName : string.Empty,
            ["wanPPPoEPwd"] = type is InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2 ? p.Password : string.Empty,
            ["wanIP"] = isStatic ? p.IpAddress : string.Empty,
            ["wanMask"] = isStatic ? p.SubnetMask : string.Empty,
            ["wanGateway"] = isStatic ? p.DefaultGateway : string.Empty,
            ["wanDns1"] = isStatic ? p.PreferredDns : string.Empty,
            ["wanDns2"] = isStatic ? p.AlternateDns : string.Empty,
            ["pptpServerAddr"] = type == InternetConnectionType.Pptp ? p.ServerAddr : string.Empty,
            ["pptpUserName"] = type == InternetConnectionType.Pptp ? p.UserName : string.Empty,
            ["pptpUserPassword"] = type == InternetConnectionType.Pptp ? p.Password : string.Empty,
            ["l2tpServerAddr"] = type == InternetConnectionType.L2tp ? p.ServerAddr : string.Empty,
            ["l2tpUserName"] = type == InternetConnectionType.L2tp ? p.UserName : string.Empty,
            ["l2tpUserPassword"] = type == InternetConnectionType.L2tp ? p.Password : string.Empty,
            ["wanMtu"] = p.Mtu.Trim(),
            ["wanServerName"] = type is InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2 ? p.ServerName : string.Empty,
            ["wanServiceName"] = type is InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2 ? p.ServiceName : string.Empty,
            ["manualIp"] = isManual ? p.IpAddress : string.Empty,
            ["manualMask"] = isManual ? p.SubnetMask : string.Empty,
            ["manualGateway"] = isManual ? p.DefaultGateway : string.Empty,
            ["manualPrimaryDns"] = isManual ? p.PreferredDns : string.Empty,
            ["manualSecondaryDns"] = isManual ? p.AlternateDns : string.Empty
        };

        await PostFormAsync("/goform/setWAN", form, ct);
    }

    public async Task CloneHostMacAsync(string macAddress, CancellationToken ct = default)
    {
        await PostFormAsync("/goform/setMacClone", new Dictionary<string, string>
        {
            ["module1"] = "wanAdvCfg",
            ["macClone"] = "clone",
            ["wanMAC"] = macAddress
        }, ct);
    }

    private static string NonEmpty(string value, string fallback) =>
        string.IsNullOrWhiteSpace(value) ? fallback : value.Trim();

    // ==================== Administration ====================

    public async Task<RouterManagementInfo> FetchManagementInfoAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getSysTools", "softWare,wifiRelay", ct);
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        var version = "—";
        var autoMaint = false;
        var relay = "disabled";

        if (root.TryGetProperty("softWare", out var sw))
        {
            var v = GetStr(sw, "softVersion").Trim();
            if (!string.IsNullOrEmpty(v)) version = v;
            autoMaint = GetStr(sw, "autoMaintenanceEn").Equals("true", StringComparison.OrdinalIgnoreCase);
        }
        if (root.TryGetProperty("wifiRelay", out var wr))
        {
            var r = GetStr(wr, "wifiRelayType").Trim().ToLowerInvariant();
            if (!string.IsNullOrEmpty(r)) relay = r;
        }

        return new RouterManagementInfo(version, autoMaint, relay);
    }

    public async Task SetAutoMaintenanceAsync(bool enabled, CancellationToken ct = default)
    {
        await PostFormAsync("/goform/setSysTools", new Dictionary<string, string>
        {
            ["module1"] = "softWare",
            ["autoMaintenanceEn"] = enabled ? "true" : "false"
        }, ct);
    }

    public async Task<bool> FetchHasLoginPasswordAsync(CancellationToken ct = default)
    {
        var json = await GetModulesAsync("/goform/getSysTools", "loginAuth", ct);
        using var doc = JsonDocument.Parse(json);
        if (doc.RootElement.TryGetProperty("loginAuth", out var auth))
        {
            return GetStr(auth, "hasLoginPwd").Equals("true", StringComparison.OrdinalIgnoreCase);
        }
        return false;
    }

    public async Task RebootRouterAsync(CancellationToken ct = default)
    {
        await PostFormAsync("/goform/sysReboot", new Dictionary<string, string>
        {
            ["module1"] = "sysOperate",
            ["action"] = "reboot"
        }, ct);
    }

    public async Task FactoryResetRouterAsync(CancellationToken ct = default)
    {
        await PostFormAsync("/goform/sysRestore", new Dictionary<string, string>
        {
            ["module1"] = "sysOperate",
            ["action"] = "restore"
        }, ct);
    }

    public async Task<byte[]> DownloadBackupConfigAsync(CancellationToken ct = default)
    {
        var r = Random.Shared.NextDouble().ToString("0.################", CultureInfo.InvariantCulture);
        return await _http.GetByteArrayAsync(new Uri($"http://{Host}/cgi-bin/DownloadCfg/RouterCfm.cfg?{r}"), ct);
    }

    public async Task<byte[]> DownloadSystemLogAsync(CancellationToken ct = default)
    {
        var r = Random.Shared.NextDouble().ToString("0.################", CultureInfo.InvariantCulture);
        return await _http.GetByteArrayAsync(new Uri($"http://{Host}/cgi-bin/DownloadSyslog/RouterSystem.log?{r}"), ct);
    }

    public async Task UploadFileAsync(string path, string fieldName, string fileName, byte[] bytes, CancellationToken ct = default)
    {
        using var content = new MultipartFormDataContent();
        var fileContent = new ByteArrayContent(bytes);
        content.Add(fileContent, fieldName, fileName);
        using var resp = await _http.PostAsync(new Uri($"http://{Host}{path}"), content, ct);
        resp.EnsureSuccessStatusCode();
    }

    private DhcpPoolConfig ParseLanCfg(JsonElement root)
    {
        if (!root.TryGetProperty("lanCfg", out var lan)) return DhcpPoolConfig.Default;
        var lanIP = GetStr(lan, "lanIP").Trim();
        var start = GetStr(lan, "lanDhcpStartIP").Trim();
        var end = GetStr(lan, "lanDhcpEndIP").Trim();
        return new DhcpPoolConfig(
            string.IsNullOrEmpty(lanIP) ? Host : lanIP,
            string.IsNullOrEmpty(start) ? "192.168.0.100" : start,
            string.IsNullOrEmpty(end) ? "192.168.0.200" : end);
    }

    private static string GetStr(JsonElement el, string prop)
    {
        if (el.ValueKind == JsonValueKind.Object && el.TryGetProperty(prop, out var v))
        {
            return v.ValueKind == JsonValueKind.String ? (v.GetString() ?? string.Empty) : v.ToString();
        }
        return string.Empty;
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

        if (TryDetectQuickSetupUri(response, null) is { } redirectSetupUri)
        {
            throw new RouterQuickSetupRequiredException(redirectSetupUri);
        }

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
            if (TryDetectQuickSetupUri(response, body) is { } htmlSetupUri)
            {
                throw new RouterQuickSetupRequiredException(htmlSetupUri);
            }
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

        if (TryDetectQuickSetupUri(response, null) is { } setupUri)
        {
            throw new RouterQuickSetupRequiredException(setupUri);
        }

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

    private Uri? TryDetectQuickSetupUri(HttpResponseMessage response, string? body)
    {
        var baseUri = new Uri($"http://{Host}/");
        var fallbackUri = new Uri(baseUri, "quickset.html");

        if (response.Headers.Location is { } location)
        {
            var locStr = location.ToString();
            if (locStr.Contains("quickset", StringComparison.OrdinalIgnoreCase))
            {
                return location.IsAbsoluteUri ? location : new Uri(baseUri, location);
            }
        }

        if (response.RequestMessage?.RequestUri is { } finalUri &&
            finalUri.AbsolutePath.Contains("quickset", StringComparison.OrdinalIgnoreCase))
        {
            return finalUri;
        }

        if (!string.IsNullOrEmpty(body))
        {
            var preview = body.Length > 512 ? body[..512] : body;
            if (preview.Contains("quickset.html", StringComparison.OrdinalIgnoreCase))
            {
                return fallbackUri;
            }
        }

        return null;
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
