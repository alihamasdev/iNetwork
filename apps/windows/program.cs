using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.Windows.AppLifecycle;

namespace INetwork;

public static class Program
{
    public const string GuiInstanceMutexName = @"Local\iNetwork.GuiInstance";
    private const string SingleInstanceKey = "iNetwork.Main";

    public static bool IsGuiRunning()
    {
        if (Mutex.TryOpenExisting(GuiInstanceMutexName, out var existing))
        {
            existing.Dispose();
            return true;
        }
        return false;
    }

    [STAThread]
    private static int Main(string[] args)
    {
        WinRT.ComWrappersSupport.InitializeComWrappers();

        var mainInstance = AppInstance.FindOrRegisterForKey(SingleInstanceKey);
        if (!mainInstance.IsCurrent)
        {
            var activatedArgs = AppInstance.GetCurrent().GetActivatedEventArgs();
            mainInstance.RedirectActivationToAsync(activatedArgs).AsTask().GetAwaiter().GetResult();
            return 0;
        }

        mainInstance.Activated += (_, _) => App.BringToFront();

        using var guiMutex = new Mutex(initiallyOwned: true, name: GuiInstanceMutexName, out _);

        Application.Start(p =>
        {
            var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
            SynchronizationContext.SetSynchronizationContext(context);
            _ = new App();
        });

        return 0;
    }
}
