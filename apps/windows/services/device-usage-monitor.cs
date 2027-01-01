using System.Collections.Concurrent;
using System.ComponentModel;
using System.Diagnostics;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using Microsoft.Diagnostics.Tracing.Parsers;
using Microsoft.Diagnostics.Tracing.Session;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml.Media.Imaging;

namespace INetwork.Services;

public enum DeviceUsageKind
{
    Application,
    SystemProcess
}

public sealed record DeviceUsageEntry(
    string Id,
    string Name,
    DeviceUsageKind Kind,
    string? ExePath,
    int ProcessCount,
    double DownloadKBps,
    double UploadKBps,
    DateTimeOffset LastActiveAt,
    IReadOnlyList<string> SearchableAliases)
{
    public double TotalSpeedKBps => DownloadKBps + UploadKBps;
}

/// <summary>
/// Extracts and caches real 32x32 Win32 .exe icons as WinUI WriteableBitmaps
/// without requiring System.Drawing.
/// </summary>
public static class AppIconCache
{
    private static readonly Dictionary<string, WriteableBitmap?> Cache = new(StringComparer.OrdinalIgnoreCase);

    public static WriteableBitmap? GetIcon(string? exePath)
    {
        if (string.IsNullOrWhiteSpace(exePath)) return null;
        if (Cache.TryGetValue(exePath, out var cached)) return cached;

        var bmp = ExtractBitmap(exePath);
        Cache[exePath] = bmp;
        return bmp;
    }

    private static WriteableBitmap? ExtractBitmap(string exePath)
    {
        var shfi = new SHFILEINFO();
        var flags = SHGFI_ICON | SHGFI_LARGEICON;
        if (SHGetFileInfoW(exePath, 0, ref shfi, (uint)Marshal.SizeOf<SHFILEINFO>(), flags) == IntPtr.Zero ||
            shfi.hIcon == IntPtr.Zero)
        {
            return null;
        }

        try
        {
            if (!GetIconInfo(shfi.hIcon, out var iconInfo)) return null;
            try
            {
                const int size = 32;
                var bmi = new BITMAPINFO
                {
                    bmiHeader = new BITMAPINFOHEADER
                    {
                        biSize = (uint)Marshal.SizeOf<BITMAPINFOHEADER>(),
                        biWidth = size,
                        biHeight = -size, // top-down BGRA
                        biPlanes = 1,
                        biBitCount = 32,
                        biCompression = 0 // BI_RGB
                    }
                };

                var pixels = new byte[size * size * 4];
                var hdc = GetDC(IntPtr.Zero);
                try
                {
                    var hMemDc = CreateCompatibleDC(hdc);
                    try
                    {
                        var hBitmap = CreateDIBSection(hMemDc, ref bmi, 0, out var bitsPtr, IntPtr.Zero, 0);
                        if (hBitmap == IntPtr.Zero || bitsPtr == IntPtr.Zero) return null;
                        try
                        {
                            var old = SelectObject(hMemDc, hBitmap);
                            try
                            {
                                DrawIconEx(hMemDc, 0, 0, shfi.hIcon, size, size, 0, IntPtr.Zero, DI_NORMAL);
                                Marshal.Copy(bitsPtr, pixels, 0, pixels.Length);
                            }
                            finally
                            {
                                SelectObject(hMemDc, old);
                            }
                        }
                        finally
                        {
                            DeleteObject(hBitmap);
                        }
                    }
                    finally
                    {
                        DeleteDC(hMemDc);
                    }
                }
                finally
                {
                    ReleaseDC(IntPtr.Zero, hdc);
                }

                // Premultiply alpha for WinUI WriteableBitmap (BGRA8 premultiplied).
                for (var i = 0; i < pixels.Length; i += 4)
                {
                    var a = pixels[i + 3];
                    if (a == 0)
                    {
                        pixels[i] = 0;
                        pixels[i + 1] = 0;
                        pixels[i + 2] = 0;
                    }
                    else if (a < 255)
                    {
                        pixels[i] = (byte)((pixels[i] * a) / 255);
                        pixels[i + 1] = (byte)((pixels[i + 1] * a) / 255);
                        pixels[i + 2] = (byte)((pixels[i + 2] * a) / 255);
                    }
                }

                var wb = new WriteableBitmap(size, size);
                using var stream = wb.PixelBuffer.AsStream();
                stream.Write(pixels, 0, pixels.Length);
                wb.Invalidate();
                return wb;
            }
            finally
            {
                if (iconInfo.hbmColor != IntPtr.Zero) DeleteObject(iconInfo.hbmColor);
                if (iconInfo.hbmMask != IntPtr.Zero) DeleteObject(iconInfo.hbmMask);
            }
        }
        catch
        {
            return null;
        }
        finally
        {
            DestroyIcon(shfi.hIcon);
        }
    }

