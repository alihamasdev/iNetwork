import SwiftData
import SwiftUI

struct ActivityLogView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \NetworkEvent.timestamp, order: .reverse) private var events: [NetworkEvent]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(events.count) recorded events")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !events.isEmpty {
                    Button("Clear History", role: .destructive) {
                        for event in events {
                            modelContext.delete(event)
                        }
                        try? modelContext.save()
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if events.isEmpty {
                ContentUnavailableView(
                    "No Activity Yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Device joins, disconnects, speed limit changes, and auto-restored device names will appear here.")
                )
            } else {
                List(events) { event in
                    HStack(spacing: 12) {
                        Image(systemName: event.type.symbolName)
                            .font(.title3)
                            .foregroundStyle(color(for: event.type))
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.type.title)
                                .font(.callout.weight(.semibold))
                            Text(event.message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(event.timestamp.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .navigationTitle("Activity Log")
    }

    private func color(for type: NetworkEventType) -> Color {
        switch type {
        case .deviceJoined, .connectionRestored, .deviceUnblocked: .green
        case .nameRestored, .limitRestored: .blue
        case .limitChanged, .deviceRenamed: .orange
        case .deviceBlocked, .connectionLost, .routerRebooted: .red
        case .deviceLeft: .secondary
        }
    }
}
