using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using Microsoft.Diagnostics.Tracing.Parsers;
using Microsoft.Diagnostics.Tracing.Session;

namespace INetwork.Services;

/// <summary>
/// Minimal native Windows Service (`iNetworkUsageHelper`, Start=Manual) hosted inside `iNetwork.exe --usage-service`.
/// Installed once during setup so standard users get instant, UAC-free live per-app bandwidth on the Current Usage page.
/// Starts on-demand, streams 1-second ETW ticks over a local named pipe, and exits immediately when the client disconnects
/// (0 MB RAM / 0% CPU when not viewing Current Usage).
/// </summary>
public static class UsageServiceHost
{
    public const string ServiceName = "iNetworkUsageHelper";
    public const string ServicePipeName = "iNetwork.UsageService";

    private static IntPtr _statusHandle;
    private static CancellationTokenSource? _serviceCts;
    private static ServiceMainDelegate? _serviceMainDelegate;
    private static ServiceCtrlHandlerDelegate? _ctrlHandlerDelegate;

    public static void RunAsWindowsService()
    {
        _serviceMainDelegate = ServiceMain;
        var table = new SERVICE_TABLE_ENTRY[]
        {
            new() { lpServiceName = ServiceName, lpServiceProc = _serviceMainDelegate },
            new() { lpServiceName = null, lpServiceProc = null }
        };
        StartServiceCtrlDispatcherW(table);
    }

    public static bool IsInstalled()
    {
        var scm = OpenSCManagerW(null, null, SC_MANAGER_CONNECT);
        if (scm == IntPtr.Zero) return false;
        try
        {
            var svc = OpenServiceW(scm, ServiceName, SERVICE_QUERY_STATUS);
            if (svc == IntPtr.Zero) return false;
            CloseServiceHandle(svc);
            return true;
        }
        finally
        {
            CloseServiceHandle(scm);
        }
    }

    public static bool TryStartService()
    {
        var scm = OpenSCManagerW(null, null, SC_MANAGER_CONNECT);
        if (scm == IntPtr.Zero) return false;
        try
        {
            var svc = OpenServiceW(scm, ServiceName, SERVICE_START | SERVICE_QUERY_STATUS);
            if (svc == IntPtr.Zero) return false;
            try
            {
                if (StartServiceW(svc, 0, IntPtr.Zero))
                {
                    return true;
                }
                var err = Marshal.GetLastWin32Error();
                return err == ERROR_SERVICE_ALREADY_RUNNING;
            }
            finally
            {
                CloseServiceHandle(svc);
            }
        }
        finally
        {
            CloseServiceHandle(scm);
        }
    }

    private static void ServiceMain(uint argc, IntPtr argv)
    {
        _ctrlHandlerDelegate = ControlHandler;
        _statusHandle = RegisterServiceCtrlHandlerW(ServiceName, _ctrlHandlerDelegate);
        if (_statusHandle == IntPtr.Zero) return;

        ReportStatus(SERVICE_START_PENDING, 0, 3000);
        _serviceCts = new CancellationTokenSource();
        ReportStatus(SERVICE_RUNNING, SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_SHUTDOWN, 0);

        try
        {
            RunSingleClientSessionAsync(_serviceCts.Token).GetAwaiter().GetResult();
        }
        catch { }
        finally
        {
            _serviceCts.Dispose();
            _serviceCts = null;
            ReportStatus(SERVICE_STOPPED, 0, 0);
        }
    }

    private static void ControlHandler(uint control)
    {
        if (control is SERVICE_CONTROL_STOP or SERVICE_CONTROL_SHUTDOWN)
        {
            ReportStatus(SERVICE_STOP_PENDING, 0, 3000);
            try { _serviceCts?.Cancel(); } catch { }
        }
    }

    private static async Task RunSingleClientSessionAsync(CancellationToken ct)
    {
        var pipeSecurity = new PipeSecurity();
        pipeSecurity.AddAccessRule(new PipeAccessRule(
            new SecurityIdentifier(WellKnownSidType.AuthenticatedUserSid, null),
            PipeAccessRights.ReadWrite,
            AccessControlType.Allow));
        pipeSecurity.AddAccessRule(new PipeAccessRule(
            new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null),
            PipeAccessRights.FullControl,
            AccessControlType.Allow));

        using var server = NamedPipeServerStreamAcl.Create(
            ServicePipeName,
            PipeDirection.Out,
            1,
            PipeTransmissionMode.Byte,
            PipeOptions.Asynchronous,
            0,
            0,
            pipeSecurity);

        // Wait up to 15 seconds for the GUI to connect; otherwise exit cleanly so we never linger.
        using (var waitCts = CancellationTokenSource.CreateLinkedTokenSource(ct))
        {
            waitCts.CancelAfter(TimeSpan.FromSeconds(15));
            try
            {
                await server.WaitForConnectionAsync(waitCts.Token);
            }
            catch
            {
                return;
            }
        }

        using var writer = new StreamWriter(server, new UTF8Encoding(false), leaveOpen: true) { AutoFlush = true };
        using var sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        using var session = new TraceEventSession($"iNetwork-UsageSvc-{Environment.ProcessId}");
        session.StopOnDispose = true;

