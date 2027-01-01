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

public sealed record RouterOverview(
    int OnlineCount,
    int BlockedCount,
    double TotalDownloadKBps,
    double TotalUploadKBps,
    bool IsConnected,
    bool HasInternet)
{
    public static readonly RouterOverview Empty = new(0, 0, 0, 0, false, false);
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

public sealed record RemoteAccessSettings(
    bool IsEnabled,
    string AccessType, // "any" | "specified"
    string CustomIP,
    int Port,
    string WanIP,
    string LanIP,
    string LanMask);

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

public sealed record RouterManagementInfo(
    string SoftwareVersion,
    bool AutoMaintenanceEnabled,
    string WifiRelayType);

public sealed class RouterAuthRequiredException : Exception
{
    public RouterAuthRequiredException() : base("Router admin password required.") { }
}
