using INetwork.Models;
using INetwork.Services;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using Windows.UI;

namespace INetwork.Views;

public sealed partial class CurrentUsagePage : Page
{
    private enum SortColumn { Name, Share, Download, Upload }

    private static readonly SolidColorBrush DownloadActiveBrush = new(Color.FromArgb(255, 16, 185, 129));
    private static readonly SolidColorBrush UploadActiveBrush = new(Color.FromArgb(255, 245, 158, 11));
    private static readonly SolidColorBrush ShareFillBrush = new(Color.FromArgb(220, 0, 120, 212));
    private static readonly SolidColorBrush ShareTrackBrush = new(Color.FromArgb(22, 128, 128, 128));
    private static readonly SolidColorBrush SystemIconBgBrush = new(Color.FromArgb(18, 128, 128, 128));

    private NetworkStore? _store;
    private SortColumn _sortColumn = SortColumn.Download;
    private bool _sortAscending;
    private string _searchQuery = string.Empty;

    public CurrentUsagePage()
    {
        InitializeComponent();
        BuildHeader();
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        if (e.Parameter is NetworkStore store)
        {
            _store = store;
            _store.UsageMonitor.Updated += UsageMonitor_Updated;
            _store.UsageMonitor.StartIfElevated();
            RefreshUi();
        }
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        if (_store is not null)
        {
            _store.UsageMonitor.Updated -= UsageMonitor_Updated;
            _store.UsageMonitor.Stop();
        }
    }

    private void UsageMonitor_Updated(object? sender, EventArgs e)
    {
        RefreshUi();
    }

    private void StartMonitorButton_Click(object sender, RoutedEventArgs e)
    {
        _store?.UsageMonitor.RequestStart();
    }

