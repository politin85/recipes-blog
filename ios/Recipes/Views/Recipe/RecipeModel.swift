import SwiftUI

/// State of one recipe page — the globals of recipe.html (`recipe`, `ratio`, `progress`,
/// `cook`, `timers`, …) gathered in one place.
@MainActor
@Observable
final class RecipeModel {
    enum Phase { case loading, failed, loaded }

    /// What recipe.html keeps in localStorage under `recipeProgress.<id>`.
    struct Progress: Codable {
        var ratio: Double = 1
        var checked: [Int] = []
        var done: [Int] = []
        var closed: [Int] = []
        var cookIdx: Int?
    }

    struct Toast: Identifiable, Equatable {
        enum Action: Equatable { case goToStep(Int), finishStep(Int), restart }
        let id = UUID()
        var text: String
        var actionLabel: String?
        var action: Action?
    }

    struct StepTimer: Identifiable {
        let id: String
        let total: Int
        /// Shown next to the countdown ("🥄 הכנה").
        let label: String
        /// Used in alerts and the floating bubble ("לישה · הכנה").
        let name: String
        let stepID: Int
        /// The chained timer that starts when this one ends.
        var next: StepTimers.Chained? = nil
    }

    let recipeID: Int
    var phase: Phase = .loading
    private(set) var recipe: Recipe?
    private(set) var nutrition: Nutrition?
    private(set) var timers: StepTimers?

    private(set) var baseServings = 1
    private(set) var progress = Progress()

    var cookMode = false
    var cookIndex = 0
    var showFinish = false
    var toast: Toast?
    /// Set when the page should scroll somewhere (a step id, or -1 for the notes).
    var scrollRequest: (target: Int, nonce: UUID)?

    let recipeSpeech = SpeechClip()
    private var stepSpeech: [Int: SpeechClip] = [:]

    var noteDraft = ""

    init(recipeID: Int) {
        self.recipeID = recipeID
        if let data = UserDefaults.standard.data(forKey: progressKey),
           let saved = try? JSONDecoder().decode(Progress.self, from: data) {
            progress = saved
        }
    }

    private var progressKey: String { "recipeProgress.\(recipeID)" }
    private func save() {
        if let data = try? JSONEncoder().encode(progress) { UserDefaults.standard.set(data, forKey: progressKey) }
    }

    var ratio: Double { progress.ratio > 0 ? progress.ratio : 1 }
    var currentServings: Double { Double(baseServings) * ratio }
    var servingsText: String { Amount.fracNum(((currentServings * 4) + 0.5).rounded(.down) / 4) }
    var steps: [RecipeStep] { recipe?.steps ?? [] }

    func load() async {
        guard recipe == nil else { return }
        phase = .loading
        do {
            let loaded = try await API.shared.recipe(id: recipeID)
            recipe = loaded
            baseServings = max(1, loaded.servings ?? 1)
            let t = TimerHub.shared.timers(recipeID: loaded.id, title: loaded.title)
            timers = t
            phase = .loaded
            if let missed = t.takeMissed().first, let timer = timer(withID: missed) {
                toast = Toast(text: "⏰ \(timer.name) הסתיים בזמן שלא היית כאן", actionLabel: "לשלב", action: .goToStep(timer.stepID))
            } else {
                resumeIfInProgress()
            }
            Task { await StepTimers.requestPermission() }
            if let n = try? await API.shared.nutrition(recipeID: recipeID), n.calories != nil, n.calories != "0" {
                nutrition = n
            }
        } catch {
            phase = .failed
        }
    }

    private func resumeIfInProgress() {
        guard !progress.done.isEmpty, progress.done.count < steps.count,
              let next = steps.first(where: { !isDone($0) }) else { return }
        setOpen(next.id, true)
        save()
        requestScroll(to: next.id, after: .milliseconds(350))
        toast = Toast(text: "ממשיכים מאיפה שעצרת · שלב \(next.stepOrder)", actionLabel: "להתחיל מחדש", action: .restart)
    }

