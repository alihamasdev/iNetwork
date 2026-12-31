namespace INetwork.Models;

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

public sealed record LiveSpeedPoint(
    DateTimeOffset Timestamp,
    double DownloadKBps,
    double UploadKBps);

public sealed class RouterAuthRequiredException : Exception
{
    public RouterAuthRequiredException() : base("Router admin password required.") { }
}
