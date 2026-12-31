using System.Globalization;

namespace INetwork.Models;

public enum SpeedUnit
{
    Mixed,
    KBps,
    Mbps
}

public static class AppConfig
{
    public const string DefaultRouterHost = "192.168.0.1";
    public const int TendaUnlimitedKBps = 38_528;
    public const double DefaultPollingIntervalSeconds = 2.0;
    public const int MaxLiveChartPoints = 60;
}

public static class NetworkFormatting
{
    public static string FormatSpeed(double kbps, SpeedUnit unit = SpeedUnit.Mixed)
    {
        var clamped = Math.Max(0, kbps);
        return unit switch
        {
            SpeedUnit.Mixed => clamped switch
            {
                >= 1_048_576 => $"{(clamped / 1_048_576.0).ToString("F2", CultureInfo.InvariantCulture)} GB/s",
                >= 1024 => $"{(clamped / 1024.0).ToString("F2", CultureInfo.InvariantCulture)} MB/s",
                >= 128 => $"{(clamped / 128.0).ToString("F1", CultureInfo.InvariantCulture)} Mb/s",
                >= 100 => $"{Math.Round(clamped).ToString("F0", CultureInfo.InvariantCulture)} KB/s",
                _ => $"{clamped.ToString("F1", CultureInfo.InvariantCulture)} KB/s"
            },
            SpeedUnit.KBps => clamped switch
            {
                >= 1_048_576 => $"{(clamped / 1_048_576.0).ToString("F2", CultureInfo.InvariantCulture)} GB/s",
                >= 1024 => $"{(clamped / 1024.0).ToString("F2", CultureInfo.InvariantCulture)} MB/s",
                >= 100 => $"{Math.Round(clamped).ToString("F0", CultureInfo.InvariantCulture)} KB/s",
                _ => $"{clamped.ToString("F1", CultureInfo.InvariantCulture)} KB/s"
            },
            SpeedUnit.Mbps => FormatMbps(clamped / 128.0),
            _ => $"{clamped.ToString("F1", CultureInfo.InvariantCulture)} KB/s"
        };
    }

    public static string FormatAxisLabel(double kbps, SpeedUnit unit)
    {
        return unit switch
        {
            SpeedUnit.Mixed => kbps switch
            {
                <= 0 => "0 KB",
                >= 1_048_576 => FormatAxisUnit(kbps / 1_048_576.0, "GB"),
                >= 1024 => FormatAxisUnit(kbps / 1024.0, "MB"),
                >= 128 => FormatAxisUnit(kbps / 128.0, "Mb"),
                _ => $"{Math.Round(kbps).ToString("F0", CultureInfo.InvariantCulture)} KB"
            },
            SpeedUnit.KBps => kbps switch
            {
                <= 0 => "0 KB",
                >= 1_048_576 => FormatAxisUnit(kbps / 1_048_576.0, "GB"),
                >= 1024 => FormatAxisUnit(kbps / 1024.0, "MB"),
                _ => $"{Math.Round(kbps).ToString("F0", CultureInfo.InvariantCulture)} KB"
            },
            SpeedUnit.Mbps => kbps <= 0 ? "0 Mb" : FormatAxisUnit(kbps / 128.0, "Mb"),
            _ => $"{Math.Round(kbps).ToString("F0", CultureInfo.InvariantCulture)} KB"
        };
    }

    private static string FormatMbps(double mbps)
    {
        return mbps >= 100
            ? $"{Math.Round(mbps).ToString("F0", CultureInfo.InvariantCulture)} Mb/s"
            : $"{mbps.ToString("F1", CultureInfo.InvariantCulture)} Mb/s";
    }

    private static string FormatAxisUnit(double value, string suffix)
    {
        if (Math.Abs(value - Math.Round(value)) < 0.001)
        {
            return $"{((int)Math.Round(value)).ToString(CultureInfo.InvariantCulture)} {suffix}";
        }
        return $"{value.ToString("F1", CultureInfo.InvariantCulture)} {suffix}";
    }
}