        var inByPid = new ConcurrentDictionary<int, long>();
        var outByPid = new ConcurrentDictionary<int, long>();

        try
        {
            session.EnableKernelProvider(KernelTraceEventParser.Keywords.NetworkTCPIP);
        }
        catch
        {
            return;
        }

        var kernel = session.Source.Kernel;
        kernel.TcpIpRecv += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
        kernel.TcpIpRecvIPV6 += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
        kernel.UdpIpRecv += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
        kernel.UdpIpRecvIPV6 += d => UsageEtwHelper.AddBytes(inByPid, d.ProcessID, d.size);
        kernel.TcpIpSend += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);
        kernel.TcpIpSendIPV6 += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);
        kernel.UdpIpSend += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);
        kernel.UdpIpSendIPV6 += d => UsageEtwHelper.AddBytes(outByPid, d.ProcessID, d.size);

        using var reg = sessionCts.Token.Register(() =>
        {
            try { session.Stop(); } catch { }
        });

        var senderTask = Task.Run(async () =>
        {
            var sw = Stopwatch.StartNew();
            while (!sessionCts.IsCancellationRequested)
            {
                try { await Task.Delay(1000, sessionCts.Token); }
                catch (OperationCanceledException) { break; }

                var elapsed = Math.Max(0.25, sw.Elapsed.TotalSeconds);
                sw.Restart();

                var samples = UsageEtwHelper.DrainSamples(inByPid, outByPid);
                var json = JsonSerializer.Serialize(new UsageTickPayload(elapsed, samples));
                try
                {
                    await writer.WriteLineAsync(json);
                }
                catch
                {
                    // Client disconnected -> stop ETW and exit service cleanly.
                    sessionCts.Cancel();
                    try { session.Stop(); } catch { }
                    break;
                }
            }
        });

        try
        {
            session.Source.Process();
        }
        catch { }
        finally
        {
            sessionCts.Cancel();
            try { await senderTask.WaitAsync(TimeSpan.FromSeconds(2)); } catch { }
        }
    }

    private static void ReportStatus(uint currentState, uint controlsAccepted, uint waitHint)
    {
        if (_statusHandle == IntPtr.Zero) return;
        var status = new SERVICE_STATUS
        {
            dwServiceType = SERVICE_WIN32_OWN_PROCESS,
            dwCurrentState = currentState,
            dwControlsAccepted = controlsAccepted,
            dwWin32ExitCode = 0,
            dwServiceSpecificExitCode = 0,
            dwCheckPoint = 0,
            dwWaitHint = waitHint
        };
        SetServiceStatus(_statusHandle, ref status);
    }

    private const uint SC_MANAGER_CONNECT = 0x0001;
    private const uint SERVICE_QUERY_STATUS = 0x0004;
    private const uint SERVICE_START = 0x0010;
    private const int ERROR_SERVICE_ALREADY_RUNNING = 1056;

    private const uint SERVICE_WIN32_OWN_PROCESS = 0x00000010;
    private const uint SERVICE_STOPPED = 0x00000001;
    private const uint SERVICE_START_PENDING = 0x00000002;
    private const uint SERVICE_STOP_PENDING = 0x00000003;
    private const uint SERVICE_RUNNING = 0x00000004;
    private const uint SERVICE_ACCEPT_STOP = 0x00000001;
    private const uint SERVICE_ACCEPT_SHUTDOWN = 0x00000004;
    private const uint SERVICE_CONTROL_STOP = 0x00000001;
    private const uint SERVICE_CONTROL_SHUTDOWN = 0x00000005;

    private delegate void ServiceMainDelegate(uint dwArgc, IntPtr lpszArgv);
    private delegate void ServiceCtrlHandlerDelegate(uint dwControl);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct SERVICE_TABLE_ENTRY
    {
        public string? lpServiceName;
        public ServiceMainDelegate? lpServiceProc;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SERVICE_STATUS
    {
        public uint dwServiceType;
        public uint dwCurrentState;
        public uint dwControlsAccepted;
        public uint dwWin32ExitCode;
        public uint dwServiceSpecificExitCode;
        public uint dwCheckPoint;
        public uint dwWaitHint;
    }

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool StartServiceCtrlDispatcherW([In] SERVICE_TABLE_ENTRY[] lpServiceTable);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr RegisterServiceCtrlHandlerW(string lpServiceName, ServiceCtrlHandlerDelegate lpHandlerProc);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool SetServiceStatus(IntPtr hServiceStatus, ref SERVICE_STATUS lpServiceStatus);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr OpenSCManagerW(string? lpMachineName, string? lpDatabaseName, uint dwDesiredAccess);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr OpenServiceW(IntPtr hSCManager, string lpServiceName, uint dwDesiredAccess);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool StartServiceW(IntPtr hService, int dwNumServiceArgs, IntPtr lpServiceArgVectors);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool CloseServiceHandle(IntPtr hSCObject);
}
