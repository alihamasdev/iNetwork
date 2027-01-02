namespace INetwork.Models;

public enum DeviceCategory
{
    Phone,
    Laptop,
    Desktop,
    Tablet,
    Tv,
    Console,
    Iot,
    Router,
    Unknown
}

public static class DeviceCategoryExtensions
{
    public static string DisplayName(this DeviceCategory category) => category switch
    {
        DeviceCategory.Phone => "Phone",
        DeviceCategory.Laptop => "Laptop",
        DeviceCategory.Desktop => "Desktop",
        DeviceCategory.Tablet => "Tablet",
        DeviceCategory.Tv => "Smart TV",
        DeviceCategory.Console => "Gaming Console",
        DeviceCategory.Iot => "Smart Home / IoT",
        DeviceCategory.Router => "Network Device",
        _ => "Other Device"
    };

    public static string Glyph(this DeviceCategory category) => category switch
    {
        DeviceCategory.Phone => "\uE8EA",    // CellPhone
        DeviceCategory.Laptop => "\uE7F8",   // Laptop / PC
        DeviceCategory.Desktop => "\uE7F4",  // TVMonitor / Desktop
        DeviceCategory.Tablet => "\uE70A",   // Tablet
        DeviceCategory.Tv => "\uE7F4",       // TVMonitor
        DeviceCategory.Console => "\uE7FC",  // Game
        DeviceCategory.Iot => "\uEA80",      // Home / IoT
        DeviceCategory.Router => "\uE968",   // Router / MobSignal
        _ => "\uE774"                        // Globe / Network
    };
}

public enum InternetConnectionTone
{
    Connected,
    Connecting,
    Error
}

public readonly record struct InternetConnectionStatus(string StatusCode)
{
    public InternetConnectionTone Tone
    {
        get
        {
            if (string.IsNullOrEmpty(StatusCode) || StatusCode.Length < 2)
            {
                return InternetConnectionTone.Error;
            }
            return StatusCode[1] switch
            {
                '3' => InternetConnectionTone.Connected,
                '2' => InternetConnectionTone.Connecting,
                _ => InternetConnectionTone.Error
            };
        }
    }

    public string MessageCode =>
        !string.IsNullOrEmpty(StatusCode) && StatusCode.Length >= 7
            ? StatusCode.Substring(3, 4)
            : string.Empty;

    public bool IsCloneMacSuggested => MessageCode == "0205";

    public string Message => MessageCode switch
    {
        "0101" or "0201" or "0301" or "0501" or "0601" or "0801" =>
            "WAN port disconnected! Please connect an Ethernet cable with Internet connectivity to the port.",
        "0102" or "0202" or "0302" or "0502" or "0602" or "0802" =>
            "Disconnected",
        "0103" or "0203" =>
            "Connecting... Detecting the Internet...",
        "0104" or "0204" =>
            "Connected... Accessing the Internet...",
        "0105" =>
            "Internet is inaccessible. Please contact your ISP.",
        "0106" or "0206" or "0306" or "0506" or "0606" or "0806" or "1306" =>
            "You can access the Internet.",
        "0205" =>
            "The router has obtained a valid IP address but cannot access the Internet. Try cloning your MAC address, reconfiguring on another computer, or contacting your ISP.",
        "0207" or "1207" =>
            "IP conflict! Please change the LAN IP address.",
        "0208" or "0308" or "0508" or "0608" or "0808" or "1208" or "1308" =>
            "Error: No response from the remote server. Please contact your ISP.",
        "0303" or "0503" or "0603" or "0803" or "1303" =>
            "Checking the user name and password... Please wait 1-5 minutes.",
        "0304" or "0504" or "0604" or "0804" or "1304" =>
            "Dial-up connection succeeded. Accessing the Internet...",
        "0305" or "0505" or "0605" or "0805" or "1305" =>
            "Dial-up connection succeeded but the internet is inaccessible. Please contact your ISP.",
        "0307" or "0507" or "0607" or "0807" or "1307" =>
            "Failed! Please confirm your user name and password and try again.",
        "1102" or "1202" or "1302" =>
            "No bridge in WISP mode.",
        "1103" or "1203" =>
            "Bridging in WISP mode...",
        "1104" or "1204" =>
            "Bridged successfully in WISP mode. Accessing the internet...",
        "1105" =>
            "Internet is inaccessible. Please contact your ISP.",
        "1106" or "1206" =>
            "Connected! You can access the Internet.",
        "1107" or "1209" or "1309" or "2107" or "2209" or "2309" =>
            "The WiFi password of the upstream device is incorrect.",
        "1205" =>
            "An IP address is obtained but the internet is inaccessible. Please contact your ISP.",
        "2102" or "2202" or "2302" =>
            "No bridge in Universal Repeater mode.",
        "2103" or "2203" or "2303" =>
            "Bridging in Universal Repeater mode...",
        "2104" or "2204" or "2304" =>
            "Bridged successfully in Universal Repeater mode.",
        _ => string.IsNullOrEmpty(StatusCode) ? "Unknown" : $"Status code: {StatusCode}"
    };
}

