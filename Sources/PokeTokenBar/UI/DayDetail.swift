import SwiftUI

/// What the card under the activity chart says about one clicked day — pure, so which numbers
/// appear for which kind of day can be checked headlessly.
///
/// Two kinds of day exist. Days the providers still report (this month, or the bars' rolling window)
/// carry the full record: tokens by type, cost, and the split by provider. Older days come from
/// `UsageLedger`, which keeps a daily total only; for those the card says so instead of showing
/// zeros that would read as "nothing used".
struct DayDetail: Equatable {
    struct Row: Equatable {
        var id: String
        var name: String
        var tokens: String
        var cost: String?
    }

    struct TokenType: Equatable {
        var name: String
        var value: String
    }

    var day: String
    var stamp: String
    var tokens: String
    var cost: String?
    /// Input / output / cache write / cache read. Empty for a ledger-only day.
    var tokenTypes: [TokenType]
    /// Providers that used something that day, in the bars' stack order.
    var providers: [Row]
    /// Only a daily total is recorded for this day (`UsageLedger`).
    var totalsOnly: Bool

    /// `series` / `providers` are what the bars draw (the selected window), `monthSeries` /
    /// `monthProviders` the whole month (the grid's days). A day is looked up in both, so a grid day
    /// outside the bar window keeps its split by provider, before falling back to the ledger. Cost
    /// follows the totals' rule: only with `showsCost`, and per provider only for those that bill.
    static func make(day: String, series: [DailyUsage], monthSeries: [DailyUsage],
                     providers: [DailyTrendStack.ProviderSeries],
                     monthProviders: [DailyTrendStack.ProviderSeries] = [],
                     history: UsageLedger, showsCost: Bool, l: L) -> DayDetail? {
        let stamp = DailyTrendMetrics.dayStamp(day, language: l.lang)
        if let usage = series.first(where: { $0.date == day }) ?? monthSeries.first(where: { $0.date == day }) {
            // A provider belongs on the card when it used something *that day* — not when its series
            // has a total. `DailyTrendStack.ordered` drops series that sum to zero, so filtering through
            // it would lose a provider idle across the bar window but active on a grid day before it.
            // Each id is looked up in the window series and then the month series, and rows are
            // ordered like the stack: larger day first, ties by id so the order cannot flip.
            var seen = Set<String>()
            let rows: [Row] = (providers + monthProviders)
                .filter { seen.insert($0.id).inserted }
                .compactMap { provider -> (row: Row, tokens: Int)? in
                    let used = provider.days.first(where: { $0.date == day })
                        ?? monthProviders.first(where: { $0.id == provider.id })?.days.first(where: { $0.date == day })
                    guard let used, used.totalTokens > 0 else { return nil }
                    let row = Row(id: provider.id, name: provider.name, tokens: TokenFormatter.compact(used.totalTokens),
                                  cost: showsCost && provider.reportsCost ? used.usageCost.text(l) : nil)
                    return (row, used.totalTokens)
                }
                .sorted { $0.tokens != $1.tokens ? $0.tokens > $1.tokens : $0.row.id < $1.row.id }
                .map(\.row)
            let types = usage.totalTokens > 0 ? [
                TokenType(name: l.tokenInput, value: TokenFormatter.compact(usage.inputTokens)),
                TokenType(name: l.tokenOutput, value: TokenFormatter.compact(usage.outputTokens)),
                TokenType(name: l.tokenCacheWrite, value: TokenFormatter.compact(usage.cacheCreationTokens)),
                TokenType(name: l.tokenCacheRead, value: TokenFormatter.compact(usage.cacheReadTokens)),
            ] : []
            return DayDetail(day: day, stamp: stamp, tokens: TokenFormatter.compact(usage.totalTokens),
                             cost: showsCost ? usage.usageCost.text(l) : nil,
                             tokenTypes: types, providers: rows, totalsOnly: false)
        }
        guard history.covers(day) else { return nil }
        return DayDetail(day: day, stamp: stamp, tokens: TokenFormatter.compact(history.tokens(on: day)),
                         cost: nil, tokenTypes: [], providers: [], totalsOnly: true)
    }
}

/// The clicked day's record, pinned under the chart until closed or another day is clicked.
@MainActor
struct DayDetailCard: View {
    let detail: DayDetail
    var providerOrder: [String] = []
    let l: L
    let onClose: () -> Void

    var body: some View {
        let colors = DailyTrendStack.colorIndices(for: detail.providers.map(\.id), registry: providerOrder,
                                                  paletteCount: MonthDailyTrend.providerPalette.count)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(detail.stamp).fontWeight(.semibold)
                Text(detail.tokens)
                if let cost = detail.cost { Text(cost).foregroundStyle(.secondary) }
                Spacer(minLength: 4)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(l.close)
                .accessibilityLabel(l.close)
            }
            .font(.caption)
            .monospacedDigit()
            if detail.totalsOnly {
                Text(l.dayDetailTotalsOnly)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !detail.tokenTypes.isEmpty {
                // One line where it fits; long labels (es/de/fr) wrap to two pairs, as the
                // provider rows do, instead of clipping.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { tokenTypes(detail.tokenTypes) }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) { tokenTypes(Array(detail.tokenTypes.prefix(2))) }
                        HStack(spacing: 8) { tokenTypes(Array(detail.tokenTypes.dropFirst(2))) }
                    }
                }
                .font(.caption2)
                .monospacedDigit()
                .lineLimit(1)
            }
            ForEach(detail.providers, id: \.id) { row in
                HStack(spacing: 4) {
                    if detail.providers.count > 1 {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(MonthDailyTrend.providerPalette[(colors[row.id] ?? 0) % MonthDailyTrend.providerPalette.count])
                            .frame(width: 6, height: 6)
                    }
                    Text(row.name).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(row.tokens)
                    if let cost = row.cost {
                        Text(cost).foregroundStyle(.tertiary)
                            .lineLimit(1).fixedSize()
                            .frame(minWidth: 56, alignment: .trailing)
                    }
                }
                .font(.caption2)
                .monospacedDigit()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private func tokenTypes(_ types: [DayDetail.TokenType]) -> some View {
        ForEach(types, id: \.name) { type in
            HStack(spacing: 2) {
                Text(type.name).foregroundStyle(.tertiary)
                Text(type.value).foregroundStyle(.secondary)
            }
            .fixedSize()
        }
    }
}
