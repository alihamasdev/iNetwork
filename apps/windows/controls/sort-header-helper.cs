using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace INetwork.Controls;

public static class SortHeaderHelper
{
    public static Button Create(
        string title,
        bool isActive,
        bool sortAscending,
        HorizontalAlignment alignment,
        Action onClick)
    {
        var content = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 4,
            HorizontalAlignment = alignment
        };

        content.Children.Add(new TextBlock
        {
            Text = title,
            FontSize = 12,
            FontWeight = FontWeights.SemiBold,
            Foreground = (Brush)Application.Current.Resources[isActive ? "TextFillColorPrimaryBrush" : "TextFillColorSecondaryBrush"]
        });

        // Only add the chevron when active so inactive hover pills stay tight and centered.
        // For centered columns, shift the active button right by half the chevron+gap width (7px)
        // so the label stays locked at the exact column center with zero layout shift.
        if (isActive)
        {
            content.Children.Add(new FontIcon
            {
                Glyph = sortAscending ? "\uE70E" : "\uE70D",
                FontSize = 9,
                Width = 10,
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"]
            });
        }

        var transparent = new SolidColorBrush(Colors.Transparent);
        var btn = new Button
        {
            Content = content,
            Background = transparent,
            BorderBrush = transparent,
            BorderThickness = new Thickness(0),
            CornerRadius = new CornerRadius(5),
            Padding = new Thickness(6, 3, 6, 3),
            MinWidth = 0,
            MinHeight = 0,
            HorizontalAlignment = alignment,
            RenderTransform = isActive && alignment == HorizontalAlignment.Center
                ? new TranslateTransform { X = 7 }
                : null
        };

        btn.Resources["ButtonBackground"] = transparent;
        btn.Resources["ButtonBackgroundPointerOver"] = Application.Current.Resources["SubtleFillColorSecondaryBrush"];
        btn.Resources["ButtonBackgroundPressed"] = Application.Current.Resources["SubtleFillColorTertiaryBrush"];
        btn.Resources["ButtonBorderBrush"] = transparent;
        btn.Resources["ButtonBorderBrushPointerOver"] = transparent;
        btn.Resources["ButtonBorderBrushPressed"] = transparent;

        ToolTipService.SetToolTip(btn, isActive ? "Click to reverse sort order" : $"Click to sort by {title}");
        btn.Click += (_, _) => onClick();
        return btn;
    }
}
