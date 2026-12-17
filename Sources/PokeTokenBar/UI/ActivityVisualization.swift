import SwiftUI

/// One way of drawing recent activity in the popover.
///
/// **Adding a visualization starts and ends in this file.** Add a `case` and the compiler points
/// at the remaining spots — `title(_:)`, `symbol` and `ActivityPanel.chart`, all below — then add one
/// name string to `Localization.swift`. The view itself can live anywhere.
///
/// **Do not add `default:` to either `switch`.** It is the only thing that turns this extension
/// point into a compile error instead of a comment: with a `default`, a new case without a view
/// still builds and the user who picks it gets an empty row.
///
/// Nothing outside this file branches on a specific visualization by name — the same kind of
/// extension point as a `UsageProvider` or `BinaryLocator.commonToolDirectories()`.
enum ActivityVisualization: String, CaseIterable, Sendable {
    /// Day-by-day bars for this month. **The default and first in the cycle** — an existing
    /// install's popover must not change on update.
    case monthlyBars
    /// The last 16 weeks as a calendar grid. Bars compare this month's amounts; the grid shows
    /// weekday patterns ("barely anything on weekends") at a glance, across months.
    case recentHeatmap

    static let `default` = ActivityVisualization.monthlyBars

    /// The next one in `allCases` order. The toggle lists every case, so a new case joins it on its own.
    var next: ActivityVisualization {
        let all = Self.allCases
        // The optional is the API's: `self` is always in `allCases`.
        guard let index = all.firstIndex(of: self) else { return Self.default }
        return all[(index + 1) % all.count]
    }

    func title(_ l: L) -> String {
        switch self {
        case .monthlyBars:    return l.dailyTrend
        case .recentHeatmap: return l.recentHeatmap
        }
    }

    /// The toggle's icon for this visualization.
    var symbol: String {
        switch self {
        case .monthlyBars:    return "chart.bar.fill"
        case .recentHeatmap: return "square.grid.3x3.fill"
        }
    }
}

/// Draws the visualization the user picked, plus the record of a day the user clicked.
///
/// **A click picks a day, not a view.** Clicking used to cycle the visualizations, so reaching for a
/// past day's numbers switched the chart away instead. Now a click on a bar or a cell pins that day's
/// record under the chart (`DayDetailCard`), and the visualization changes only through the
/// toggle at the caption's right end.
///
/// **Why not draw both.** Both answer "how has usage been going". Stacking them
/// would spend half the popover's height on two replies to one question. Showing one keeps the
/// popover quiet, and because visualizations do not compete for space, a third or fourth can be
/// added later.
@MainActor
struct ActivityPanel: View {
    let visualization: ActivityVisualization
    /// The selected bar window; it can cover fewer days than this month's live series.
    let series: [DailyUsage]
    /// The grid keeps this month's live values regardless of the selected bar period.
    var heatmapSeries: [DailyUsage]? = nil
    /// The bars split by provider when more than one was used. The grid does not: before this
    /// month only daily totals exist (`history`).
    var providers: [DailyTrendStack.ProviderSeries] = []
    /// The same providers over the whole month, so a grid day outside the bar window still splits.
    var monthProviders: [DailyTrendStack.ProviderSeries] = []
    var providerOrder: [String] = []
    /// Days before this month, for the grid. `UsageStore.dailyLedger`.
    var history = UsageLedger()
    let showsCost: Bool
    var window: Binding<DailyTrendWindow>? = nil
    var hasAvailableHistory = false
    let today: String
    let l: L
    /// The clicked day (`PopoverNavigation.selectedActivityDay`), kept across a visualization switch —
    /// the same day exists in both.
    var selectedDay: Binding<String?> = .constant(nil)
    let onSelect: (ActivityVisualization) -> Void

    var body: some View {
        let detail = selectedDay.wrappedValue.flatMap { day in
            DayDetail.make(day: day, series: series, monthSeries: heatmapSeries ?? series,
                           providers: providers, monthProviders: monthProviders,
                           history: history, showsCost: showsCost, l: l)
        }
        VStack(alignment: .leading, spacing: 6) {
            chart(detail: detail)
            if let detail {
                DayDetailCard(detail: detail, providerOrder: providerOrder, l: l) { selectedDay.wrappedValue = nil }
            }
        }
    }

    /// The selection the charts highlight: only a day that has a record, so a click on a day with
    /// nothing recorded (a zero-filled bar before recording began) does not light a bar with no card.
    private func shownSelection(_ detail: DayDetail?) -> Binding<String?> {
        Binding(get: { detail?.day }, set: { selectedDay.wrappedValue = $0 })
    }

    @ViewBuilder
    private func chart(detail: DayDetail?) -> some View {
        let shown = shownSelection(detail)
        let toggle = AnyView(VisualizationToggle(current: visualization, l: l, onSelect: onSelect))
        switch visualization {
        case .monthlyBars:
            MonthDailyTrend(series: series, providers: providers, providerOrder: providerOrder,
                            showsCost: showsCost, window: window, hasAvailableHistory: hasAvailableHistory,
                            today: today, l: l, trailing: toggle, selectedDay: shown)
        case .recentHeatmap:
            ActivityHeatmap(series: heatmapSeries ?? series, history: history,
                            showsCost: showsCost, today: today, l: l, trailing: toggle,
                            selectedDay: shown)
        }
    }
}

/// Clicking the day that is already open closes it; clicking another day moves the card there.
enum DaySelection {
    static func toggled(_ current: String?, clicked day: String) -> String? {
        current == day ? nil : day
    }
}

/// Switches the visualization — one small icon per case, so the choice is visible instead of hidden
/// behind a click on the chart. Plain buttons rather than a segmented `Picker`, which is too tall
/// for the caption row and does not render in `ImageRenderer` tests.
///
/// The cases come from `allCases`, so a contributor adding one gets another segment for free.
@MainActor
struct VisualizationToggle: View {
    let current: ActivityVisualization
    let l: L
    let onSelect: (ActivityVisualization) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ActivityVisualization.allCases, id: \.self) { item in
                let isCurrent = item == current
                Button { onSelect(item) } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isCurrent ? Color.primary : Color.secondary.opacity(0.7))
                        .frame(width: 20, height: 15)
                        .background(isCurrent ? Color.primary.opacity(0.16) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.title(l))
                .accessibilityLabel(item.title(l))
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .padding(1)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}
