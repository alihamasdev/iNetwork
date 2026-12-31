using INetwork.Models;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.Foundation;
using Windows.UI;

namespace INetwork.Controls;

public sealed partial class SpeedChartControl : UserControl
{
    private IReadOnlyList<LiveSpeedPoint> _points = [];
    private SpeedUnit _speedUnit = SpeedUnit.Mixed;

    private static readonly Color DownloadColor = Color.FromArgb(255, 46, 204, 113);
    private static readonly Color UploadColor = Color.FromArgb(255, 255, 149, 0);

    public SpeedChartControl()
    {
        InitializeComponent();
        ActualThemeChanged += (_, _) => Redraw();
    }

    public void UpdateData(IReadOnlyList<LiveSpeedPoint> points, SpeedUnit speedUnit)
    {
        _points = points;
        _speedUnit = speedUnit;
        Redraw();
    }

    private void PlotArea_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        Redraw();
    }

    private void Redraw()
    {
        if (_points.Count == 0)
        {
            EmptyStatePanel.Visibility = Visibility.Visible;
            ChartCanvas.Visibility = Visibility.Collapsed;
            return;
        }

        EmptyStatePanel.Visibility = Visibility.Collapsed;
        ChartCanvas.Visibility = Visibility.Visible;
        ChartCanvas.Children.Clear();

        var totalWidth = ChartCanvas.ActualWidth;
        var totalHeight = ChartCanvas.ActualHeight;
        if (totalWidth < 80 || totalHeight < 60)
        {
            return;
        }

        const double leftPad = 42;
        const double rightPad = 6;
        const double topPad = 10;
        const double bottomPad = 14;

        var plotWidth = totalWidth - leftPad - rightPad;
        var plotHeight = totalHeight - topPad - bottomPad;
        if (plotWidth <= 0 || plotHeight <= 0)
        {
            return;
        }

        var ticks = ComputeYAxisTicks(_points);
        var upperBound = ticks[^1];
        var isDark = ActualTheme == ElementTheme.Dark;
        var gridBrush = new SolidColorBrush(isDark ? Color.FromArgb(24, 255, 255, 255) : Color.FromArgb(24, 0, 0, 0));
        var labelBrush = new SolidColorBrush(isDark ? Color.FromArgb(160, 255, 255, 255) : Color.FromArgb(160, 0, 0, 0));

        // Draw horizontal grid lines and Y-axis labels
        foreach (var tick in ticks)
        {
            var ratio = upperBound > 0 ? tick / upperBound : 0;
            var y = topPad + plotHeight - (ratio * plotHeight);

            var line = new Line
            {
                X1 = leftPad,
                X2 = leftPad + plotWidth,
                Y1 = y,
                Y2 = y,
                Stroke = gridBrush,
                StrokeThickness = 1
            };
            ChartCanvas.Children.Add(line);

            var label = new TextBlock
            {
                Text = NetworkFormatting.FormatAxisLabel(tick, _speedUnit),
                FontSize = 11,
                Foreground = labelBrush,
                Width = leftPad - 8,
                TextAlignment = TextAlignment.Right
            };
            Canvas.SetLeft(label, 0);
            Canvas.SetTop(label, y - 8);
            ChartCanvas.Children.Add(label);
        }

        var downloadPts = BuildPoints(_points, p => p.DownloadKBps, leftPad, topPad, plotWidth, plotHeight, upperBound);
        var uploadPts = BuildPoints(_points, p => p.UploadKBps, leftPad, topPad, plotWidth, plotHeight, upperBound);
        var baselineY = topPad + plotHeight;

        DrawSeries(downloadPts, baselineY, DownloadColor);
        DrawSeries(uploadPts, baselineY, UploadColor);
    }

    private void DrawSeries(List<Point> pts, double baselineY, Color color)
    {
        if (pts.Count == 0) return;

        if (pts.Count == 1)
        {
            var dot = new Ellipse
            {
                Width = 6,
                Height = 6,
                Fill = new SolidColorBrush(color)
            };
            Canvas.SetLeft(dot, pts[0].X - 3);
            Canvas.SetTop(dot, pts[0].Y - 3);
            ChartCanvas.Children.Add(dot);
            return;
        }

        // Area fill
        var areaFigure = CreateSmoothFigure(pts, closeToBaselineY: baselineY);
        var areaGeo = new PathGeometry();
        areaGeo.Figures.Add(areaFigure);

        var gradient = new LinearGradientBrush
        {
            StartPoint = new Point(0, 0),
            EndPoint = new Point(0, 1)
        };
        gradient.GradientStops.Add(new GradientStop { Color = Color.FromArgb(72, color.R, color.G, color.B), Offset = 0 });
        gradient.GradientStops.Add(new GradientStop { Color = Color.FromArgb(3, color.R, color.G, color.B), Offset = 1 });

        ChartCanvas.Children.Add(new Microsoft.UI.Xaml.Shapes.Path
        {
            Data = areaGeo,
            Fill = gradient
        });

        // Stroke line
        var lineFigure = CreateSmoothFigure(pts, closeToBaselineY: null);
        var lineGeo = new PathGeometry();
        lineGeo.Figures.Add(lineFigure);

        ChartCanvas.Children.Add(new Microsoft.UI.Xaml.Shapes.Path
        {
            Data = lineGeo,
            Stroke = new SolidColorBrush(color),
            StrokeThickness = 2,
            StrokeLineJoin = PenLineJoin.Round,
            StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round
        });
    }

    private static PathFigure CreateSmoothFigure(List<Point> pts, double? closeToBaselineY)
    {
        var figure = new PathFigure
        {
            StartPoint = pts[0],
            IsClosed = closeToBaselineY.HasValue
        };

        var minY = pts.Min(p => p.Y);
        var maxY = closeToBaselineY ?? pts.Max(p => p.Y);

        for (var i = 0; i < pts.Count - 1; i++)
        {
            var p0 = i > 0 ? pts[i - 1] : pts[i];
            var p1 = pts[i];
            var p2 = pts[i + 1];
            var p3 = i + 2 < pts.Count ? pts[i + 2] : p2;

            var cp1 = new Point(
                p1.X + (p2.X - p0.X) / 6.0,
                Math.Clamp(p1.Y + (p2.Y - p0.Y) / 6.0, Math.Min(minY, p1.Y), maxY));
            var cp2 = new Point(
                p2.X - (p3.X - p1.X) / 6.0,
                Math.Clamp(p2.Y - (p3.Y - p1.Y) / 6.0, Math.Min(minY, p2.Y), maxY));

            figure.Segments.Add(new BezierSegment
            {
                Point1 = cp1,
                Point2 = cp2,
                Point3 = p2
            });
        }

        if (closeToBaselineY.HasValue)
        {
            figure.Segments.Add(new LineSegment { Point = new Point(pts[^1].X, closeToBaselineY.Value) });
            figure.Segments.Add(new LineSegment { Point = new Point(pts[0].X, closeToBaselineY.Value) });
        }

        return figure;
    }

    private static List<Point> BuildPoints(
        IReadOnlyList<LiveSpeedPoint> points,
        Func<LiveSpeedPoint, double> selector,
        double leftPad,
        double topPad,
        double plotWidth,
        double plotHeight,
        double upperBound)
    {
        var list = new List<Point>(points.Count);
        var denom = Math.Max(1, points.Count - 1);

        for (var i = 0; i < points.Count; i++)
        {
            var x = points.Count == 1
                ? leftPad + plotWidth
                : leftPad + (i / (double)denom) * plotWidth;
            var val = Math.Max(0, selector(points[i]));
            var ratio = upperBound > 0 ? Math.Min(1.0, val / upperBound) : 0;
            var y = topPad + plotHeight - (ratio * plotHeight);
            list.Add(new Point(x, y));
        }

        return list;
    }

    private static List<double> ComputeYAxisTicks(IReadOnlyList<LiveSpeedPoint> points)
    {
        double peak = 0;
        foreach (var pt in points)
        {
            peak = Math.Max(peak, Math.Max(pt.DownloadKBps, pt.UploadKBps));
        }

        if (peak <= 512) return [0, 128, 256, 384, 512];
        if (peak <= 768) return [0, 128, 256, 384, 512, 640, 768];
        if (peak <= 1024) return [0, 128, 256, 384, 512, 640, 768, 896, 1024];
        if (peak <= 2048) return [0, 512, 1024, 1536, 2048];
        if (peak <= 3072) return [0, 1024, 2048, 3072];

        var peakMB = Math.Ceiling(peak / 1024.0);
        double stepMB = peakMB switch
        {
            <= 5 => 1,
            <= 10 => 2,
            <= 25 => 5,
            <= 50 => 10,
            _ => Math.Ceiling(peakMB / 40.0) * 10
        };

        var topMB = Math.Ceiling(peakMB / stepMB) * stepMB;
        var ticks = new List<double> { 0 };
        for (var current = stepMB; current <= topMB; current += stepMB)
        {
            ticks.Add(current * 1024.0);
        }
        return ticks;
    }
}
