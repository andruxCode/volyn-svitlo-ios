// WidgetExtension/SvitloWidget.swift
import WidgetKit
import SwiftUI

struct SvitloEntry: TimelineEntry {
    let date: Date
    let status: PowerStatus
}

struct SvitloProvider: TimelineProvider {
    func placeholder(in context: Context) -> SvitloEntry {
        SvitloEntry(date: Date(), status: StatusCalculator.compute())
    }

    func getSnapshot(in context: Context, completion: @escaping (SvitloEntry) -> Void) {
        completion(SvitloEntry(date: Date(), status: StatusCalculator.compute()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SvitloEntry>) -> Void) {
        Task {
            _ = await VolynApi.refresh()
            let now = Date()
            // Generate entries every 5 minutes for the next 30 minutes so countdown stays fresh
            var entries: [SvitloEntry] = []
            for step in 0..<6 {
                let d = now.addingTimeInterval(TimeInterval(step * 5 * 60))
                entries.append(SvitloEntry(date: d, status: StatusCalculator.compute(now: d)))
            }
            let nextReload = now.addingTimeInterval(15 * 60)
            completion(Timeline(entries: entries, policy: .after(nextReload)))
        }
    }
}

struct SvitloWidgetEntryView: View {
    var entry: SvitloEntry

    var body: some View {
        let st = entry.status
        HStack(spacing: 12) {
            // Left Winter Chess.com-style hero badge
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: st.powerOn
                                ? [Color(hex: 0x314057), Color(hex: 0x1E293B)]
                                : [Color(hex: 0x4C1D24), Color(hex: 0x2A1822)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                VStack(spacing: 4) {
                    Text("❄")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0xBAE6FD).opacity(0.8))
                    Image(systemName: st.powerOn ? "bolt.circle.fill" : "bolt.slash.circle.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(
                            st.powerOn ? Color(hex: 0x34D399) : Color(hex: 0xF43F5E),
                            st.powerOn ? Color(hex: 0xFEF08A) : Color.white
                        )
                }
            }
            .frame(width: 86, height: 112)

            // Right bold countdown + 6-hour tiles
            VStack(alignment: .leading, spacing: 5) {
                Text(st.heroTime)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(st.heroSub)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: 0xE0F2FE))
                    .lineLimit(1)

                // 6-hour rounded tiles (Chess.com style)
                HStack(spacing: 5) {
                    ForEach(st.tiles) { tile in
                        VStack(spacing: 3) {
                            Text(tile.label)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: 0x94A3B8))
                            ZStack {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(tileFill(tile, powerOn: st.powerOn))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .stroke(tileStroke(tile, powerOn: st.powerOn), lineWidth: tile.isNow ? 1.8 : 1.2)
                                    )
                                Text(tileMark(tile, powerOn: st.powerOn))
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .frame(width: 26, height: 22)
                        }
                    }
                }
                .padding(.top, 2)

                Text(st.footerLine)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor((st.isOffline || st.isStaleFallback) ? Color(hex: 0xFBBF24) : Color(hex: 0x93C5FD))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .winterWidgetBackground()
    }

    private func tileFill(_ tile: HourTile, powerOn: Bool) -> Color {
        if tile.isNow {
            return powerOn ? Color(hex: 0x10B981) : Color(hex: 0xE11D48)
        }
        return tile.isOn ? Color(hex: 0x34D399).opacity(0.18) : Color(hex: 0xF43F5E).opacity(0.22)
    }

    private func tileStroke(_ tile: HourTile, powerOn: Bool) -> Color {
        if tile.isNow { return Color(hex: 0xE0F2FE) }
        return tile.isOn ? Color(hex: 0x34D399) : Color(hex: 0xF43F5E)
    }

    private func tileMark(_ tile: HourTile, powerOn: Bool) -> String {
        if tile.isNow { return powerOn ? "⚡" : "✕" }
        if tile.isHalf { return "½" }
        return tile.isOn ? "" : "✕"
    }
}

@main
struct SvitloWidget: Widget {
    let kind: String = "SvitloWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SvitloProvider()) { entry in
            SvitloWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Світло 5.1 (Волинь)")
        .description("Графік відключень світла та таймер у зимовому стилі.")
        .supportedFamilies([.systemMedium])
    }
}

private extension View {
    @ViewBuilder
    func winterWidgetBackground() -> some View {
        let grad = LinearGradient(
            colors: [Color(hex: 0x273142), Color(hex: 0x1A202C)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        if #available(iOS 17.0, *) {
            self.containerBackground(grad, for: .widget)
        } else {
            self.background(grad)
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