public sealed record RouterOverview(
    int OnlineCount,
    int BlockedCount,
    double TotalDownloadKBps,
    double TotalUploadKBps,
    bool IsConnected,
    bool HasInternet,
    string WanConnectStatus = "")
{
    public InternetConnectionStatus InternetStatus => new(WanConnectStatus);

    public static readonly RouterOverview Empty = new(0, 0, 0, 0, false, false, string.Empty);
}

public sealed record RouterStatusSnapshot(
    RouterOverview Overview,
    DateTimeOffset FetchedAt);

public sealed record LiveDevice(
    string MacAddress,
    string IpAddress,
    string RouterHostname,
    string RouterRemark,
    string ConnectType,
    double DownloadSpeedKBps,
    double UploadSpeedKBps,
    int DownloadLimitKBps,
    int UploadLimitKBps,
    bool IsBlocked,
    bool IsThisDevice);

public sealed record RouterQosSnapshot(
    List<LiveDevice> OnlineDevices,
    List<LiveDevice> BlockedDevices,
    string LocalhostIP,
    DateTimeOffset FetchedAt);

public sealed record DevicePolicyUpdate(
    string MacAddress,
    string CustomName,
    int DownloadLimitKBps,
    int UploadLimitKBps,
    bool IsBlocked);

public sealed class KnownDevice
{
    public string MacAddress { get; set; } = string.Empty;
    public string? CustomName { get; set; }
    public string LastRouterHostname { get; set; } = "Unknown";
    public string LastIPAddress { get; set; } = string.Empty;
    public string? VendorName { get; set; }
    public DeviceCategory Category { get; set; } = DeviceCategory.Unknown;
    public string DeviceModel { get; set; } = string.Empty;
    public bool IsTrusted { get; set; }
    public int SavedDownloadLimitKBps { get; set; }
    public int SavedUploadLimitKBps { get; set; }
    public bool IsBlocked { get; set; }
    public DateTimeOffset FirstSeenAt { get; set; } = DateTimeOffset.Now;
    public DateTimeOffset LastSeenAt { get; set; } = DateTimeOffset.Now;
    public List<string> RouterGatewayMacs { get; set; } = [];

    public bool BelongsToGateway(string? gatewayMac)
    {
        if (string.IsNullOrWhiteSpace(gatewayMac)) return true;
        var normalized = NetworkFormatting.NormalizeMAC(gatewayMac);
        return RouterGatewayMacs.Any(m => string.Equals(m, normalized, StringComparison.OrdinalIgnoreCase));
    }

    public bool AddGatewayMac(string? gatewayMac)
    {
        if (string.IsNullOrWhiteSpace(gatewayMac)) return false;
        var normalized = NetworkFormatting.NormalizeMAC(gatewayMac);
        if (RouterGatewayMacs.Any(m => string.Equals(m, normalized, StringComparison.OrdinalIgnoreCase)))
        {
            return false;
        }
        RouterGatewayMacs.Add(normalized);
        return true;
    }

    public void RemoveGatewayMac(string? gatewayMac)
    {
        if (string.IsNullOrWhiteSpace(gatewayMac)) return;
        var normalized = NetworkFormatting.NormalizeMAC(gatewayMac);
        RouterGatewayMacs.RemoveAll(m => string.Equals(m, normalized, StringComparison.OrdinalIgnoreCase));
    }

    public string DisplayName
    {
        get
        {
            if (!string.IsNullOrWhiteSpace(CustomName)) return CustomName.Trim();
            if (!string.IsNullOrWhiteSpace(DeviceModel)) return DeviceModel.Trim();
            var host = LastRouterHostname.Trim();
            if (!string.IsNullOrEmpty(host) && !host.Equals("Unknown", StringComparison.OrdinalIgnoreCase))
            {
                return host;
            }
            if (!string.IsNullOrWhiteSpace(VendorName)) return $"{VendorName} Device";
            var suffix = MacAddress.Length >= 5 ? MacAddress[^5..] : MacAddress;
            return $"Device ({suffix})";
        }
    }

