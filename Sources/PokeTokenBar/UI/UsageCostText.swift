import SwiftUI

@MainActor
struct UsageCostText: View {
    let cost: UsageCost
    let l: L

    var body: some View {
        Text(cost.text(l))
            // Only the "+" needs explaining; complete amounts stay plain (upstream #293).
            .help(cost.isPartial ? cost.explanation(l) : "")
    }
}