    func requestScroll(to target: Int, after delay: Duration = .zero) {
        Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            scrollRequest = (target, UUID())
        }
    }

    func perform(_ action: Toast.Action) {
        toast = nil
        switch action {
        case .goToStep(let id): focusStep(id)
        case .finishStep(let id):
            guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
            if cookMode {
                if !isDone(steps[i]) { markDone(steps[i], advance: false) }
                if i + 1 < steps.count { cookIndex = i + 1 }
            } else if !isDone(steps[i]) {
                markDone(steps[i], advance: true)
            } else if i + 1 < steps.count {
                focusStep(steps[i + 1].id)
            }
        case .restart: resetBake()
        }
    }

    // MARK: Servings (ratio against the original recipe, like the web)

    func setRatio(_ r: Double) {
        let base = Double(baseServings)
        progress.ratio = min(96 / base, max(0.5 / base, r))
        save()
        stopAllSpeech()
    }

    /// −/+: + from below 1 goes to 1, otherwise floor + 1; − from 1 or less goes to ½, otherwise ceil − 1.
    func stepServings(_ dir: Int) {
        var s = currentServings
        if dir > 0 { s = s < 1 ? 1 : (s + 1e-9).rounded(.down) + 1 }
        else { s = s <= 1 ? 0.5 : (s - 1e-9).rounded(.up) - 1 }
        setRatio(s / Double(baseServings))
    }

    func isRatio(_ r: Double) -> Bool { abs(ratio - r) < 1e-6 }

    // MARK: Ingredients

    func isChecked(_ index: Int) -> Bool { progress.checked.contains(index) }

    func toggleIngredient(_ index: Int) {
        if let i = progress.checked.firstIndex(of: index) { progress.checked.remove(at: i) } else { progress.checked.append(index) }
        save()
    }

    var allChecked: Bool { let n = recipe?.ingredients.count ?? 0; return n > 0 && progress.checked.count >= n }

    func toggleAllIngredients() {
        let n = recipe?.ingredients.count ?? 0
        progress.checked = allChecked ? [] : Array(0..<n)
        save()
    }

    /// Baker's percentages: only for baking recipes with at least 100 g of flour (matched by name).
    var bakersBase: Double {
        guard let recipe, recipe.category == "אפייה" || recipe.tags.contains("לחם") else { return 0 }
        let total = recipe.ingredients.reduce(0.0) { sum, ing in
            let name = ing.label
            let all = name + " " + (ing.note ?? "")
            guard name.contains("קמח") || name.contains("סולת"),
                  !["קימוח", "לאבק", "לפיזור"].contains(where: all.contains),
                  Amount.isWeightOrBig(ing.unit), let a = ing.amount, !a.isEmpty else { return sum }
            return sum + grams(ing)
        }
        return total >= 100 ? total : 0
    }

    private func grams(_ ing: RecipeIngredient) -> Double {
        let a = Amount.parseFloat(ing.amount ?? "")
        guard !a.isNaN else { return 0 }
        return Amount.isBig(ing.unit) ? a * 1000 : a
    }

    func bakersPercent(_ ing: RecipeIngredient, base: Double) -> String {
        guard base > 0, let a = ing.amount, !a.isEmpty, Amount.isWeightOrBig(ing.unit) else { return "" }
        let p = grams(ing) / base * 100
        let rounded = p < 1 ? (p * 10 + 0.5).rounded(.down) / 10 : (p + 0.5).rounded(.down)
        return (rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)) + "%"
    }

    // MARK: Step text

    func runs(for step: RecipeStep) -> [StepText.Run] {
        guard let recipe else { return [] }
        return StepText.runs(fromHTML: StepText.highlightHTML(StepText.clean(step.text), ingredients: recipe.ingredients, ratio: ratio))
    }

    /// Plain text of a step with its scaled amounts, for narration.
    func speechText(for step: RecipeStep) -> String {
        runs(for: step).map(\.text).joined()
    }

    // MARK: Timers

    func timerList(for step: RecipeStep) -> [StepTimer] {
        var list: [StepTimer] = []
        let title = step.displayTitle
        if !step.timerChain.isEmpty {
            let chain = step.timerChain
            func name(_ c: RecipeStep.ChainedTimer) -> String {
                let label = c.label ?? ""
                return label.isEmpty ? title : "\(title) · \(label)"
            }
            return chain.enumerated().map { k, c in
                let next = k + 1 < chain.count
                    ? StepTimers.Chained(id: "\(step.id)-c\(k + 1)", total: chain[k + 1].seconds, name: name(chain[k + 1]))
                    : nil
                return StepTimer(id: "\(step.id)-c\(k)", total: c.seconds, label: c.label ?? "",
                                 name: name(c), stepID: step.id, next: next)
            }
        }
        if step.hasPrepTimer { list.append(.init(id: "\(step.id)-prep", total: step.prepMinutes * 60, label: "🥄 הכנה", name: "\(title) · הכנה", stepID: step.id)) }
        if step.hasCookTimer { list.append(.init(id: "\(step.id)-cook", total: step.cookMinutes * 60, label: "🔥 בישול/אפייה", name: "\(title) · בישול/אפייה", stepID: step.id)) }
        if step.hasPlainTimer { list.append(.init(id: "\(step.id)", total: step.timerSeconds, label: "", name: title, stepID: step.id)) }
        return list
    }

    func stepMinutes(_ step: RecipeStep) -> Int {
        Int((Double(timerList(for: step).reduce(0) { $0 + $1.total }) / 60 + 0.5).rounded(.down))
    }

    func timer(withID id: String) -> StepTimer? {
        for step in steps { if let t = timerList(for: step).first(where: { $0.id == id }) { return t } }
        return nil
    }

    /// A timer ended in the app: if the step still has a timer waiting → back to the step,
    /// otherwise offer the next step.
    func timerFinished(_ id: String) {
        guard let timer = timer(withID: id), let i = steps.firstIndex(where: { $0.id == timer.stepID }) else { return }
        let pendingHere = timerList(for: steps[i]).contains { $0.id != id && !(timers?.entry($0.id, total: $0.total).done ?? false) }
        if pendingHere || i + 1 >= steps.count {
            toast = Toast(text: "⏰ \(timer.name) הסתיים", actionLabel: "לשלב", action: .goToStep(timer.stepID))
        } else {
            let next = steps[i + 1]
            toast = Toast(text: "⏰ \(timer.name) הסתיים", actionLabel: "לשלב הבא: \(next.displayTitle)", action: .finishStep(steps[i].id))
        }
    }

    // MARK: Steps

    func isDone(_ step: RecipeStep) -> Bool { progress.done.contains(step.id) }
    func isOpen(_ step: RecipeStep) -> Bool { !progress.closed.contains(step.id) }
    var doneCount: Int { steps.filter(isDone).count }
    var anyOpen: Bool { steps.contains(where: isOpen) }

    private func setOpen(_ id: Int, _ open: Bool) {
        progress.closed.removeAll { $0 == id }
        if !open { progress.closed.append(id) }
    }

    func toggleOpen(_ step: RecipeStep) {
        setOpen(step.id, !isOpen(step))
        save()
    }

    /// Collapse all closes every step (including the first); expand all opens them all.
    func toggleAllSteps() {
        progress.closed = anyOpen ? steps.map(\.id) : []
        save()
    }

    func focusStep(_ id: Int) {
        if cookMode, let i = steps.firstIndex(where: { $0.id == id }) { cookIndex = i; return }
        setOpen(id, true)
        save()
        requestScroll(to: id)
    }

    /// Ticks the ingredient-list rows that a step's text mentions.
    private func markIngredientsDone(for step: RecipeStep) {
        guard let recipe else { return }
        for (index, ingredient) in recipe.ingredients.enumerated()
        where StepText.mentions(ingredient, in: step.text) && !progress.checked.contains(index) {
            progress.checked.append(index)
        }
    }

    /// Marks a step done. `advance`: collapse it, open the next undone step and scroll there.
    /// The last step finishes the recipe.
    func markDone(_ step: RecipeStep, advance: Bool) {
        guard let i = steps.firstIndex(where: { $0.id == step.id }) else { return }
        if !isDone(step) { progress.done.append(step.id) }
        markIngredientsDone(for: step)
        if advance {
            setOpen(step.id, false)
            if let next = steps[(i + 1)...].first(where: { !isDone($0) }) ?? (i + 1 < steps.count ? steps[i + 1] : nil) {
                setOpen(next.id, true)
                requestScroll(to: next.id, after: .milliseconds(320))
            }
        }
        save()
        if i == steps.count - 1 { finish() }
    }

    func toggleDone(_ step: RecipeStep) {
        if isDone(step) {
            progress.done.removeAll { $0 == step.id }
            save()
        } else {
            markDone(step, advance: true)
        }
    }

    private func finish() {
        var cooked = (UserDefaults.standard.array(forKey: "recipesCooked") as? [Int]) ?? []
        if !cooked.contains(recipeID) { cooked.append(recipeID); UserDefaults.standard.set(cooked, forKey: "recipesCooked") }
        stopAllSpeech()
        if cookMode {
            cookMode = false
            Task { try? await Task.sleep(for: .milliseconds(450)); showFinish = true }
        } else {
            Task { try? await Task.sleep(for: .milliseconds(450)); showFinish = true }
        }
    }

    func closeFinish(goToNotes: Bool) {
        showFinish = false
        resetBake()
        if goToNotes { requestScroll(to: -1, after: .milliseconds(200)) }
    }

    /// Clears ticks, done steps, open cards, cook position and timers; keeps servings.
    func resetBake() {
        progress = Progress(ratio: ratio)
        save()
        timers?.resetAll()
    }

    // MARK: Cook mode (full screen)

    func openCookMode() {
        guard !steps.isEmpty else { return }
        let firstUndone = steps.firstIndex { !isDone($0) } ?? 0
        if let saved = progress.cookIdx, steps.indices.contains(saved), !isDone(steps[saved]) {
            cookIndex = saved
        } else {
            cookIndex = firstUndone
        }
        stopAllSpeech()
        cookMode = true
    }

    func closeCookMode() {
        cookMode = false
        stopAllSpeech()
        if steps.indices.contains(cookIndex), !isDone(steps[cookIndex]) { focusStep(steps[cookIndex].id) }
    }

    func cookIndexChanged() {
        progress.cookIdx = cookIndex
        save()
        stopAllSpeech()
    }

    func cookNext() {
        guard steps.indices.contains(cookIndex) else { return }
        let isLast = cookIndex == steps.count - 1
        markDone(steps[cookIndex], advance: false)
        if !isLast { cookIndex += 1 }
    }

    func cookPrev() { if cookIndex > 0 { cookIndex -= 1 } }

    // MARK: Speech

    func speech(for step: RecipeStep) -> SpeechClip {
        if let clip = stepSpeech[step.id] { return clip }
        let clip = SpeechClip()
        stepSpeech[step.id] = clip
        return clip
    }

    func stepSpeechText(_ step: RecipeStep) -> String {
        var text = ""
        if let title = step.title, !title.isEmpty { text = title + ". " }
        return text + speechText(for: step)
    }

    /// `buildTTSText()` — with the scaled amounts.
    var fullSpeechText: String {
        guard let recipe else { return "" }
        var lines = ["מתכון: \(recipe.title)."]
        if let description = recipe.description, !description.isEmpty { lines.append(description) }
        lines.append("מרכיבים, ל-\(servingsText) מנות:")
        for ing in recipe.ingredients {
            var line = ing.label
            let amt = Amount.scaled(ing, ratio: ratio)
            if !amt.isEmpty { line += ", " + amt }
            if let unit = ing.unit, !unit.isEmpty { line += " " + unit }
            lines.append(line + ".")
        }
        lines.append("הוראות הכנה:")
        for (i, step) in recipe.steps.enumerated() {
            var line = "שלב \(i + 1)"
            if let title = step.title, !title.isEmpty { line += ", " + title }
            lines.append(line + ". " + speechText(for: step))
        }
        return lines.joined(separator: " ")
    }

    func stopAllSpeech() {
        recipeSpeech.stop()
        stepSpeech.values.forEach { $0.stop() }
    }

    // MARK: Share

    var shareURL: URL { URL(string: "https://politin85.github.io/recipes-blog/recipe.html?id=\(recipeID)")! }
    var shareText: String {
        guard let recipe else { return "" }
        return [recipe.title, recipe.description ?? "", "— מתכונים מחושבים"].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Notes

    func addNote() async {
        let text = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let note = try? await API.shared.addNote(recipeID: recipeID, text: text) else { return }
        recipe?.notes.insert(note, at: 0)
        noteDraft = ""
    }

    func deleteNote(_ note: RecipeNote) async {
        guard (try? await API.shared.deleteNote(recipeID: recipeID, noteID: note.id)) != nil else { return }
        recipe?.notes.removeAll { $0.id == note.id }
    }
}
