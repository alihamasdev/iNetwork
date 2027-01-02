using INetwork.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using Windows.Storage.Pickers;
using WinRT.Interop;

namespace INetwork.Views;

public sealed partial class AdministrationPage : Page
{
    private NetworkStore? _store;
    private bool _isLoading;

    public AdministrationPage()
    {
        InitializeComponent();
    }

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            await LoadAsync();
        }
    }

    private async Task LoadAsync()
    {
        if (_store is null) return;
        _isLoading = true;
        try
        {
            var info = await _store.LocalDeviceAdapter.FetchManagementInfoAsync();
            FirmwareVersionText.Text = info.SoftwareVersion;
            AutoMaintToggle.IsOn = info.AutoMaintenanceEnabled;
        }
        catch (Exception ex)
        {
            ShowBanner(InfoBarSeverity.Error, ex.Message);
        }
        finally
        {
            _isLoading = false;
        }
    }

    private async void AutoMaintToggle_Toggled(object sender, RoutedEventArgs e)
    {
        if (_isLoading || _store is null) return;
        try
        {
            StatusBanner.IsOpen = false;
            await _store.LocalDeviceAdapter.SetAutoMaintenanceAsync(AutoMaintToggle.IsOn);
        }
        catch (Exception ex)
        {
            ShowBanner(InfoBarSeverity.Error, ex.Message);
        }
    }

    private async void Backup_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        try
        {
            var picker = new FileSavePicker { SuggestedFileName = "RouterCfm" };
            picker.FileTypeChoices.Add("Router Config", [".cfg"]);
            InitializeWithWindow.Initialize(picker, MainWindow.WindowHandle);
            var file = await picker.PickSaveFileAsync();
            if (file is null) return;

            var bytes = await _store.LocalDeviceAdapter.DownloadBackupConfigAsync();
            await File.WriteAllBytesAsync(file.Path, bytes);
        }
        catch (Exception ex) { ShowBanner(InfoBarSeverity.Error, ex.Message); }
    }

    private async void Restore_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        try
        {
            var picker = new FileOpenPicker();
            picker.FileTypeFilter.Add(".cfg");
            InitializeWithWindow.Initialize(picker, MainWindow.WindowHandle);
            var file = await picker.PickSingleFileAsync();
            if (file is null) return;

            var bytes = await File.ReadAllBytesAsync(file.Path);
            await _store.LocalDeviceAdapter.UploadFileAsync("/cgi-bin/UploadCfg", "inportFile", file.Name, bytes);
        }
        catch (Exception ex) { ShowBanner(InfoBarSeverity.Error, ex.Message); }
    }

    private async void ExportLog_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        try
        {
            var picker = new FileSavePicker { SuggestedFileName = "RouterSystem" };
            picker.FileTypeChoices.Add("Log File", [".log"]);
            InitializeWithWindow.Initialize(picker, MainWindow.WindowHandle);
            var file = await picker.PickSaveFileAsync();
            if (file is null) return;

            var bytes = await _store.LocalDeviceAdapter.DownloadSystemLogAsync();
            await File.WriteAllBytesAsync(file.Path, bytes);
        }
        catch (Exception ex) { ShowBanner(InfoBarSeverity.Error, ex.Message); }
    }

    private async void UpgradeFirmware_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        try
        {
            var picker = new FileOpenPicker();
            picker.FileTypeFilter.Add(".bin");
            InitializeWithWindow.Initialize(picker, MainWindow.WindowHandle);
            var file = await picker.PickSingleFileAsync();
            if (file is null) return;

            var confirm = new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = "Upgrade Firmware?",
                Content = $"Upload \"{file.Name}\" to your Tenda router? Do not power off the router while upgrading.",
                PrimaryButtonText = "Upgrade",
                CloseButtonText = "Cancel",
                DefaultButton = ContentDialogButton.Primary
            };
            if (await confirm.ShowAsync() != ContentDialogResult.Primary) return;

            var bytes = await File.ReadAllBytesAsync(file.Path);
            await _store.LocalDeviceAdapter.UploadFileAsync("/cgi-bin/upgrade", "upgradeFile", file.Name, bytes);
        }
        catch (Exception ex) { ShowBanner(InfoBarSeverity.Error, ex.Message); }
    }

    private async void Reboot_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        var dlg = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Reboot Router?",
            Content = $"Restart your Tenda router at {_store.RouterHost}? Internet access will pause for about 30 seconds.",
            PrimaryButtonText = "Reboot",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };
        if (await dlg.ShowAsync() == ContentDialogResult.Primary)
        {
            try
            {
                StatusBanner.IsOpen = false;
                await _store.LocalDeviceAdapter.RebootRouterAsync();
            }
            catch (Exception ex) { ShowBanner(InfoBarSeverity.Error, ex.Message); }
        }
    }

    private async void FactoryReset_Click(object sender, RoutedEventArgs e)
    {
        if (_store is null) return;
        var dlg = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Factory Reset Router?",
            Content = "This permanently erases your Wi-Fi name, password, static IPs, and port forwarding rules on the router.",
            PrimaryButtonText = "Factory Reset",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };
        if (await dlg.ShowAsync() == ContentDialogResult.Primary)
        {
            try
            {
                StatusBanner.IsOpen = false;
                await _store.LocalDeviceAdapter.FactoryResetRouterAsync();
            }
            catch (Exception ex) { ShowBanner(InfoBarSeverity.Error, ex.Message); }
        }
    }

    private void ShowBanner(InfoBarSeverity severity, string message)
    {
        StatusBanner.Severity = severity;
        StatusBanner.Message = message;
        StatusBanner.IsOpen = true;
    }
}
