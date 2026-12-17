import XCTest
import SwiftUI
import AppKit
@testable import PokeTokenBar

/// Contract guards for the visualization choice (`ActivityVisualization`) and the calendar grid
/// (`ActivityHeatmapMetrics`).
///
/// The real traps in this feature are two.
/// ① **Date arithmetic in the grid.** Advancing a day by a fixed 86400 seconds slips the grid in a
///    month with DST, and that bug is green or red depending on the contributor's time zone — it
///    passes in Asia/Seoul and fails only in America/Los_Angeles. So the tests inject a DST zone.
/// ② **Is the extension point really that narrow.** "Just add a case" is a lie unless checked.
final class ActivityVisualizationTests: XCTestCase {

    // MARK: Choice — the extension point

    /// The default is the existing bar chart. If it changed, an update alone would silently change
    /// people's popover.
    func testDefaultVisualizationIsTheExistingBarChart() {
        XCTAssertEqual(ActivityVisualization.default, .monthlyBars)
        XCTAssertEqual(ActivityVisualization.allCases.first, .monthlyBars,
                       "the cycle must start at the default too")
    }

    /// The cycle visits `allCases` once and comes back. No hardcoded count — a contributor adding a
    /// visualization should not have to touch this test.
    func testCyclingVisitsEveryVisualizationExactlyOnceAndWrapsAround() {
        var seen: [ActivityVisualization] = []
        var current = ActivityVisualization.default
        for _ in ActivityVisualization.allCases {
            seen.append(current)
            current = current.next
        }
        XCTAssertEqual(Set(seen), Set(ActivityVisualization.allCases), "every visualization must be visited")
        XCTAssertEqual(seen.count, Set(seen).count, "nothing may be visited twice in one lap")
        XCTAssertEqual(current, .default, "one lap must come back to the start")
    }

    /// Every visualization has a name in every language. The exhaustive `switch` catches a missing
    /// case at compile time, but not one that returns an empty string.
    func testEveryVisualizationHasANonEmptyTitleInEveryLanguage() {
        for visualization in ActivityVisualization.allCases {
            for lang in AppLanguage.allCases {
                let title = visualization.title(L(lang))
                XCTAssertFalse(title.trimmingCharacters(in: .whitespaces).isEmpty,
                               "\(visualization.rawValue) has no \(lang.rawValue) title")
            }
        }
    }

    /// Save and restore. An unknown rawValue falls back to the default — going back to a build
    /// without that visualization, or a stray `defaults write`, must not leave the popover empty.
    func testSelectionRoundTripsAndUnknownValuesFallBack() {
        let name = "vis-\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name) }

        suite.set(ActivityVisualization.recentHeatmap.rawValue, forKey: "activityVisualization")
        XCTAssertEqual(stored(in: suite), .recentHeatmap)

        suite.set("someVisualizationFromTheFuture", forKey: "activityVisualization")
        XCTAssertEqual(stored(in: suite), .default, "unknown values fall back to the default, never an empty popover")
    }

    private func stored(in suite: UserDefaults) -> ActivityVisualization {
        ActivityVisualization(rawValue: suite.string(forKey: "activityVisualization") ?? "")
            ?? .default
    }

    // MARK: Grid geometry

    private let zone = TimeZone(identifier: "America/Los_Angeles")!

