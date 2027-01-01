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
#if DEBUG
    public const string AppDisplayName = "iNetwork Dev";
    public const string IconFileName = "dev-icon.ico";
    public const string GuiInstanceMutexName = @"Local\iNetworkDev.GuiInstance";
    public const string ActivateEventName = @"Local\iNetworkDev.ActivateEvent";
    public const string StartupValueName = "iNetwork Dev";
    public const string BackgroundTaskName = "iNetwork Dev Background Monitor";
#else
    public const string AppDisplayName = "iNetwork";
    public const string IconFileName = "app-icon.ico";
    public const string GuiInstanceMutexName = @"Local\iNetwork.GuiInstance";
    public const string ActivateEventName = @"Local\iNetwork.ActivateEvent";
    public const string StartupValueName = "iNetwork";
    public const string BackgroundTaskName = "iNetwork Background Monitor";
#endif
    public const string DefaultRouterHost = "192.168.0.1";
    public const int TendaUnlimitedKBps = 38_528;
    public static readonly int[] SpeedLimitPresetsKBps = [64, 128, 256, 512, 1024];
    public const double DefaultPollingIntervalSeconds = 2.0;
    public const int MaxLiveChartPoints = 60;
}

public static class NetworkFormatting
{
    public static string NormalizeMAC(string raw)
    {
        return (raw ?? string.Empty).Trim().ToUpperInvariant().Replace('-', ':');
    }

    public static bool IsRandomizedMAC(string mac)
    {
        var normalized = NormalizeMAC(mac);
        var parts = normalized.Split(':');
        if (parts.Length == 0 || !byte.TryParse(parts[0], NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var firstByte))
        {
            return false;
        }
        return (firstByte & 0x02) != 0 && (firstByte & 0x01) == 0;
    }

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

    public static string FormatLimit(int kbps, SpeedUnit unit = SpeedUnit.Mixed)
    {
        if (kbps <= 0 || kbps >= AppConfig.TendaUnlimitedKBps)
        {
            return "Unlimited";
        }

        return unit switch
        {
            SpeedUnit.Mixed => kbps switch
            {
                >= 1024 => $"{FormatTrimmedDecimal(kbps / 1024.0)} MB/s",
                >= 128 => $"{FormatTrimmedDecimal(kbps / 128.0)} Mb/s",
                _ => $"{kbps} KB/s"
            },
            SpeedUnit.KBps => kbps >= 1024
                ? $"{FormatTrimmedDecimal(kbps / 1024.0)} MB/s"
                : $"{kbps} KB/s",
            SpeedUnit.Mbps => $"{FormatTrimmedDecimal(kbps / 128.0)} Mb/s",
            _ => $"{kbps} KB/s"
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

    public static int CompareIPStrings(string a, string b)
    {
        var pa = ParseIPv4Key(a);
        var pb = ParseIPv4Key(b);
        return pa.CompareTo(pb);
    }

    private static ulong ParseIPv4Key(string ip)
    {
        if (string.IsNullOrWhiteSpace(ip)) return ulong.MaxValue;
        var parts = ip.Split('.');
        if (parts.Length != 4) return ulong.MaxValue - 1;
        ulong key = 0;
        foreach (var part in parts)
        {
            if (!byte.TryParse(part, out var b)) return ulong.MaxValue - 1;
            key = (key << 8) | b;
        }
        return key;
    }

    private static string FormatTrimmedDecimal(double value)
    {
        var rounded = Math.Round(value, 2);
        if (Math.Abs(rounded - Math.Round(rounded)) < 0.001)
        {
            return ((int)Math.Round(rounded)).ToString(CultureInfo.InvariantCulture);
        }
        if (Math.Abs(rounded * 10 - Math.Round(rounded * 10)) < 0.001)
        {
            return rounded.ToString("F1", CultureInfo.InvariantCulture);
        }
        return rounded.ToString("F2", CultureInfo.InvariantCulture);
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