    private void SearchBox_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        _searchQuery = sender.Text?.Trim() ?? string.Empty;
        RefreshUi();
    }

    private void Background_PointerPressed(object sender, PointerRoutedEventArgs e)
    {
        if (FocusManager.GetFocusedElement(XamlRoot) is TextBox)
        {
            FocusSink.Focus(FocusState.Programmatic);
        }
    }

    private void BuildHeader()
    {
        HeaderGrid.Children.Clear();
        AddHeaderButton("Application", SortColumn.Name, 0, HorizontalAlignment.Left);
        AddHeaderButton("Share", SortColumn.Share, 1, HorizontalAlignment.Left);
        AddHeaderButton("Download", SortColumn.Download, 2, HorizontalAlignment.Center);
        AddHeaderButton("Upload", SortColumn.Upload, 3, HorizontalAlignment.Center);
    }

    private void AddHeaderButton(string title, SortColumn column, int gridColumn, HorizontalAlignment alignment)
    {
        var isActive = _sortColumn == column;
        var panel = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 4,
            HorizontalAlignment = alignment
        };

        panel.Children.Add(new TextBlock
        {
            Text = title,
            FontSize = 12,
            FontWeight = isActive ? FontWeights.SemiBold : FontWeights.Normal,
            Foreground = (Brush)Application.Current.Resources[isActive ? "TextFillColorPrimaryBrush" : "TextFillColorSecondaryBrush"]
        });

        if (isActive)
        {
            panel.Children.Add(new FontIcon
            {
                Glyph = _sortAscending ? "\uE70E" : "\uE70D",
                FontSize = 9,
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
            });
        }

        var btn = new Button
        {
            Content = panel,
            Background = new SolidColorBrush(Colors.Transparent),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(4, 2, 4, 2),
            HorizontalAlignment = alignment
        };
        btn.Click += (_, _) =>
        {
            if (_sortColumn == column)
            {
                _sortAscending = !_sortAscending;
            }
            else
            {
                _sortColumn = column;
                _sortAscending = column == SortColumn.Name;
            }
            BuildHeader();
            RefreshUi();
        };

        Grid.SetColumn(btn, gridColumn);
        HeaderGrid.Children.Add(btn);
    }

    private void RefreshUi()
    {
        if (_store is null) return;
        var monitor = _store.UsageMonitor;

        if (!string.IsNullOrEmpty(monitor.ErrorMessage))
        {
            ErrorInfoBar.Message = monitor.ErrorMessage;
            ErrorInfoBar.IsOpen = true;
        }
        else
        {
            ErrorInfoBar.IsOpen = false;
        }

        if (monitor.NeedsElevationPrompt)
        {
            ElevationPromptPanel.Visibility = Visibility.Visible;
            WarmingPanel.Visibility = Visibility.Collapsed;
            EmptyPanel.Visibility = Visibility.Collapsed;
            TablePanel.Visibility = Visibility.Collapsed;
            return;
        }

        ElevationPromptPanel.Visibility = Visibility.Collapsed;

        var filtered = FilterAndSort(monitor.Entries);
        if (monitor.IsWarmingUp && filtered.Count == 0)
        {
            WarmingPanel.Visibility = Visibility.Visible;
            EmptyPanel.Visibility = Visibility.Collapsed;
            TablePanel.Visibility = Visibility.Collapsed;
            return;
        }

        WarmingPanel.Visibility = Visibility.Collapsed;

        if (filtered.Count == 0)
        {
            EmptyText.Text = string.IsNullOrEmpty(_searchQuery)
                ? "Waiting for network activity"
                : $"No apps match “{_searchQuery}”";
            EmptyPanel.Visibility = Visibility.Visible;
            TablePanel.Visibility = Visibility.Collapsed;
            return;
        }

        EmptyPanel.Visibility = Visibility.Collapsed;
        TablePanel.Visibility = Visibility.Visible;

        var totalSpeed = monitor.TotalDownloadKBps + monitor.TotalUploadKBps;
        var unit = _store.SpeedUnit;

        RowsPanel.Children.Clear();
        for (var i = 0; i < filtered.Count; i++)
        {
            if (i > 0)
            {
                RowsPanel.Children.Add(new Border
                {
                    Height = 1,
                    Background = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"]
                });
            }

            var entry = filtered[i];
            var ratio = (totalSpeed >= 0.05 && entry.TotalSpeedKBps >= 0.01)
                ? Math.Clamp(entry.TotalSpeedKBps / totalSpeed, 0.0, 1.0)
                : 0.0;

            RowsPanel.Children.Add(BuildRow(entry, ratio, unit));
        }
    }

    private List<DeviceUsageEntry> FilterAndSort(IReadOnlyList<DeviceUsageEntry> source)
    {
        IEnumerable<DeviceUsageEntry> query = source;
        if (!string.IsNullOrEmpty(_searchQuery))
        {
            query = query.Where(e =>
                e.Name.Contains(_searchQuery, StringComparison.OrdinalIgnoreCase) ||
                e.SearchableAliases.Any(a => a.Contains(_searchQuery, StringComparison.OrdinalIgnoreCase)));
        }

        var list = query.ToList();
        list.Sort((a, b) =>
        {
            int cmp = _sortColumn switch
            {
                SortColumn.Name => string.Compare(a.Name, b.Name, StringComparison.OrdinalIgnoreCase),
                SortColumn.Share => CompareSpeed(a.TotalSpeedKBps, b.TotalSpeedKBps),
                SortColumn.Download => CompareSpeed(a.DownloadKBps, b.DownloadKBps),
                SortColumn.Upload => CompareSpeed(a.UploadKBps, b.UploadKBps),
                _ => 0
            };

            if (cmp != 0) return _sortAscending ? cmp : -cmp;

            var timeCmp = b.LastActiveAt.CompareTo(a.LastActiveAt);
            if (timeCmp != 0) return timeCmp;

            return string.Compare(a.Name, b.Name, StringComparison.OrdinalIgnoreCase);
        });
        return list;
    }

    private static int CompareSpeed(double a, double b)
    {
        if (Math.Abs(a - b) < 0.001) return 0;
        return a < b ? -1 : 1;
    }

    private static Grid BuildRow(DeviceUsageEntry entry, double shareRatio, SpeedUnit unit)
    {
        var row = new Grid
        {
            Padding = new Thickness(16, 10, 16, 10),
            ColumnSpacing = 10
        };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 180 });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(136) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(96) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(96) });

        // Column 1: Icon + Name (+ process count)
        var appCell = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 10,
            VerticalAlignment = VerticalAlignment.Center
        };

        var iconBmp = entry.Kind == DeviceUsageKind.Application ? AppIconCache.GetIcon(entry.ExePath) : null;
        if (iconBmp is not null)
        {
            appCell.Children.Add(new Image
            {
                Source = iconBmp,
                Width = 28,
                Height = 28,
                VerticalAlignment = VerticalAlignment.Center
            });
        }
        else
        {
            appCell.Children.Add(new Border
            {
                Width = 28,
                Height = 28,
                CornerRadius = new CornerRadius(6),
                Background = SystemIconBgBrush,
                Child = new FontIcon
                {
                    Glyph = entry.Kind == DeviceUsageKind.Application ? "\uE74C" : "\uE756",
                    FontSize = 13,
                    Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            });
        }

        var nameStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 1 };
        nameStack.Children.Add(new TextBlock
        {
            Text = entry.Name,
            FontSize = 13,
            FontWeight = FontWeights.Medium,
            TextTrimming = TextTrimming.CharacterEllipsis,
            MaxLines = 1,
            Foreground = (Brush)Application.Current.Resources["TextFillColorPrimaryBrush"]
        });

        if (entry.ProcessCount > 1)
        {
            nameStack.Children.Add(new TextBlock
            {
                Text = $"{entry.ProcessCount} processes",
                FontSize = 11,
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
            });
        }

        appCell.Children.Add(nameStack);
        Grid.SetColumn(appCell, 0);
        row.Children.Add(appCell);

        // Column 2: Share Bar + %
        var shareCell = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 8,
            VerticalAlignment = VerticalAlignment.Center
        };

        var track = new Grid
        {
            Width = 78,
            Height = 5,
            CornerRadius = new CornerRadius(3),
            Background = ShareTrackBrush,
            VerticalAlignment = VerticalAlignment.Center
        };
        if (shareRatio > 0)
        {
            track.Children.Add(new Border
            {
                Width = Math.Max(3, 78 * shareRatio),
                Height = 5,
                CornerRadius = new CornerRadius(3),
                Background = ShareFillBrush,
                HorizontalAlignment = HorizontalAlignment.Left
            });
        }

        string pctLabel;
        if (shareRatio <= 0)
        {
            pctLabel = "—";
        }
        else
        {
            var pct = shareRatio * 100.0;
            pctLabel = pct < 1.0 ? "<1%" : $"{(int)Math.Round(pct)}%";
        }

        shareCell.Children.Add(track);
        shareCell.Children.Add(new TextBlock
        {
            Text = pctLabel,
            FontSize = 11.5,
            Width = 38,
            TextAlignment = TextAlignment.Right,
            VerticalAlignment = VerticalAlignment.Center,
            Foreground = (Brush)Application.Current.Resources[shareRatio > 0 ? "TextFillColorPrimaryBrush" : "TextFillColorTertiaryBrush"]
        });
        Grid.SetColumn(shareCell, 1);
        row.Children.Add(shareCell);

        // Column 3: Download Speed
        var downText = new TextBlock
        {
            Text = NetworkFormatting.FormatSpeed(entry.DownloadKBps, unit),
            FontSize = 12,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            Foreground = entry.DownloadKBps >= 0.05
                ? DownloadActiveBrush
                : (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
        };
        Grid.SetColumn(downText, 2);
        row.Children.Add(downText);

        // Column 4: Upload Speed
        var upText = new TextBlock
        {
            Text = NetworkFormatting.FormatSpeed(entry.UploadKBps, unit),
            FontSize = 12,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            Foreground = entry.UploadKBps >= 0.05
                ? UploadActiveBrush
                : (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
        };
        Grid.SetColumn(upText, 3);
        row.Children.Add(upText);

        return row;
    }
}