    private func calendar(firstWeekday: Int = 2) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        cal.firstWeekday = firstWeekday
        return cal
    }

    private func days(_ pairs: [String: Int] = [:]) -> [String: Int] { pairs }

    func testEveryColumnHasSevenDaysSoWeekdayRowsLineUp() {
        let columns = ActivityHeatmapMetrics.columns(
            days: days(), first: "2026-09-01", last: "2026-09-30",
            calendar: calendar(), timeZone: zone)
        XCTAssertFalse(columns.isEmpty)
        XCTAssertTrue(columns.allSatisfy { $0.count == 7 },
                      "a column without seven days shifts every weekday below it")
    }

    /// Days outside the range at the start of the first column and the end of the last are marked.
    /// Without the flag last month's final day draws as a zero and reads as an unused day.
    func testDaysOutsideTheMonthAreMarkedRatherThanDrawnAsZero() {
        let columns = ActivityHeatmapMetrics.columns(
            days: days(), first: "2026-09-01", last: "2026-09-30",
            calendar: calendar(), timeZone: zone)
        let cells = columns.flatMap { $0 }
        // 2026-09-01 is a Tuesday, so a Monday-first grid starts with August 31.
        XCTAssertEqual(cells.filter(\.isOutsideRange).map(\.date).first, "2026-08-31")
        XCTAssertTrue(cells.filter { !$0.isOutsideRange }.allSatisfy { $0.date.hasPrefix("2026-09") },
                      "every cell marked in range must belong to the month")
        XCTAssertEqual(cells.filter { !$0.isOutsideRange }.count, 30, "September has 30 days")
    }

    /// Walks **every** combination where adding a fixed 86400 seconds would break the grid.
    ///
    /// Checking only March (spring forward) with a Monday start stayed **green** with 86400
    /// injected: the US transition (Sunday 02:00) is the last day of a Monday-first week, so the
    /// stride never crosses it. The break is **Sunday start + fall back** — 86400 seconds after
    /// Nov 1 00:00 PDT is **Nov 1 23:00 PST**, not Nov 2, so the same date appears twice.
    ///
    /// Hence both week starts × both transition months. With one combination there is no telling
    /// a guard that protects nothing from one that works.
    func testGridStaysContiguousAcrossDSTInEveryWeekStartAndDirection() {
        let months = [("2026-03-01", "2026-03-31"),    // spring forward (23 hours)
                      ("2026-11-01", "2026-11-30")]    // fall back (25 hours)
        for firstWeekday in [1, 2] {
            for (first, last) in months {
                let cal = calendar(firstWeekday: firstWeekday)
                let columns = ActivityHeatmapMetrics.columns(days: days(), first: first, last: last,
                                                          calendar: cal, timeZone: zone)
                let dates = columns.flatMap { $0.map(\.date) }
                XCTAssertEqual(Set(dates).count, dates.count,
                               "firstWeekday=\(firstWeekday) \(first): a date repeats — the grid slipped a day")

                let formatter = LocalUsageReader.localDayFormatter(timeZone: zone)
                for index in 1..<dates.count {
                    let previous = formatter.date(from: dates[index - 1])!
                    let expected = formatter.string(
                        from: cal.date(byAdding: .day, value: 1, to: previous)!)
                    XCTAssertEqual(dates[index], expected,
                                   "firstWeekday=\(firstWeekday): \(dates[index - 1]) → \(dates[index]) breaks the sequence")
                }
            }
        }
    }

    func testGridStartDayFollowsTheCalendarFirstWeekday() {
        let monday = ActivityHeatmapMetrics.columns(
            days: days(), first: "2026-09-01", last: "2026-09-30",
            calendar: calendar(firstWeekday: 2), timeZone: zone)
        let sunday = ActivityHeatmapMetrics.columns(
            days: days(), first: "2026-09-01", last: "2026-09-30",
            calendar: calendar(firstWeekday: 1), timeZone: zone)
        XCTAssertNotEqual(monday.first?.first?.date, sunday.first?.first?.date,
                          "the first weekday is the locale's call — hardcoded, these two would match")
    }

    /// The grid covers the whole month whatever its length and starting weekday. Checking one month
    /// would pass on the case where February fits exactly four weeks.
    func testGridCoversEveryDayOfEveryMonthInAYear() throws {
        let formatter = LocalUsageReader.localDayFormatter(timeZone: zone)
        var cal = calendar()
        for month in 1...12 {
            let start = String(format: "2026-%02d-01", month)
            let startDate = try XCTUnwrap(formatter.date(from: start))
            let range = try XCTUnwrap(cal.range(of: .day, in: .month, for: startDate))
            let last = String(format: "2026-%02d-%02d", month, range.count)

            let inRange = ActivityHeatmapMetrics.columns(days: days(), first: start, last: last,
                                                      calendar: cal, timeZone: zone)
                .flatMap { $0 }.filter { !$0.isOutsideRange }.map(\.date)
            XCTAssertEqual(inRange.count, range.count, "month \(month) is not fully in the grid")
            XCTAssertEqual(inRange.first, start)
            XCTAssertEqual(inRange.last, last)
        }
    }

    func testUnparseableRangeYieldsAnEmptyGridRatherThanCrashing() {
        XCTAssertTrue(ActivityHeatmapMetrics.columns(days: days(), first: "nope", last: "2026-09-30",
                                                  calendar: calendar(), timeZone: zone).isEmpty)
        XCTAssertTrue(ActivityHeatmapMetrics.columns(days: days(), first: "2026-09-30",
                                                  last: "2026-09-01",
                                                  calendar: calendar(), timeZone: zone).isEmpty,
                      "a reversed range makes no grid")
    }

    /// Row labels start where the grid's columns start, or every row is labeled with the wrong day.
    func testWeekdayLabelsFollowTheFirstWeekdayAndTheDisplayLanguage() {
        let mondayFirst = ActivityHeatmapMetrics.weekdayLabels(firstWeekday: 2,
                                                            locale: Locale(identifier: "en_US"))
        XCTAssertEqual(mondayFirst, ["M", "T", "W", "T", "F", "S", "S"])
        let sundayFirst = ActivityHeatmapMetrics.weekdayLabels(firstWeekday: 1,
                                                            locale: Locale(identifier: "ko_KR"))
        XCTAssertEqual(sundayFirst.first, "일")
        XCTAssertEqual(sundayFirst.last, "토")
    }

    // MARK: Shade levels

    /// 0 (unused) splits from 1 (a little). Boundaries are inclusive (`<=`), so a day at exactly 25%
    /// does not leak a level up.
    func testLevelSeparatesUnusedDaysAndSplitsTheRestIntoQuartiles() {
        let peak = 100_000_000
        XCTAssertEqual(ActivityHeatmapMetrics.level(tokens: 0, peak: peak), 0)
        XCTAssertEqual(ActivityHeatmapMetrics.level(tokens: 1, peak: peak), 1)
        XCTAssertEqual(ActivityHeatmapMetrics.level(tokens: 25_000_000, peak: peak), 1)
        XCTAssertEqual(ActivityHeatmapMetrics.level(tokens: 25_000_001, peak: peak), 2)
        XCTAssertEqual(ActivityHeatmapMetrics.level(tokens: 50_000_000, peak: peak), 2)
        XCTAssertEqual(ActivityHeatmapMetrics.level(tokens: 75_000_000, peak: peak), 3)
        XCTAssertEqual(ActivityHeatmapMetrics.level(tokens: peak, peak: peak), 4)
    }

    /// Cells outside the range (-1) are clear — any color would claim something about that day.
    /// The levels use the contribution greens, not the accent color, which would read as one
    /// provider's color in the bars' palette.
    func testOutsideRangeCellsAreDrawnAsNothing() {
        XCTAssertEqual(ActivityHeatmapMetrics.fill(level: -1), Color.clear)
        XCTAssertNotEqual(ActivityHeatmapMetrics.fill(level: 0), Color.clear,
                          "an unused day is drawn, not clear — the day existed")
        XCTAssertEqual(Set((0...4).map { ActivityHeatmapMetrics.fill(level: $0) }).count, 5,
                       "every level needs its own green")
        for level in 0...4 {
            XCTAssertNotEqual(ActivityHeatmapMetrics.fill(level: level), Color.accentColor,
                              "level \(level) uses the accent color")
        }
    }

    // MARK: The popover's window

    private func series(through today: String) -> [DailyUsage] {
        let day = Int(today.suffix(2))!
        return (1...day).map { index in
            usage(String(format: "%@-%02d", String(today.prefix(7)), index), 1_000)
        }
    }

    private func usage(_ date: String, _ tokens: Int) -> DailyUsage {
        DailyUsage(date: date, inputTokens: 0, outputTokens: tokens, cacheCreationTokens: 0,
                   cacheReadTokens: 0, totalTokens: tokens, totalCost: 0)
    }

    /// A ledger that has recorded every day of the months given, at 1,000 tokens a day.
    private func ledger(months: [String]) -> UsageLedger {
        var ledger = UsageLedger()
        for month in months {
            let number = Int(month.suffix(2))!
            let days = number == 2 ? 28 : [4, 6, 9, 11].contains(number) ? 30 : 31
            ledger.merge(series(through: "\(month)-\(days)"))
        }
        return ledger
    }

    private func grid(ledger: UsageLedger, series: [DailyUsage], today: String,
                      firstWeekday: Int = 2) -> [[ActivityCell]] {
        ActivityHeatmapMetrics.recentGrid(
            days: ActivityHeatmapMetrics.days(ledger: ledger, series: series),
            recordedSince: ActivityHeatmapMetrics.recordedSince(ledger: ledger, series: series),
            today: today, calendar: calendar(firstWeekday: firstWeekday), timeZone: zone)
    }

    /// The grid is `weeks` columns whatever the day, and its last column is the week of today —
    /// on the 1st, mid-month, and in November with Sunday-first weeks (the DST combination that
    /// breaks fixed-length arithmetic, see `columns`).
    func testGridIsAlwaysSixteenWeeksEndingWithTodaysWeek() {
        let history = ledger(months: ["2026-06", "2026-07", "2026-08", "2026-09", "2026-10"])
        for (today, firstWeekday) in [("2026-10-01", 2), ("2026-10-19", 2), ("2026-11-03", 1),
                                      ("2026-10-31", 1)] {
            let cells = grid(ledger: history, series: [], today: today, firstWeekday: firstWeekday)
            XCTAssertEqual(cells.count, ActivityHeatmapMetrics.weeks, "\(today): wrong width")
            XCTAssertTrue(cells.last?.contains { $0.date == today } == true,
                          "\(today): the last column is not today's week")
            XCTAssertEqual(cells.joined().filter { !$0.isOutsideRange }.last?.date, today,
                           "\(today): today must be the last day in range")
            XCTAssertEqual(Set(cells.joined().map(\.date)).count, ActivityHeatmapMetrics.weeks * 7,
                           "\(today): a day repeats or is missing")
        }
    }

    /// The point of the window: the 1st of the month does not empty the grid. September comes from
    /// the ledger, October from the live series.
    func testTheFirstOfTheMonthKeepsLastMonthsDays() {
        let cells = grid(ledger: ledger(months: ["2026-08", "2026-09"]),
                         series: series(through: "2026-10-01"), today: "2026-10-01").joined()
        let used = cells.filter { !$0.isOutsideRange && $0.tokens > 0 }.map(\.date)
        XCTAssertTrue(used.contains("2026-09-30"), "last month vanished on the 1st")
        XCTAssertTrue(used.contains("2026-10-01"))
        XCTAssertGreaterThan(used.count, 7 * 8, "the window should be filled from the ledger")
    }

    /// Before the app started recording there is no data, which is not the same as no usage: those
    /// days are outside the range (drawn as nothing), while the grid keeps its width.
    func testDaysBeforeRecordingBeganAreOutsideTheRange() {
        let cells = grid(ledger: UsageLedger(), series: series(through: "2026-10-19"),
                         today: "2026-10-19")
        XCTAssertEqual(cells.count, ActivityHeatmapMetrics.weeks)
        let inRange = cells.joined().filter { !$0.isOutsideRange }.map(\.date)
        XCTAssertEqual(inRange.first, "2026-10-01", "September was not recorded, so it is unknown")
        XCTAssertTrue(cells.joined().contains { $0.date == "2026-09-30" && $0.isOutsideRange })
    }

    /// The ledger saves once per refresh, so its today can trail the live series. The grid takes the
    /// larger, like `UsageLedger.merge`, so it never shows less than the bars for the same day.
    func testLiveSeriesWinsWhenTheLedgerTrails() {
        var history = UsageLedger()
        history.merge([usage("2026-10-19", 500)])
        let days = ActivityHeatmapMetrics.days(ledger: history, series: [usage("2026-10-19", 2_000)])
        XCTAssertEqual(days["2026-10-19"], 2_000)
        let lower = ActivityHeatmapMetrics.days(ledger: history, series: [usage("2026-10-19", 100)])
        XCTAssertEqual(lower["2026-10-19"], 500, "a day never goes down")
    }

    /// The title states the window, so its number has to follow `weeks` in every language.
    func testTitleStatesTheWindowLength() {
        for lang in AppLanguage.allCases {
            XCTAssertTrue(L(lang).recentHeatmap.contains("\(ActivityHeatmapMetrics.weeks)"),
                          "\(lang.rawValue) title does not say \(ActivityHeatmapMetrics.weeks)")
        }
    }

    // MARK: Panel

    /// The bars inside the panel still stack by provider. `ActivityPanel` sits between the popover
    /// and `MonthDailyTrend`, so a dropped `providers` argument would silently fall back to
    /// single-color bars and still compile.
    @MainActor
    func testPanelBarsDrawTheSameAsTheTrendItWraps() throws {
        let one = series(through: "2026-08-24")
        let two = [DailyTrendStack.ProviderSeries(id: "a", name: "A", days: one, reportsCost: false),
                   DailyTrendStack.ProviderSeries(id: "b", name: "B", days: one, reportsCost: false)]
        let total = one.map { usage($0.date, 2_000) }
        let panel = try pixels(ActivityPanel(visualization: .monthlyBars, series: total,
                                             providers: two, providerOrder: ["a", "b"],
                                             showsCost: false, today: "2026-08-24", l: L(.en),
                                             onSelect: { _ in }))
        let stacked = try pixels(MonthDailyTrend(series: total, providers: two,
                                                 providerOrder: ["a", "b"], showsCost: false,
                                                 today: "2026-08-24", l: L(.en),
                                                 trailing: AnyView(VisualizationToggle(current: .monthlyBars, l: L(.en), onSelect: { _ in }))))
        let flat = try pixels(MonthDailyTrend(series: total, showsCost: false,
                                              today: "2026-08-24", l: L(.en),
                                              trailing: AnyView(VisualizationToggle(current: .monthlyBars, l: L(.en), onSelect: { _ in }))))
        XCTAssertNotEqual(stacked, flat, "two providers must stack, or this test proves nothing")
        XCTAssertEqual(panel, stacked, "the panel dropped the provider stack")
    }

    /// The panel hands the ledger to the grid. `history` has a default, so dropping it would compile
    /// and quietly bring back a grid that empties on the 1st.
    @MainActor
    func testPanelGridDrawsTheLedgersEarlierMonths() throws {
        let history = ledger(months: ["2026-07"])
        let total = series(through: "2026-08-24")
        let dots = AnyView(VisualizationToggle(current: .recentHeatmap, l: L(.en), onSelect: { _ in }))
        let panel = try pixels(ActivityPanel(visualization: .recentHeatmap, series: total,
                                             history: history, showsCost: false,
                                             today: "2026-08-24", l: L(.en), onSelect: { _ in }))
        let withHistory = try pixels(ActivityHeatmap(series: total, history: history, showsCost: false,
                                                     today: "2026-08-24", l: L(.en), trailing: dots))
        let monthOnly = try pixels(ActivityHeatmap(series: total, history: UsageLedger(),
                                                   showsCost: false, today: "2026-08-24", l: L(.en),
                                                   trailing: dots))
        XCTAssertNotEqual(withHistory, monthOnly, "July must show, or this test proves nothing")
        XCTAssertEqual(panel, withHistory, "the panel dropped the ledger")
    }

    /// A visualization wrapper must preserve the bar period picker and its selected axis.
    @MainActor
    func testPanelPreservesTheSelectedBarPeriodAndPicker() throws {
        let total = series(through: "2026-08-24")
        let selected = Array(total.suffix(7))
        let period = Binding.constant(DailyTrendWindow.d7)
        let dots = AnyView(VisualizationToggle(current: .monthlyBars, l: L(.en), onSelect: { _ in }))
        let panel = try pixels(ActivityPanel(visualization: .monthlyBars, series: selected,
                                             showsCost: false, window: period, hasAvailableHistory: true,
                                             today: "2026-08-24", l: L(.en), onSelect: { _ in }))
        let expected = try pixels(MonthDailyTrend(series: selected, showsCost: false, window: period,
                                                 hasAvailableHistory: true, today: "2026-08-24",
                                                 l: L(.en), trailing: dots))
        let month = try pixels(MonthDailyTrend(series: selected, showsCost: false,
                                              today: "2026-08-24", l: L(.en), trailing: dots))
        XCTAssertNotEqual(expected, month, "the fixture must distinguish the selected period and picker")
        XCTAssertEqual(panel, expected, "the wrapper dropped the selected period or picker")
    }

    /// Empty recent usage must leave the period picker and switch dots available for recovery.
    @MainActor
    func testPanelKeepsThePickerForAnEmptySelectedWindow() throws {
        let empty = series(through: "2026-08-24").suffix(7).map { usage($0.date, 0) }
        let period = Binding.constant(DailyTrendWindow.d7)
        let panel = ActivityPanel(visualization: .monthlyBars, series: empty,
                                  showsCost: false, window: period, hasAvailableHistory: true,
                                  today: "2026-08-24", l: L(.en), onSelect: { _ in })
        let renderer = ImageRenderer(content: panel.frame(width: PopoverMetrics.contentWidth))
        XCTAssertGreaterThan(try XCTUnwrap(renderer.cgImage).height, 0,
                             "an empty selected window must not hide both controls")
    }

    /// A short bar window must not remove this month's earlier live usage from the grid.
    @MainActor
    func testPanelGridUsesTheWholeMonthIndependentlyOfTheBarWindow() throws {
        let month = series(through: "2026-08-24")
        let selected = Array(month.suffix(7))
        let dots = AnyView(VisualizationToggle(current: .recentHeatmap, l: L(.en), onSelect: { _ in }))
        let panel = try pixels(ActivityPanel(visualization: .recentHeatmap, series: selected,
                                             heatmapSeries: month, showsCost: false,
                                             window: .constant(.d7), today: "2026-08-24",
                                             l: L(.en), onSelect: { _ in }))
        let expected = try pixels(ActivityHeatmap(series: month, history: UsageLedger(), showsCost: false,
                                                  today: "2026-08-24", l: L(.en), trailing: dots))
        let recentOnly = try pixels(ActivityHeatmap(series: selected, history: UsageLedger(), showsCost: false,
                                                    today: "2026-08-24", l: L(.en), trailing: dots))
        XCTAssertNotEqual(expected, recentOnly, "the fixture must contain usage outside the bar window")
        XCTAssertEqual(panel, expected, "the grid used the bar window instead of the full month")
    }

    // MARK: Day selection

    /// A click opens a day; the same day again closes it; another day moves the card.
    func testClickingADayTogglesItsRecord() {
        XCTAssertEqual(DaySelection.toggled(nil, clicked: "2026-08-20"), "2026-08-20")
        XCTAssertNil(DaySelection.toggled("2026-08-20", clicked: "2026-08-20"))
        XCTAssertEqual(DaySelection.toggled("2026-08-20", clicked: "2026-08-21"), "2026-08-21")
    }

    /// A day the providers still report carries the full record: tokens by type, cost, and the
    /// split by provider — only providers that used something, and cost only for those that bill.
    func testDayRecordShowsTypesCostAndProviders() throws {
        func day(_ date: String, _ tokens: Int, cost: Double) -> DailyUsage {
            DailyUsage(date: date, inputTokens: tokens / 2, outputTokens: tokens / 4, cacheCreationTokens: 0,
                       cacheReadTokens: tokens / 4, totalTokens: tokens, totalCost: cost, costCoverage: .estimate)
        }
        let providers = [
            DailyTrendStack.ProviderSeries(id: "a", name: "Alpha", days: [day("2026-08-20", 3_000_000, cost: 2)],
                                           reportsCost: true),
            DailyTrendStack.ProviderSeries(id: "b", name: "Beta", days: [day("2026-08-20", 1_000_000, cost: 0)],
                                           reportsCost: false),
            DailyTrendStack.ProviderSeries(id: "c", name: "Idle", days: [day("2026-08-20", 0, cost: 0)],
                                           reportsCost: true),
        ]
        let total = [day("2026-08-20", 4_000_000, cost: 2)]
        let detail = try XCTUnwrap(DayDetail.make(day: "2026-08-20", series: total, monthSeries: total,
                                                  providers: providers, history: UsageLedger(),
                                                  showsCost: true, l: L(.en)))
        XCTAssertFalse(detail.totalsOnly)
        XCTAssertEqual(detail.tokens, TokenFormatter.compact(4_000_000))
        XCTAssertEqual(detail.cost, "$2.00")
        XCTAssertEqual(detail.tokenTypes.map(\.value),
                       [2_000_000, 1_000_000, 0, 1_000_000].map(TokenFormatter.compact))
        XCTAssertEqual(detail.providers.map(\.name), ["Alpha", "Beta"], "idle providers are left out")
        XCTAssertEqual(detail.providers.map(\.cost), ["$2.00", nil], "only billing providers show cost")

        let hidden = try XCTUnwrap(DayDetail.make(day: "2026-08-20", series: total, monthSeries: total,
                                                  providers: providers, history: UsageLedger(),
                                                  showsCost: false, l: L(.en)))
        XCTAssertNil(hidden.cost)
        XCTAssertEqual(hidden.providers.compactMap(\.cost), [])
    }

    /// The grid reaches days the bars' window does not: totals come from the month series and the
    /// split from the month-long provider series — the windowed providers do not hold that day.
    func testDayOutsideTheBarWindowKeepsTotalsAndProviderSplit() throws {
        let month = series(through: "2026-08-24")
        let window = Array(month.suffix(7))
        let monthProviders = [
            DailyTrendStack.ProviderSeries(id: "a", name: "Alpha", days: month, reportsCost: false),
            DailyTrendStack.ProviderSeries(id: "b", name: "Beta", days: month, reportsCost: false),
        ]
        let windowProviders = monthProviders.map {
            DailyTrendStack.ProviderSeries(id: $0.id, name: $0.name, days: Array($0.days.suffix(7)),
                                           reportsCost: $0.reportsCost)
        }
        let detail = try XCTUnwrap(DayDetail.make(day: "2026-08-03", series: window, monthSeries: month,
                                                  providers: windowProviders, monthProviders: monthProviders,
                                                  history: UsageLedger(), showsCost: false, l: L(.en)))
        XCTAssertFalse(detail.totalsOnly)
        XCTAssertEqual(detail.tokens, TokenFormatter.compact(month.first { $0.date == "2026-08-03" }!.totalTokens))
        XCTAssertEqual(Set(detail.providers.map(\.name)), ["Alpha", "Beta"],
                       "a grid day outside the bar window lost its split by provider")
    }

    /// The panel forwards the month-long providers to the card: without them a grid day outside
    /// the bar window draws a card with no provider rows.
    @MainActor
    func testPanelForwardsMonthProvidersToTheCard() throws {
        let month = series(through: "2026-08-24")
        let window = Array(month.suffix(7))
        let monthProviders = [
            DailyTrendStack.ProviderSeries(id: "a", name: "Alpha", days: month, reportsCost: false),
            DailyTrendStack.ProviderSeries(id: "b", name: "Beta", days: month, reportsCost: false),
        ]
        let windowProviders = monthProviders.map {
            DailyTrendStack.ProviderSeries(id: $0.id, name: $0.name, days: Array($0.days.suffix(7)),
                                           reportsCost: false)
        }
        func height(_ forwarded: [DailyTrendStack.ProviderSeries]) throws -> Int {
            let view = ActivityPanel(visualization: .recentHeatmap, series: window, heatmapSeries: month,
                                     providers: windowProviders, monthProviders: forwarded,
                                     showsCost: false, today: "2026-08-24", l: L(.en),
                                     selectedDay: .constant("2026-08-03"), onSelect: { _ in })
            let renderer = ImageRenderer(content: view.frame(width: PopoverMetrics.contentWidth))
            return try XCTUnwrap(renderer.cgImage).height
        }
        XCTAssertGreaterThan(try height(monthProviders), try height([]),
                             "the panel did not forward month providers: the card lost its rows")
    }

    /// A provider used early in the month but idle across the whole bar window still has its row
    /// on that early day. Its window series sums to zero, which a total-based filter would drop.
    func testProviderIdleInTheWindowKeepsItsRowOnAnEarlierDay() throws {
        let early = usage("2026-08-03", 400)
        let alphaMonth = [usage("2026-08-03", 100), usage("2026-08-20", 500)]
        let betaMonth = [usage("2026-08-03", 300), usage("2026-08-20", 0)]
        let monthProviders = [
            DailyTrendStack.ProviderSeries(id: "a", name: "Alpha", days: alphaMonth, reportsCost: false),
            DailyTrendStack.ProviderSeries(id: "b", name: "Beta", days: betaMonth, reportsCost: false),
        ]
        let windowProviders = [
            DailyTrendStack.ProviderSeries(id: "a", name: "Alpha", days: [alphaMonth[1]], reportsCost: false),
            DailyTrendStack.ProviderSeries(id: "b", name: "Beta", days: [betaMonth[1]], reportsCost: false),
        ]
        let detail = try XCTUnwrap(DayDetail.make(day: "2026-08-03", series: [usage("2026-08-20", 500)],
                                                  monthSeries: [early, usage("2026-08-20", 500)],
                                                  providers: windowProviders, monthProviders: monthProviders,
                                                  history: UsageLedger(), showsCost: false, l: L(.en)))
        XCTAssertEqual(detail.providers.map(\.name), ["Beta", "Alpha"],
                       "the provider idle in the window lost its row; rows follow that day's usage")
    }

    /// Earlier months exist only as daily totals in the ledger; the record says so instead of
    /// showing zeros. A day the app was not recording has no record at all.
    func testLedgerDayIsMarkedTotalsOnlyAndUnrecordedDayHasNone() throws {
        let history = ledger(months: ["2026-07"])
        let july = try XCTUnwrap(history.tokensByDay.keys.sorted().first)
        let detail = try XCTUnwrap(DayDetail.make(day: july, series: [], monthSeries: [], providers: [],
                                                  history: history, showsCost: true, l: L(.ko)))
        XCTAssertTrue(detail.totalsOnly)
        XCTAssertNil(detail.cost)
        XCTAssertEqual(detail.tokenTypes, [])
        XCTAssertEqual(detail.tokens, TokenFormatter.compact(history.tokens(on: july)))
        XCTAssertNil(DayDetail.make(day: "2026-01-01", series: [], monthSeries: [], providers: [],
                                    history: history, showsCost: true, l: L(.ko)))
    }

    /// The panel draws the selected day's card under the chart, and nothing extra without one.
    @MainActor
    func testPanelShowsTheSelectedDaysRecordUnderTheChart() throws {
        let total = series(through: "2026-08-24")
        func panel(_ day: String?) throws -> CGImage {
            let view = ActivityPanel(visualization: .monthlyBars, series: total, showsCost: false,
                                     today: "2026-08-24", l: L(.en), selectedDay: .constant(day),
                                     onSelect: { _ in })
            let renderer = ImageRenderer(content: view.frame(width: PopoverMetrics.contentWidth))
            return try XCTUnwrap(renderer.cgImage)
        }
        let closed = try panel(nil)
        let open = try panel("2026-08-20")
        XCTAssertGreaterThan(open.height, closed.height, "the selected day's card is missing")
        XCTAssertEqual(try panel("2026-01-01").height, closed.height, "an unrecorded day must not open a card")
    }

    /// A 21-day window over a week of data draws zero-filled bars for days nobody recorded. Clicking
    /// one opens no card, so it must not mark the bar either — the highlight follows the card.
    @MainActor
    func testClickingAnUnrecordedBarMarksNothing() throws {
        let week = Array(series(through: "2026-08-24").suffix(7))
        func panel(_ day: String?) throws -> Data {
            try pixels(ActivityPanel(visualization: .monthlyBars, series: week, showsCost: false,
                                     window: .constant(.d21), today: "2026-08-24", l: L(.en),
                                     selectedDay: .constant(day), onSelect: { _ in }))
        }
        let recorded = try panel("2026-08-20")
        XCTAssertNotEqual(recorded, try panel(nil), "a recorded day must be marked, or this test proves nothing")
        XCTAssertEqual(try panel("2026-08-06"), try panel(nil), "a zero-filled, unrecorded bar was marked")
    }

    /// Every kind of card must fit the popover width in every language: long token-type labels
    /// (es/de) wrap, provider rows with swatches and a cost column fit, and the totals-only note wraps.
    @MainActor
    func testDayCardFitsThePopoverInEveryLanguage() throws {
        let day = DailyUsage(date: "2026-08-20", inputTokens: 2_600_000, outputTokens: 390_000,
                             cacheCreationTokens: 780_000, cacheReadTokens: 4_000_000, totalTokens: 7_770_000,
                             totalCost: 7.86, costCoverage: CostCoverage(estimated: true, unknown: true))
        let providers = [
            DailyTrendStack.ProviderSeries(id: "claude_code", name: "Claude Code", days: [day], reportsCost: true),
            DailyTrendStack.ProviderSeries(id: "antigravity", name: "Antigravity", days: [day], reportsCost: true),
        ]
        let history = ledger(months: ["2026-07"])
        let july = try XCTUnwrap(history.tokensByDay.keys.sorted().first)
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let full = try XCTUnwrap(DayDetail.make(day: day.date, series: [day], monthSeries: [day],
                                                    providers: providers, history: UsageLedger(),
                                                    showsCost: true, l: l))
            XCTAssertEqual(full.providers.count, 2)
            let totalsOnly = try XCTUnwrap(DayDetail.make(day: july, series: [], monthSeries: [], providers: [],
                                                          history: history, showsCost: true, l: l))
            XCTAssertTrue(totalsOnly.totalsOnly)
            for detail in [full, totalsOnly] {
                let card = DayDetailCard(detail: detail, providerOrder: ["claude_code", "antigravity"], l: l, onClose: {})
                let size = NSHostingController(rootView: card)
                    .sizeThatFits(in: CGSize(width: PopoverMetrics.contentWidth, height: 1_000))
                XCTAssertLessThanOrEqual(size.width, PopoverMetrics.contentWidth,
                                         "\(lang.rawValue) card (totalsOnly=\(detail.totalsOnly)) is wider than the popover")
                XCTAssertGreaterThan(size.height, 0)
            }
        }
    }

    /// A recorded day with no usage (an empty bar in the window) opens a plain zero record: no
    /// token-type line of zeros, no provider rows, and not the "only a total" note.
    func testZeroUsageDayOpensAPlainZeroRecord() throws {
        let empty = usage("2026-08-20", 0)
        let detail = try XCTUnwrap(DayDetail.make(day: empty.date, series: [empty], monthSeries: [empty],
                                                  providers: [], history: UsageLedger(), showsCost: false, l: L(.en)))
        XCTAssertEqual(detail.tokens, TokenFormatter.compact(0))
        XCTAssertEqual(detail.tokenTypes, [])
        XCTAssertEqual(detail.providers, [])
        XCTAssertFalse(detail.totalsOnly)
    }

    /// Opening the popover again starts without a day card, like the rest of the screen state.
    @MainActor
    func testReopeningThePopoverDropsTheSelectedDay() {
        let nav = PopoverNavigation()
        nav.selectedActivityDay = "2026-08-20"
        nav.reset()
        XCTAssertNil(nav.selectedActivityDay)
    }

    @MainActor
    private func pixels<V: View>(_ view: V) throws -> Data {
        let renderer = ImageRenderer(content: view.frame(width: PopoverMetrics.contentWidth))
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        return try XCTUnwrap(image.dataProvider?.data as Data?)
    }
}
