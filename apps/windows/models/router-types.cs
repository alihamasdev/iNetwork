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

public sealed class RouterAuthRequiredException : Exception
{
    public RouterAuthRequiredException() : base("Router admin password required.") { }
}
