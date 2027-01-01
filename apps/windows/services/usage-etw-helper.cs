using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using Microsoft.Diagnostics.Tracing.Parsers;
using Microsoft.Diagnostics.Tracing.Session;

namespace INetwork.Services;

public sealed record UsageTickPayload(double ElapsedSec, List<UsagePidDelta> Samples);
public sealed record UsagePidDelta(int Pid, long InBytes, long OutBytes);

/// <summary>
/// Headless elevated ETW worker invoked as `iNetwork.exe --usage-helper <pipeName> <parentPid>`.
/// Captures exact TCP/UDP per-process download & upload bytes from the Windows kernel and
/// streams 1-second JSON ticks over a local named pipe back to the standard-user GUI app.
/// Automatically exits the moment the pipe disconnects or the parent process exits.
/// </summary>
public static class UsageEtwHelper
{
    public static void Run(string pipeName, int parentPid)
    {
        using var cts = new CancellationTokenSource();
        var sessionName = $"iNetwork-Usage-{Environment.ProcessId}";
        var inByPid = new ConcurrentDictionary<int, long>();
        var outByPid = new ConcurrentDictionary<int, long>();

        using var pipe = new NamedPipeClientStream(".", pipeName, PipeDirection.Out, PipeOptions.Asynchronous);
        try
        {
            pipe.Connect(5000);
        }
        catch
        {
            return;
        }

        using var writer = new StreamWriter(pipe, new UTF8Encoding(false), leaveOpen: true) { AutoFlush = true };

        using var session = new TraceEventSession(sessionName);
        session.StopOnDispose = true;

        // Watch parent process so this helper can never linger if the GUI exits unexpectedly.
        _ = Task.Run(async () =>
        {
            try
            {
                using var parent = Process.GetProcessById(parentPid);
                await parent.WaitForExitAsync(cts.Token);
            }
            catch { }
            finally
            {
                cts.Cancel();
                try { session.Stop(); } catch { }
            }
        });

        try
        {
            session.EnableKernelProvider(KernelTraceEventParser.Keywords.NetworkTCPIP);
        }
        catch
        {
            return;
        }

        var kernel = session.Source.Kernel;
        kernel.TcpIpRecv += data => AddBytes(inByPid, data.ProcessID, data.size);
        kernel.TcpIpRecvIPV6 += data => AddBytes(inByPid, data.ProcessID, data.size);
        kernel.UdpIpRecv += data => AddBytes(inByPid, data.ProcessID, data.size);
        kernel.UdpIpRecvIPV6 += data => AddBytes(inByPid, data.ProcessID, data.size);

        kernel.TcpIpSend += data => AddBytes(outByPid, data.ProcessID, data.size);
        kernel.TcpIpSendIPV6 += data => AddBytes(outByPid, data.ProcessID, data.size);
        kernel.UdpIpSend += data => AddBytes(outByPid, data.ProcessID, data.size);
        kernel.UdpIpSendIPV6 += data => AddBytes(outByPid, data.ProcessID, data.size);

        // Stream 1-second deltas over the named pipe on a background loop.
        var senderTask = Task.Run(async () =>
        {
            var sw = Stopwatch.StartNew();
            while (!cts.IsCancellationRequested)
            {
                try
                {
                    await Task.Delay(1000, cts.Token);
                }
                catch (OperationCanceledException)
                {
                    break;
                }

                var elapsed = Math.Max(0.25, sw.Elapsed.TotalSeconds);
                sw.Restart();

                var samples = DrainSamples(inByPid, outByPid);
                var payload = new UsageTickPayload(elapsed, samples);
                var json = JsonSerializer.Serialize(payload);

                try
                {
                    await writer.WriteLineAsync(json);
                }
                catch
                {
                    // Pipe closed by parent GUI -> shut down ETW cleanly.
                    cts.Cancel();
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
            cts.Cancel();
            try { senderTask.Wait(1500); } catch { }
        }
    }

    internal static void AddBytes(ConcurrentDictionary<int, long> map, int pid, int size)
    {
        if (pid < 0 || size <= 0) return;
        map.AddOrUpdate(pid, size, (_, prev) => prev + size);
    }

    internal static List<UsagePidDelta> DrainSamples(
        ConcurrentDictionary<int, long> inByPid,
        ConcurrentDictionary<int, long> outByPid)
    {
        var pids = new HashSet<int>();
        foreach (var k in inByPid.Keys) pids.Add(k);
        foreach (var k in outByPid.Keys) pids.Add(k);

        var list = new List<UsagePidDelta>(pids.Count);
        foreach (var pid in pids)
        {
            inByPid.TryRemove(pid, out var inB);
            outByPid.TryRemove(pid, out var outB);
            if (inB > 0 || outB > 0)
            {
                list.Add(new UsagePidDelta(pid, inB, outB));
            }
        }
        return list;
    }
}
