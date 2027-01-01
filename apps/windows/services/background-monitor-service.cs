using System.Diagnostics;
using System.Security;
using System.Security.Principal;
using System.Text;
using INetwork.Models;

namespace INetwork.Services;

/// <summary>
/// Manages the per-user Windows Task Scheduler task ("iNetwork Background Monitor")
/// that invokes `iNetwork.exe --background-check` every 1 minute invisibly (0 MB RAM between checks).
/// Tied strictly to New Device Alerts, independent of Open at Login.
/// </summary>
public static class BackgroundMonitorService
{
    public const string TaskName = AppConfig.BackgroundTaskName;

    public static void SyncInBackground(bool enabled)
    {
        _ = Task.Run(() => Sync(enabled));
    }

    public static bool Sync(bool enabled)
    {
        return enabled ? RegisterTask() : UnregisterTask();
    }

    private static bool RegisterTask()
    {
        var exePath = Environment.ProcessPath;
        if (string.IsNullOrWhiteSpace(exePath)) return false;

        var workingDir = Path.GetDirectoryName(exePath) ?? string.Empty;
        var xml = BuildTaskXml(exePath, workingDir);
        var tempXmlPath = Path.Combine(Path.GetTempPath(), $"inetwork-bg-task-{Environment.ProcessId}.xml");

        try
        {
            // Task Scheduler expects UTF-16 XML.
            File.WriteAllText(tempXmlPath, xml, Encoding.Unicode);
            return RunSchtasks($"/Create /TN \"{TaskName}\" /XML \"{tempXmlPath}\" /F");
        }
        catch
        {
            return false;
        }
        finally
        {
            try { File.Delete(tempXmlPath); } catch { }
        }
    }

    private static bool UnregisterTask()
    {
        return RunSchtasks($"/Delete /TN \"{TaskName}\" /F");
    }

    private static bool RunSchtasks(string arguments)
    {
        try
        {
            using var proc = new Process
            {
                StartInfo = new ProcessStartInfo
                {
                    FileName = "schtasks.exe",
                    Arguments = arguments,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                }
            };
            proc.Start();
            proc.WaitForExit(5000);
            return proc.ExitCode == 0;
        }
        catch
        {
            return false;
        }
    }

    private static string BuildTaskXml(string exePath, string workingDir)
    {
        var startBoundary = DateTime.Now.AddMinutes(1).ToString("yyyy-MM-dd'T'HH:mm:ss");
        var escapedExe = SecurityElement.Escape(exePath) ?? exePath;
        var escapedDir = SecurityElement.Escape(workingDir) ?? workingDir;
        var userSid = WindowsIdentity.GetCurrent().User?.Value ?? $"{Environment.UserDomainName}\\{Environment.UserName}";
        var escapedUser = SecurityElement.Escape(userSid) ?? userSid;

        return $"""
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Checks for new untrusted Wi-Fi devices in the background for iNetwork.</Description>
  </RegistrationInfo>
  <Triggers>
    <LogonTrigger>
      <Repetition>
        <Interval>PT1M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
      <Enabled>true</Enabled>
      <UserId>{escapedUser}</UserId>
    </LogonTrigger>
    <TimeTrigger>
      <Repetition>
        <Interval>PT1M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
      <StartBoundary>{startBoundary}</StartBoundary>
      <Enabled>true</Enabled>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>{escapedUser}</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>true</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>true</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT1M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>{escapedExe}</Command>
      <Arguments>--background-check</Arguments>
      <WorkingDirectory>{escapedDir}</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
""";
    }
}
