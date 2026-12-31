import Charts
import SwiftUI

struct SpeedChartView: View {
    let points: [LiveSpeedPoint]
    let speedUnit: SpeedUnit

    private var yAxisTicks: [Double] {
        let peak = points.reduce(0.0) { max($0, max($1.downloadKBps, $1.uploadKBps)) }

        if peak <= 512 {
            return [0, 128, 256, 384, 512]
        } else if peak <= 768 {
            return [0, 128, 256, 384, 512, 640, 768]
        } else if peak <= 1024 {
            return [0, 128, 256, 384, 512, 640, 768, 896, 1024]
        } else if peak <= 2048 {
            return [0, 512, 1024, 1536, 2048]
        } else if peak <= 3072 {
            return [0, 1024, 2048, 3072]
        }

        let peakMB = ceil(peak / 1024.0)
        let stepMB: Double
        if peakMB <= 5 {
            stepMB = 1
        } else if peakMB <= 10 {
            stepMB = 2
        } else if peakMB <= 25 {
            stepMB = 5
        } else if peakMB <= 50 {
            stepMB = 10
        } else {
            stepMB = ceil(peakMB / 40.0) * 10
        }

        let topMB = ceil(peakMB / stepMB) * stepMB
        var ticks: [Double] = [0]
        var current = stepMB
        while current <= topMB {
            ticks.append(current * 1024.0)
            current += stepMB
        }
        return ticks
    }

    private var yAxisUpperBound: Double {
        yAxisTicks.last ?? 512
    }

    private func formatAxisLabel(kbps: Double) -> String {
        switch speedUnit {
        case .mixed:
            if kbps <= 0 {
                return "0 KB"
            } else if kbps >= 1_048_576 {
                let gb = kbps / 1_048_576.0
                if gb.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(gb)) GB"
                }
                return String(format: "%.1f GB", gb)
            } else if kbps >= 1024 {
                let mb = kbps / 1024.0
                if mb.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(mb)) MB"
                }
                return String(format: "%.1f MB", mb)
            } else if kbps >= 128 {
                let mbps = kbps / 128.0
                if mbps.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(mbps)) Mb"
                }
                return String(format: "%.1f Mb", mbps)
            } else {
                return "\(Int(kbps.rounded())) KB"
            }
        case .kBps:
            if kbps <= 0 {
                return "0 KB"
            } else if kbps >= 1_048_576 {
                let gb = kbps / 1_048_576.0
                if gb.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(gb)) GB"
                }
                return String(format: "%.1f GB", gb)
            } else if kbps >= 1024 {
                let mb = kbps / 1024.0
                if mb.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(mb)) MB"
                }
                return String(format: "%.1f MB", mb)
            } else {
                return "\(Int(kbps.rounded())) KB"
            }
        case .mbps:
            if kbps <= 0 {
                return "0 Mb"
            }
            let mbps = kbps / 128.0
            if mbps.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(mbps)) Mb"
            }
            return String(format: "%.1f Mb", mbps)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Spacer()
                HStack(spacing: 14) {
                    Label("Download", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                    Label("Upload", systemImage: "arrow.up.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }
            .padding(.bottom, 6)

            if points.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("Collecting live traffic…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 280)
            } else {
                Chart {
                    ForEach(points) { point in
                        AreaMark(
                            x: .value("Time", point.timestamp),
                            y: .value("KB/s", point.downloadKBps),
                            series: .value("Direction", "Download"),
                            stacking: .unstacked
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.green.opacity(0.28), Color.green.opacity(0.01)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)

                        AreaMark(
                            x: .value("Time", point.timestamp),
                            y: .value("KB/s", point.uploadKBps),
                            series: .value("Direction", "Upload"),
                            stacking: .unstacked
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.orange.opacity(0.28), Color.orange.opacity(0.01)],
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
                        .foregroundStyle(.green)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Time", point.timestamp),
                            y: .value("KB/s", point.uploadKBps),
                            series: .value("Direction", "Upload")
                        )
                        .foregroundStyle(.orange)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)
                    }
                }
                .chartYScale(domain: 0 ... yAxisUpperBound)
                .chartYAxis {
                    AxisMarks(position: .leading, values: yAxisTicks) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let kbps = value.as(Double.self) {
                                Text(formatAxisLabel(kbps: kbps))
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                    }
                }
                .chartXAxis(.hidden)
                .frame(height: 280)
            }
        }
        .padding(.vertical, 6)
    }
}
