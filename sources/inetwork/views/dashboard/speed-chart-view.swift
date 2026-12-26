import Charts
import SwiftUI

struct SpeedChartView: View {
    let points: [LiveSpeedPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Real-Time Throughput")
                    .font(.headline)
                Spacer()
                HStack(spacing: 14) {
                    Label("Download", systemImage: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.blue)
                    Label("Upload", systemImage: "arrow.up.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            if points.isEmpty {
                ContentUnavailableView(
                    "Collecting Live Traffic…",
                    systemImage: "waveform.path.ecg",
                    description: Text("Live download and upload throughput will appear here within a few seconds.")
                )
                .frame(height: 200)
            } else {
                Chart {
                    ForEach(points) { point in
                        AreaMark(
                            x: .value("Time", point.timestamp),
                            y: .value("KB/s", point.downloadKBps),
                            series: .value("Direction", "Download")
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.blue.opacity(0.28), Color.blue.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("KB/s", point.downloadKBps),
                            series: .value("Direction", "Download")
                        )
                        .foregroundStyle(.blue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("KB/s", point.uploadKBps),
                            series: .value("Direction", "Upload")
                        )
                        .foregroundStyle(.green)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let kbps = value.as(Double.self) {
                                Text(NetworkFormatting.formatCompactSpeed(kbps: kbps))
                                    .font(.caption2)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { value in
                        AxisValueLabel(format: .dateTime.hour().minute().second())
                            .font(.caption2)
                    }
                }
                .frame(height: 210)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
        )
    }
}