    private const uint SHGFI_ICON = 0x000000100;
    private const uint SHGFI_LARGEICON = 0x000000000;
    private const uint DI_NORMAL = 0x0003;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct SHFILEINFO
    {
        public IntPtr hIcon;
        public int iIcon;
        public uint dwAttributes;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
        public string szDisplayName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 80)]
        public string szTypeName;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ICONINFO
    {
        public bool fIcon;
        public int xHotspot;
        public int yHotspot;
        public IntPtr hbmMask;
        public IntPtr hbmColor;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BITMAPINFOHEADER
    {
        public uint biSize;
        public int biWidth;
        public int biHeight;
        public ushort biPlanes;
        public ushort biBitCount;
        public uint biCompression;
        public uint biSizeImage;
        public int biXPelsPerMeter;
        public int biYPelsPerMeter;
        public uint biClrUsed;
        public uint biClrImportant;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BITMAPINFO
    {
        public BITMAPINFOHEADER bmiHeader;
        public uint bmiColors;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr SHGetFileInfoW(string pszPath, uint dwFileAttributes, ref SHFILEINFO psfi, uint cbFileInfo, uint uFlags);

    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr hIcon);

    [DllImport("user32.dll")]
    private static extern bool GetIconInfo(IntPtr hIcon, out ICONINFO piconinfo);

    [DllImport("user32.dll")]
    private static extern bool DrawIconEx(IntPtr hdc, int xLeft, int yTop, IntPtr hIcon, int cxWidth, int cyHeight, uint istepIfAniCur, IntPtr hbrFlickerFreeDraw, uint diFlags);

    [DllImport("user32.dll")]
    private static extern IntPtr GetDC(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

    [DllImport("gdi32.dll")]
    private static extern IntPtr CreateCompatibleDC(IntPtr hdc);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteDC(IntPtr hdc);

    [DllImport("gdi32.dll")]
    private static extern IntPtr CreateDIBSection(IntPtr hdc, ref BITMAPINFO pbmi, uint usage, out IntPtr ppvBits, IntPtr hSection, uint offset);

    [DllImport("gdi32.dll")]
    private static extern IntPtr SelectObject(IntPtr hdc, IntPtr hgdiobj);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(IntPtr ho);
}

/// <summary>
/// Monitors live per-app network bandwidth on this Windows PC.
/// Runs directly in-process if elevated, or via an on-demand elevated `iNetwork.exe --usage-helper`
/// pipe worker when launched as a standard user. Stops automatically when leaving Current Usage.
/// </summary>
public sealed class DeviceUsageMonitor : IDisposable
{
    private readonly DispatcherQueue _dispatcher;
    private readonly Dictionary<int, ResolvedProcess> _pidCache = [];
    private readonly Dictionary<string, string> _friendlyNameCache = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, DeviceUsageEntry> _retainedEntries = new(StringComparer.OrdinalIgnoreCase);

    private CancellationTokenSource? _runCts;
    private NamedPipeServerStream? _pipeServer;
    private NamedPipeClientStream? _servicePipeClient;
    private TraceEventSession? _inProcessSession;
    private Process? _helperProcess;

    private static readonly TimeSpan RecentEntryTtl = TimeSpan.FromSeconds(12);
    private static readonly string WindowsDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows);

    public event EventHandler? Updated;

    public IReadOnlyList<DeviceUsageEntry> Entries { get; private set; } = [];
    public double TotalDownloadKBps { get; private set; }
    public double TotalUploadKBps { get; private set; }
    public bool IsRunning { get; private set; }
    public bool IsWarmingUp { get; private set; }
    public bool NeedsElevationPrompt => !IsRunning && !IsCurrentProcessElevated && !UsageServiceHost.IsInstalled();
    public string? ErrorMessage { get; private set; }

    public static bool IsCurrentProcessElevated
    {
        get
        {
            try
            {
                using var identity = WindowsIdentity.GetCurrent();
                var principal = new WindowsPrincipal(identity);
                return principal.IsInRole(WindowsBuiltInRole.Administrator);
            }
            catch
            {
                return false;
            }
        }
    }

    public DeviceUsageMonitor(DispatcherQueue dispatcher)
    {
        _dispatcher = dispatcher;
    }

    /// <summary>
    /// Auto-starts immediately if elevated OR if the installed UAC-free Windows helper service is present;
    /// otherwise waits for the user to click "Start Monitor" (portable/dev fallback).
    /// </summary>
    public void StartIfElevated()
    {
        if (IsRunning) return;
        if (IsCurrentProcessElevated)
        {
            StartInProcessEtw();
        }
        else if (UsageServiceHost.IsInstalled())
        {
            StartViaInstalledService();
        }
    }

    /// <summary>
    /// Starts live monitoring — in-process if elevated, via installed UAC-free service if present,
    /// or via a UAC-elevated hidden helper in dev/portable builds.
    /// </summary>
    public void RequestStart()
    {
        if (IsRunning) return;
        ErrorMessage = null;

        if (IsCurrentProcessElevated)
        {
            StartInProcessEtw();
        }
        else if (UsageServiceHost.IsInstalled())
        {
            StartViaInstalledService();
        }
        else
        {
            StartElevatedHelper();
        }
    }

    public void Stop()
    {
        _runCts?.Cancel();
        _runCts?.Dispose();
        _runCts = null;

        try { _inProcessSession?.Stop(); } catch { }
        try { _inProcessSession?.Dispose(); } catch { }
        _inProcessSession = null;

        try { _pipeServer?.Dispose(); } catch { }
        _pipeServer = null;

        try { _servicePipeClient?.Dispose(); } catch { }
        _servicePipeClient = null;

        try
        {
            if (_helperProcess is { HasExited: false })
            {
                _helperProcess.Kill(entireProcessTree: true);
            }
        }
        catch { }
        _helperProcess?.Dispose();
        _helperProcess = null;

        IsRunning = false;
        IsWarmingUp = false;
        NotifyUpdated();
    }

    private void StartViaInstalledService()
    {
        Stop();
        var cts = new CancellationTokenSource();
        _runCts = cts;
        IsRunning = true;
        IsWarmingUp = true;
        ErrorMessage = null;
        NotifyUpdated();

        _ = Task.Run(async () =>
        {
            NamedPipeClientStream? client = null;
            try
            {
                if (!UsageServiceHost.TryStartService())
                {
                    // Fallback gracefully to UAC prompt if service cannot be started.
                    _dispatcher.TryEnqueue(() =>
                    {
                        IsRunning = false;
                        IsWarmingUp = false;
                        ErrorMessage = "Could not start the iNetwork bandwidth helper service.";
                        Updated?.Invoke(this, EventArgs.Empty);
                    });
                    return;
                }

                client = new NamedPipeClientStream(".", UsageServiceHost.ServicePipeName, PipeDirection.In, PipeOptions.Asynchronous);
                _servicePipeClient = client;

                using var connectCts = CancellationTokenSource.CreateLinkedTokenSource(cts.Token);
                connectCts.CancelAfter(TimeSpan.FromSeconds(8));
                await client.ConnectAsync(connectCts.Token);

                using var reader = new StreamReader(client, Encoding.UTF8, leaveOpen: true);
                while (!cts.IsCancellationRequested)
                {
                    var line = await reader.ReadLineAsync(cts.Token);
                    if (line is null) break;

                    var payload = JsonSerializer.Deserialize<UsageTickPayload>(line);
                    if (payload is not null)
                    {
                        ProcessTick(payload.ElapsedSec, payload.Samples);
                    }
                }
            }
            catch (OperationCanceledException)
            {
                // Normal stop.
            }
            catch
            {
                // Pipe closed or service stopped.
            }
            finally
            {
                try { client?.Dispose(); } catch { }
                if (!cts.IsCancellationRequested)
                {
                    _dispatcher.TryEnqueue(() =>
                    {
                        IsRunning = false;
                        IsWarmingUp = false;
                        Updated?.Invoke(this, EventArgs.Empty);
                    });
                }
            }
        });
    }

    private void StartInProcessEtw()
    {
        Stop();
        var cts = new CancellationTokenSource();
        _runCts = cts;
        IsRunning = true;
        IsWarmingUp = true;
        ErrorMessage = null;
        NotifyUpdated();

        var inByPid = new ConcurrentDictionary<int, long>();
        var outByPid = new ConcurrentDictionary<int, long>();

        _ = Task.Run(() =>
        {
            try
            {
                var session = new TraceEventSession($"iNetwork-Usage-{Environment.ProcessId}");
                session.StopOnDispose = true;
                _inProcessSession = session;
                session.EnableKernelProvider(KernelTraceEventParser.Keywords.NetworkTCPIP);

                var kernel = session.Source.Kernel;
                kernel.TcpIpRecv += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
                kernel.TcpIpRecvIPV6 += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
                kernel.UdpIpRecv += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
                kernel.UdpIpRecvIPV6 += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
                kernel.TcpIpSend += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);
                kernel.TcpIpSendIPV6 += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);
                kernel.UdpIpSend += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);
                kernel.UdpIpSendIPV6 += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);

                _ = Task.Run(async () =>
                {
                    var sw = Stopwatch.StartNew();
                    while (!cts.IsCancellationRequested)
                    {
                        try { await Task.Delay(1000, cts.Token); }
                        catch (OperationCanceledException) { break; }

                        var elapsed = Math.Max(0.25, sw.Elapsed.TotalSeconds);
                        sw.Restart();
                        var samples = UsageEtwHelper.DrainSamples(inByPid, outByPid);
                        ProcessTick(elapsed, samples);
                    }
                });

                session.Source.Process();
            }
            catch (Exception ex)
            {
                if (!cts.IsCancellationRequested)
                {
                    _dispatcher.TryEnqueue(() =>
                    {
                        ErrorMessage = $"Unable to start live bandwidth monitor: {ex.Message}";
                        IsRunning = false;
                        IsWarmingUp = false;
                        Updated?.Invoke(this, EventArgs.Empty);
                    });
                }
            }
        });
    }

    private void StartElevatedHelper()
    {
        Stop();
        var exePath = Environment.ProcessPath;
        if (string.IsNullOrWhiteSpace(exePath))
        {
            ErrorMessage = "Could not locate iNetwork executable.";
            NotifyUpdated();
            return;
        }

        var pipeName = $"iNetwork.Usage.{Environment.ProcessId}.{Guid.NewGuid():N}";
        var pipeSecurity = new PipeSecurity();
        pipeSecurity.AddAccessRule(new PipeAccessRule(
            new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null),
            PipeAccessRights.ReadWrite,
            AccessControlType.Allow));
        pipeSecurity.AddAccessRule(new PipeAccessRule(
            WindowsIdentity.GetCurrent().User!,
            PipeAccessRights.FullControl,
            AccessControlType.Allow));

        var server = NamedPipeServerStreamAcl.Create(
            pipeName,
            PipeDirection.In,
            1,
            PipeTransmissionMode.Byte,
            PipeOptions.Asynchronous,
            0,
            0,
            pipeSecurity);

        Process helper;
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = exePath,
                Arguments = $"--usage-helper {pipeName} {Environment.ProcessId}",
                WorkingDirectory = Path.GetDirectoryName(exePath) ?? string.Empty,
                UseShellExecute = true,
                Verb = "runas",
                WindowStyle = ProcessWindowStyle.Hidden
            };
            helper = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start helper process.");
        }
        catch (Win32Exception ex) when (ex.NativeErrorCode == 1223)
        {
            // User clicked Cancel on UAC prompt — stay cleanly on the prompt card without showing an error.
            server.Dispose();
            IsRunning = false;
            IsWarmingUp = false;
            ErrorMessage = null;
            NotifyUpdated();
            return;
        }
        catch (Exception ex)
        {
            server.Dispose();
            IsRunning = false;
            IsWarmingUp = false;
            ErrorMessage = $"Could not start bandwidth monitor: {ex.Message}";
            NotifyUpdated();
            return;
        }

        var cts = new CancellationTokenSource();
        _runCts = cts;
        _pipeServer = server;
        _helperProcess = helper;
        IsRunning = true;
        IsWarmingUp = true;
        ErrorMessage = null;
        NotifyUpdated();

        _ = Task.Run(async () =>
        {
            try
            {
                using var connectCts = CancellationTokenSource.CreateLinkedTokenSource(cts.Token);
                connectCts.CancelAfter(TimeSpan.FromSeconds(10));
                await server.WaitForConnectionAsync(connectCts.Token);

                using var reader = new StreamReader(server, Encoding.UTF8, leaveOpen: true);
                while (!cts.IsCancellationRequested)
                {
                    var line = await reader.ReadLineAsync(cts.Token);
                    if (line is null) break;

                    var payload = JsonSerializer.Deserialize<UsageTickPayload>(line);
                    if (payload is not null)
                    {
                        ProcessTick(payload.ElapsedSec, payload.Samples);
                    }
                }
            }
            catch (OperationCanceledException)
            {
                // Normal stop.
            }
            catch
            {
                // Pipe closed or helper exited.
            }
            finally
            {
                if (!cts.IsCancellationRequested)
                {
                    _dispatcher.TryEnqueue(() =>
                    {
                        IsRunning = false;
                        IsWarmingUp = false;
                        Updated?.Invoke(this, EventArgs.Empty);
                    });
                }
            }
        });
    }

    private void ProcessTick(double elapsedSec, List<UsagePidDelta> samples)
    {
        var now = DateTimeOffset.UtcNow;
        var grouped = new Dictionary<string, (ResolvedProcess Group, HashSet<int> Pids, long InBytes, long OutBytes)>(StringComparer.OrdinalIgnoreCase);

        foreach (var s in samples)
        {
            var resolved = ResolveProcess(s.Pid);
            if (!grouped.TryGetValue(resolved.Id, out var acc))
            {
                acc = (resolved, new HashSet<int>(), 0, 0);
            }
            acc.Pids.Add(s.Pid);
            acc.InBytes += s.InBytes;
            acc.OutBytes += s.OutBytes;
            grouped[resolved.Id] = acc;
        }

        // Prune pid cache if it grows large
        if (_pidCache.Count > 400)
        {
            var activePids = new HashSet<int>(samples.Select(s => s.Pid));
            var stale = _pidCache.Keys.Where(k => !activePids.Contains(k)).ToList();
            foreach (var k in stale) _pidCache.Remove(k);
        }

        // Zero out retained entries from previous ticks
        foreach (var key in _retainedEntries.Keys.ToList())
        {
            var prev = _retainedEntries[key];
            if (now - prev.LastActiveAt > RecentEntryTtl)
            {
                _retainedEntries.Remove(key);
            }
            else
            {
                _retainedEntries[key] = prev with { DownloadKBps = 0, UploadKBps = 0 };
            }
        }

        double totalDown = 0;
        double totalUp = 0;

        foreach (var (id, acc) in grouped)
        {
            var downKBps = (acc.InBytes / 1024.0) / elapsedSec;
            var upKBps = (acc.OutBytes / 1024.0) / elapsedSec;
            totalDown += downKBps;
            totalUp += upKBps;

            var entry = new DeviceUsageEntry(
                Id: id,
                Name: acc.Group.Name,
                Kind: acc.Group.Kind,
                ExePath: acc.Group.ExePath,
                ProcessCount: acc.Pids.Count,
                DownloadKBps: downKBps,
                UploadKBps: upKBps,
                LastActiveAt: now,
                SearchableAliases: acc.Group.Aliases);

            _retainedEntries[id] = entry;
        }

        var snapshot = _retainedEntries.Values.ToList();

        _dispatcher.TryEnqueue(() =>
        {
            IsWarmingUp = false;
            TotalDownloadKBps = totalDown;
            TotalUploadKBps = totalUp;
            Entries = snapshot;
            Updated?.Invoke(this, EventArgs.Empty);
        });
    }

    private sealed record ResolvedProcess(string Id, string Name, DeviceUsageKind Kind, string? ExePath, IReadOnlyList<string> Aliases);

    private ResolvedProcess ResolveProcess(int pid)
    {
        if (_pidCache.TryGetValue(pid, out var cached)) return cached;

        ResolvedProcess resolved;
        if (pid is 0 or 4)
        {
            resolved = new ResolvedProcess("sys:System", "Windows System", DeviceUsageKind.SystemProcess, null, ["System", "ntoskrnl"]);
        }
        else
        {
            var exePath = TryGetProcessImagePath(pid);
            if (!string.IsNullOrEmpty(exePath))
            {
                var fileName = Path.GetFileName(exePath);
                var baseName = Path.GetFileNameWithoutExtension(exePath);
                var isSystem = IsSystemExecutable(exePath, baseName);
                var friendly = GetFriendlyName(exePath, baseName);
                var aliases = new List<string> { baseName, fileName };

                resolved = new ResolvedProcess(
                    Id: isSystem ? $"sys:{exePath}" : $"app:{exePath}",
                    Name: friendly,
                    Kind: isSystem ? DeviceUsageKind.SystemProcess : DeviceUsageKind.Application,
                    ExePath: exePath,
                    Aliases: aliases);
            }
            else
            {
                var fallback = TryGetProcessName(pid) ?? $"Process {pid}";
                resolved = new ResolvedProcess(
                    Id: $"sys:{fallback}",
                    Name: fallback,
                    Kind: DeviceUsageKind.SystemProcess,
                    ExePath: null,
                    Aliases: [fallback]);
            }
        }

        _pidCache[pid] = resolved;
        return resolved;
    }

    private string GetFriendlyName(string exePath, string fallbackBaseName)
    {
        if (_friendlyNameCache.TryGetValue(exePath, out var cached)) return cached;

        var name = fallbackBaseName;
        try
        {
            var info = FileVersionInfo.GetVersionInfo(exePath);
            var desc = info.FileDescription?.Trim();
            var prod = info.ProductName?.Trim();

            if (!string.IsNullOrEmpty(desc) && !desc.Equals("Microsoft® Windows® Operating System", StringComparison.OrdinalIgnoreCase))
            {
                name = desc;
            }
            else if (!string.IsNullOrEmpty(prod) && !prod.Equals("Microsoft® Windows® Operating System", StringComparison.OrdinalIgnoreCase))
            {
                name = prod;
            }
        }
        catch { }

        _friendlyNameCache[exePath] = name;
        return name;
    }

    private static bool IsSystemExecutable(string exePath, string baseName)
    {
        if (baseName.Equals("svchost", StringComparison.OrdinalIgnoreCase) ||
            baseName.Equals("System", StringComparison.OrdinalIgnoreCase) ||
            baseName.Equals("lsass", StringComparison.OrdinalIgnoreCase) ||
            baseName.Equals("services", StringComparison.OrdinalIgnoreCase))
        {
            return true;
        }

        var system32 = Path.Combine(WindowsDir, "System32");
        return exePath.StartsWith(system32, StringComparison.OrdinalIgnoreCase);
    }

    private static string? TryGetProcessImagePath(int pid)
    {
        var handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid);
        if (handle == IntPtr.Zero) return null;
        try
        {
            var sb = new StringBuilder(1024);
            var size = (uint)sb.Capacity;
            return QueryFullProcessImageNameW(handle, 0, sb, ref size) ? sb.ToString() : null;
        }
        finally
        {
            CloseHandle(handle);
        }
    }

    private static string? TryGetProcessName(int pid)
    {
        try
        {
            using var p = Process.GetProcessById(pid);
            return p.ProcessName;
        }
        catch
        {
            return null;
        }
    }

    private void NotifyUpdated()
    {
        if (_dispatcher.HasThreadAccess)
        {
            Updated?.Invoke(this, EventArgs.Empty);
        }
        else
        {
            _dispatcher.TryEnqueue(() => Updated?.Invoke(this, EventArgs.Empty));
        }
    }

    public void Dispose()
    {
        Stop();
    }

    private const uint PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool QueryFullProcessImageNameW(IntPtr hProcess, uint dwFlags, StringBuilder lpExeName, ref uint lpdwSize);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);
}
