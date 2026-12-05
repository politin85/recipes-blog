import SwiftUI

/// Owns every recipe's timers for the whole app, so they keep running (and stay visible as
/// floating bubbles) after leaving the recipe page.
@MainActor
@Observable
final class TimerHub {
    static let shared = TimerHub()

    struct Bubble: Identifiable, Equatable {
        /// "<recipeID>:<timerID>"
        let id: String
        let recipeID: Int
        let timerID: String
        let name: String
        let stepID: Int?
    }

    struct Alert: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let recipeID: Int
        let stepID: Int?
    }

    private(set) var byRecipe: [Int: StepTimers] = [:]
    /// A finished-timer message shown over any screen when its recipe page isn't open.
    var alert: Alert?
    /// Where each bubble was dragged to (top-left based points), remembered between launches.
    private(set) var positions: [String: CGPoint] = [:]

    /// Recipe pages currently on screen get the "timer finished" event themselves.
    private var visiblePages: [Int: (String) -> Void] = [:]
    private var restored = false

    private init() {
        if let raw = UserDefaults.standard.dictionary(forKey: "timerBubblePositions.v2") as? [String: [Double]] {
            positions = raw.compactMapValues { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
        }
    }

    /// The timers of one recipe (created and restored on first use).
    func timers(recipeID: Int, title: String) -> StepTimers {
        if let t = byRecipe[recipeID] { return t }
        let t = StepTimers(recipeID: recipeID, recipeTitle: title)
        t.onFinished = { [weak self] id in self?.finished(recipeID: recipeID, timerID: id) }
        t.restore()
        byRecipe[recipeID] = t
        return t
    }

    /// On launch: bring back every recipe that has saved timers.
    func restoreAll() {
        guard !restored else { return }
        restored = true
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("recipeTimers.") {
            guard let id = Int(key.dropFirst("recipeTimers.".count)) else { continue }
            let title = defaults.string(forKey: "recipeTimersTitle.\(id)") ?? "מתכון"
            let t = timers(recipeID: id, title: title)
            if let missed = t.takeMissed().first, let e = t.entries[missed] {
                alert = Alert(text: "⏰ \(e.name ?? title) הסתיים בזמן שלא היית כאן", recipeID: id, stepID: e.stepID)
            }
        }
    }

    func pageAppeared(recipeID: Int, onFinished: @escaping (String) -> Void) { visiblePages[recipeID] = onFinished }
    func pageDisappeared(recipeID: Int) { visiblePages[recipeID] = nil }

    private func finished(recipeID: Int, timerID: String) {
        if let handler = visiblePages[recipeID] { handler(timerID); return }
        guard let t = byRecipe[recipeID], let e = t.entries[timerID] else { return }
        alert = Alert(text: "⏰ \(e.name ?? t.recipeTitle) הסתיים", recipeID: recipeID, stepID: e.stepID)
    }

    /// Every running, paused or just-finished timer across all recipes.
    var bubbles: [Bubble] {
        byRecipe.keys.sorted().flatMap { rid -> [Bubble] in
            guard let t = byRecipe[rid] else { return [] }
            return t.activeIDs.compactMap { tid in
                guard let e = t.entries[tid] else { return nil }
                return Bubble(id: "\(rid):\(tid)", recipeID: rid, timerID: tid,
                              name: e.name ?? t.recipeTitle, stepID: e.stepID)
            }
        }
    }

    func entry(_ bubble: Bubble) -> StepTimers.Entry? { byRecipe[bubble.recipeID]?.entries[bubble.timerID] }

    func dismiss(_ bubble: Bubble) { byRecipe[bubble.recipeID]?.dismiss(bubble.timerID) }

    func setPosition(_ p: CGPoint?, for id: String) {
        positions[id] = p
        UserDefaults.standard.set(positions.mapValues { [$0.x, $0.y] }, forKey: "timerBubblePositions.v2")
    }
}
