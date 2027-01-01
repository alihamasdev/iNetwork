using INetwork.Services;
using Microsoft.UI.Xaml;

namespace INetwork;

public partial class App : Application
{
    private static MainWindow? _mainWindow;

    public static void BringToFront()
    {
        _mainWindow?.BringToFront();
    }

    public static void BringToFrontAndOpenDevices()
    {
        _mainWindow?.BringToFrontAndOpenDevices();
    }

    public static string CrashLogPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "iNetwork",
        "crash.log");

    public static void WriteCrashLog(string message)
    {
        try
        {
            var dir = Path.GetDirectoryName(CrashLogPath);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }
            File.AppendAllText(CrashLogPath, $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {message}\n\n");
        }
        catch { }
    }

    public App()
    {
        InitializeComponent();
        UnhandledException += (_, e) =>
        {
            WriteCrashLog($"{e.Message}\n{e.Exception}");
        };
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        NotificationService.Register(BringToFrontAndOpenDevices);
        _mainWindow = new MainWindow();
        _mainWindow.Activate();
    }
}