    public bool IsRandomizedMAC => NetworkFormatting.IsRandomizedMAC(MacAddress);
}

public sealed record MergedDevice(
    KnownDevice Known,
    LiveDevice? Live)
{
    public string MacAddress => Known.MacAddress;
    public string DisplayName => Known.DisplayName;
    public bool IsOnline => Live is not null && !Live.IsBlocked;
    public bool IsBlocked => Live?.IsBlocked ?? Known.IsBlocked;
    public bool IsThisDevice => Live?.IsThisDevice ?? false;
    public string IpAddress => !string.IsNullOrEmpty(Live?.IpAddress) ? Live!.IpAddress : Known.LastIPAddress;
    public double DownloadSpeedKBps => Live?.DownloadSpeedKBps ?? 0;
    public double UploadSpeedKBps => Live?.UploadSpeedKBps ?? 0;
    public int ActiveDownloadLimitKBps => Live?.DownloadLimitKBps ?? Known.SavedDownloadLimitKBps;
    public int ActiveUploadLimitKBps => Live?.UploadLimitKBps ?? Known.SavedUploadLimitKBps;
}

public sealed record LiveSpeedPoint(
    DateTimeOffset Timestamp,
    double DownloadKBps,
    double UploadKBps);

public sealed record DhcpPoolConfig(
    string LanIP,
    string StartIP,
    string EndIP)
{
    public static readonly DhcpPoolConfig Default = new("192.168.0.1", "192.168.0.100", "192.168.0.200");

    public string Prefix
    {
        get
        {
            var parts = LanIP.Split('.');
            return parts.Length == 4 ? $"{parts[0]}.{parts[1]}.{parts[2]}." : "192.168.0.";
        }
    }

    public int StartHost => ParseLastOctet(StartIP, 100);
    public int EndHost => ParseLastOctet(EndIP, 200);
    public string FullIP(int hostOctet) => $"{Prefix}{hostOctet}";

    private static int ParseLastOctet(string ip, int fallback)
    {
        var parts = ip.Split('.');
        return parts.Length == 4 && int.TryParse(parts[3], out var val) ? val : fallback;
    }
}

public sealed record StaticIPReservation(
    string IpAddress,
    string MacAddress,
    string Remark);

public sealed record PortForwardingRule(
    string InternalIP,
    int InternalPort,
    int ExternalPort,
    string Protocol); // "both" | "tcp" | "udp"

public sealed record WifiSettings(
    bool IsEnabled,
    string Ssid,
    string SecurityMode,
    string Password,
    bool HideSsid,
    string Mode,
    string Channel,
    string CurrentChannel,
    string Bandwidth,
    string CurrentBandwidth,
    string PowerLevel);

public enum InternetConnectionType
{
    Pppoe,
    Pppoe2,
    StaticIP,
    Dhcp,
    Pptp,
    L2tp
}

public static class InternetConnectionTypeExtensions
{
    public static string RawValue(this InternetConnectionType t) => t switch
    {
        InternetConnectionType.Pppoe => "pppoe",
        InternetConnectionType.Pppoe2 => "pppoe2",
        InternetConnectionType.StaticIP => "static",
        InternetConnectionType.Dhcp => "dhcp",
        InternetConnectionType.Pptp => "pptp",
        InternetConnectionType.L2tp => "l2tp",
        _ => "dhcp"
    };

    public static InternetConnectionType FromRaw(string raw) => (raw ?? string.Empty).Trim().ToLowerInvariant() switch
    {
        "pppoe" => InternetConnectionType.Pppoe,
        "pppoe2" => InternetConnectionType.Pppoe2,
        "static" => InternetConnectionType.StaticIP,
        "pptp" => InternetConnectionType.Pptp,
        "l2tp" => InternetConnectionType.L2tp,
        _ => InternetConnectionType.Dhcp
    };

    public static string DisplayName(this InternetConnectionType t) => t switch
    {
        InternetConnectionType.Pppoe => "PPPoE",
        InternetConnectionType.Pppoe2 => "PPPoE Russia",
        InternetConnectionType.StaticIP => "Static IP",
        InternetConnectionType.Dhcp => "Dynamic IP",
        InternetConnectionType.Pptp => "PPTP/PPTP Russia",
        InternetConnectionType.L2tp => "L2TP/L2TP Russia",
        _ => "Dynamic IP"
    };

