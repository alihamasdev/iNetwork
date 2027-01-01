using INetwork.Models;
using Microsoft.Win32;

namespace INetwork.Services;

/// <summary>
/// Manages Windows 11 "Open at Login" via HKCU\...\Run and stays two-way synced
/// with Windows Settings -> Apps -> Startup (Explorer\StartupApproved\Run).
/// Independent of background New Device Alerts, matching macOS SMAppService.mainApp.
/// </summary>
public static class LaunchAtLoginService
{
    private const string RunKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string StartupApprovedKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
    private const string ValueName = AppConfig.StartupValueName;

    // Standard 12-byte StartupApproved payload Windows uses for an enabled startup item (0x02 + 11 zero bytes).
    private static readonly byte[] EnabledApprovedBytes = [0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00];

    public static bool IsEnabled
    {
        get
        {
            try
            {
                using var runKey = Registry.CurrentUser.OpenSubKey(RunKeyPath, writable: false);
                var runValue = runKey?.GetValue(ValueName) as string;
                if (string.IsNullOrWhiteSpace(runValue))
                {
                    return false;
                }

                // Check if the user disabled iNetwork in Windows Settings -> Apps -> Startup
                // or Task Manager -> Startup apps. Windows writes a 12-byte binary blob where
                // an odd first byte (e.g. 0x03) means disabled and an even first byte (0x02) means enabled.
                using var approvedKey = Registry.CurrentUser.OpenSubKey(StartupApprovedKeyPath, writable: false);
                if (approvedKey?.GetValue(ValueName) is byte[] approvedBytes && approvedBytes.Length >= 1)
                {
                    var isDisabledInWindowsSettings = (approvedBytes[0] & 1) == 1;
                    if (isDisabledInWindowsSettings)
                    {
                        return false;
                    }
                }

                return true;
            }
            catch
            {
                return false;
            }
        }
    }

    /// <summary>
    /// Registers Open at Login by default on first launch, without overriding the user's choice later.
    /// </summary>
    public static void RegisterDefaultOnFirstLaunchIfNeeded(AppSettingsData settings)
    {
        if (settings.HasInitializedLaunchAtLogin) return;
        settings.HasInitializedLaunchAtLogin = true;
        SettingsStore.Save(settings);

        if (!IsEnabled)
        {
            TrySetEnabled(true);
        }
    }

    public static bool TrySetEnabled(bool enabled)
    {
        try
        {
            if (enabled)
            {
                var exePath = Environment.ProcessPath;
                if (string.IsNullOrWhiteSpace(exePath)) return false;

                using var runKey = Registry.CurrentUser.CreateSubKey(RunKeyPath, writable: true);
                runKey.SetValue(ValueName, $"\"{exePath}\"", RegistryValueKind.String);

                // If Windows previously marked this item disabled in StartupApproved\Run,
                // flip it back to enabled so Windows Settings -> Startup Apps stays in sync.
                using var approvedKey = Registry.CurrentUser.OpenSubKey(StartupApprovedKeyPath, writable: true);
                if (approvedKey?.GetValue(ValueName) is byte[] existing && existing.Length >= 1 && (existing[0] & 1) == 1)
                {
                    approvedKey.SetValue(ValueName, EnabledApprovedBytes, RegistryValueKind.Binary);
                }
            }
            else
            {
                using var runKey = Registry.CurrentUser.OpenSubKey(RunKeyPath, writable: true);
                if (runKey?.GetValue(ValueName) is not null)
                {
                    runKey.DeleteValue(ValueName, throwOnMissingValue: false);
                }

                using var approvedKey = Registry.CurrentUser.OpenSubKey(StartupApprovedKeyPath, writable: true);
                if (approvedKey?.GetValue(ValueName) is not null)
                {
                    approvedKey.DeleteValue(ValueName, throwOnMissingValue: false);
                }
            }

            return true;
        }
        catch
        {
            return false;
        }
    }
}
