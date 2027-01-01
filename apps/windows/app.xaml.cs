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

    public App()
    {
        InitializeComponent();
        UnhandledException += (_, e) =>
        {
            try
            {
                File.WriteAllText(@"C:\iNetwork-dev\crash.log", $"{DateTime.Now}: {e.Message}\n{e.Exception}");
            }
            catch { }
        };
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        NotificationService.Register(BringToFrontAndOpenDevices);
        _mainWindow = new MainWindow();
        _mainWindow.Activate();
    }
}