    public static (int Min, int Max, string DefaultMtu) MtuBounds(this InternetConnectionType t) => t switch
    {
        InternetConnectionType.Pppoe or InternetConnectionType.Pppoe2 => (576, 1492, "1480"),
        InternetConnectionType.Pptp or InternetConnectionType.L2tp => (576, 1452, "1452"),
        _ => (576, 1500, "1500")
    };

    public static bool SupportsAddressType(this InternetConnectionType t) =>
        t is InternetConnectionType.Pppoe2 or InternetConnectionType.Pptp or InternetConnectionType.L2tp;
}

public sealed class InternetProfileConfig
{
    public string ServerAddr { get; set; } = string.Empty;
    public string UserName { get; set; } = string.Empty;
    public string Password { get; set; } = string.Empty;
    public string Mtu { get; set; } = "1500";
    public string ServerName { get; set; } = string.Empty;
    public string ServiceName { get; set; } = string.Empty;
    public string IpType { get; set; } = "auto"; // "auto" | "manual"
    public string IpAddress { get; set; } = string.Empty;
    public string SubnetMask { get; set; } = string.Empty;
    public string DefaultGateway { get; set; } = string.Empty;
    public string PreferredDns { get; set; } = string.Empty;
    public string AlternateDns { get; set; } = string.Empty;

    public InternetProfileConfig Clone() => (InternetProfileConfig)MemberwiseClone();
}

public sealed record InternetSettingsSnapshot(
    InternetConnectionType ActiveWanType,
    Dictionary<InternetConnectionType, InternetProfileConfig> Profiles,
    string LanIP,
    string LanMask,
    string HostMac,
    string WanConnectStatus);

public enum WifiRelayMode
{
    Disabled,
    Wisp,
    UniversalRepeater,
    Ap
}

public static class WifiRelayModeExtensions
{
    public static WifiRelayMode FromRaw(string? raw) => (raw ?? string.Empty).Trim().ToLowerInvariant() switch
    {
        "wisp" => WifiRelayMode.Wisp,
        "client+ap" => WifiRelayMode.UniversalRepeater,
        "ap" => WifiRelayMode.Ap,
        _ => WifiRelayMode.Disabled
    };

    public static string DisplayName(this WifiRelayMode mode) => mode switch
    {
        WifiRelayMode.Wisp => "WISP Mode",
        WifiRelayMode.UniversalRepeater => "Universal Repeater Mode",
        WifiRelayMode.Ap => "AP Mode",
        _ => "Router Mode"
    };

    public static bool LocksWirelessChannel(this WifiRelayMode mode) =>
        mode is WifiRelayMode.Wisp or WifiRelayMode.UniversalRepeater;

    public static bool SupportsPage(this WifiRelayMode mode, Type? pageType)
    {
        if (pageType is null || mode == WifiRelayMode.Disabled) return true;
        var name = pageType.Name;
        return name switch
        {
            "StatusPage" => mode != WifiRelayMode.Ap,
            "DevicesPage" or "SavedDevicesPage" or "StaticIPPage" or "PortForwardingPage" =>
                mode is not (WifiRelayMode.UniversalRepeater or WifiRelayMode.Ap),
            "InternetPage" => mode == WifiRelayMode.Disabled,
            _ => true
        };
    }

    public static string FeatureNameForPage(Type? pageType) => pageType?.Name switch
    {
        "StatusPage" => "Status",
        "DevicesPage" or "SavedDevicesPage" => "Devices",
        "StaticIPPage" => "Static IP",
        "PortForwardingPage" => "Port Forwarding",
        "InternetPage" => "Internet",
        _ => "This feature"
    };

    public static string UnsupportedMessage(this WifiRelayMode mode, string featureName) => mode switch
    {
        WifiRelayMode.Wisp =>
            "This router is connected wirelessly using WISP mode instead of a WAN Ethernet cable, so wired Internet (WAN) settings are not used.",
        WifiRelayMode.UniversalRepeater =>
            $"{featureName} is disabled while this router is in Universal Repeater mode because DHCP, NAT, and QoS are handled by the parent router. Switch the repeater to WISP mode if you want to manage repeater clients independently.",
        WifiRelayMode.Ap =>
            $"{featureName} is disabled while this router is in AP mode because routing, DHCP, and QoS are handled by the parent router. Switch to WISP mode if you want to manage clients independently.",
        _ => string.Empty
    };
}

public sealed record RouterManagementInfo(
    string SoftwareVersion,
    bool AutoMaintenanceEnabled,
    string WifiRelayType);

public sealed class RouterAuthRequiredException : Exception
{
    public RouterAuthRequiredException() : base("Router admin password required.") { }
}
