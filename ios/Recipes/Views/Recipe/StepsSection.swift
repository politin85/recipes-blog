import SwiftUI

struct StepsSection: View {
    let model: RecipeModel
    let recipe: Recipe

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("הוראות הכנה")
                    .font(.display(24))
                    .foregroundStyle(Theme.ink)
                if !recipe.steps.isEmpty {
                    Text("\(model.doneCount) מתוך \(recipe.steps.count) בוצעו")
                        .font(.rubik(13.6, .medium))
                        .foregroundStyle(Theme.inkMuted)
                        .contentTransition(.numericText())
                }
            }
            .padding(.bottom, 12)

            FlowLayout(spacing: 8) {
                Button(model.anyOpen ? "סגור את כל הצעדים" : "פתח את כל הצעדים") {
                    withAnimation(.easeInOut(duration: 0.3)) { model.toggleAllSteps() }
                }
                .buttonStyle(PillButtonStyle())

                Button("👨‍🍳 מצב בישול צעד-אחר-צעד") { model.openCookMode() }
                    .buttonStyle(PillButtonStyle(horizontalPadding: 20))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)

            VStack(spacing: 16) {
                ForEach(recipe.steps) { step in
                    StepCard(model: model, step: step)
                        .id("step-\(step.id)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StepCard: View {
    @Environment(AppModel.self) private var app
    let model: RecipeModel
    let step: RecipeStep

    private var isOpen: Bool { model.isOpen(step) }
    private var isDone: Bool { model.isDone(step) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isOpen { content.transition(.opacity.combined(with: .move(edge: .top))) }
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLg))
        .shadowSm()
    }

    private var header: some View {
        HStack(spacing: 16) {
            Text("\(step.stepOrder)")
                .font(.rubik(14, .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(isDone ? Theme.olive : Theme.terracotta, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow)
                    .font(.rubik(12, .semibold))
                    .foregroundStyle(isDone ? Theme.olive : Theme.inkMuted)
                Text(step.displayTitle)
                    .font(.display(17))
                    .foregroundStyle(isDone ? Theme.inkMuted : Theme.ink)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.left")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.inkMuted)
                .rotationEffect(.degrees(isOpen ? -90 : 0))
                .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(duration: 0.35)) { model.toggleOpen(step) }
        }
        .accessibilityAddTraits(.isButton)
    }

    private var eyebrow: String {
        var text = "שלב \(step.stepOrder)"
        let mins = model.stepMinutes(step)
        if mins > 0 { text += " · " + Amount.duration(mins) }
        if isDone { text += " · ✓ בוצע" }
        return text
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step.imageUrl != nil {
                RemoteImage(urlString: step.imageUrl, width: 1000) { Theme.sand }
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    .padding(.bottom, 14)
            }

            StepTextView(runs: model.runs(for: step))

            if let timers = model.timers {
                ForEach(model.timerList(for: step)) { t in
                    TimerBlock(timers: timers, timer: t)
                }
            }

            footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        let clip = model.speech(for: step)
        return FlowLayout(spacing: 12) {
            Button(SpeechLabel.step(clip.state)) {
                clip.toggle(text: model.stepSpeechText(step), voice: app.narrationVoice, failureResetDelay: .seconds(2))
            }
            .buttonStyle(PillButtonStyle(fill: .clear, foreground: Theme.inkMuted, fontSize: 12.8, verticalPadding: 6))
            .disabled(clip.state == .failed)

            Button(isDone ? "✓ בוצע" : "✓ סמן כבוצע") {
                withAnimation(.spring(duration: 0.35)) { model.toggleDone(step) }
            }
            .buttonStyle(PillButtonStyle(
                fill: isDone ? Theme.olive : .clear,
                border: isDone ? Theme.olive : Theme.sandDark,
                foreground: isDone ? .white : Theme.inkMuted,
                fontSize: 12.8,
                verticalPadding: 6
            ))
            .sensoryFeedback(.success, trigger: isDone) { _, new in new }
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(Theme.sand).frame(height: 1) }
        .padding(.top, 16)
    }
}

enum SpeechLabel {
    static func step(_ state: SpeechClip.State) -> String {
        switch state {
        case .idle: "🔊 הקרא שלב"
        case .playing: "⏸ השהה"
        case .paused: "▶ המשך"
        case .failed: "⚠️ שגיאה"
        }
    }
}

/// Step text with ingredient names in bold ink and their scaled amounts in muted regular weight.
struct StepTextView: View {
    let runs: [StepText.Run]
    var size: CGFloat = 15.2
    var lineSpacing: CGFloat = 9

    private var attributed: AttributedString {
        var out = AttributedString()
        for run in runs {
            var part = AttributedString(run.text)
            switch run.style {
            case .plain:
                part.font = .rubik(size)
                part.foregroundColor = size > 18 ? Theme.ink : Theme.inkLight
            case .strong:
                part.font = .rubik(size, .semibold)
                part.foregroundColor = Theme.ink
            case .muted:
                // The scaled amount after an ingredient name, in terracotta like the web.
                part.font = .rubik(size * 0.94, .medium)
                part.foregroundColor = Theme.terracotta
            }
            out.append(part)
        }
        return out
    }

    var body: some View {
        Text(attributed)
            .lineSpacing(lineSpacing)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }
}

struct TimerBlock: View {
    @Environment(AppModel.self) private var app
    let timers: StepTimers
    let timer: RecipeModel.StepTimer
    var large = false

    private var id: String { timer.id }
    private var total: Int { timer.total }
    private var label: String { timer.label }

    var body: some View {
        let entry = timers.entry(id, total: total)
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let remaining = entry.remaining(at: context.date)
            VStack(alignment: .leading, spacing: 12) {
                FlowLayout(spacing: 12) {
                    if !label.isEmpty {
                        Text(label).font(.rubik(12.8)).foregroundStyle(Theme.inkMuted)
                    }
                    Text(StepTimers.format(Int(remaining.rounded(.up))))
                        .font(.rubik(large ? 32 : 24, .semibold).monospacedDigit())
                        .foregroundStyle(entry.done ? Color(hex: 0x888888) : (entry.running ? Theme.olive : Theme.terracotta))
                        .frame(minWidth: 72, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)

                    Button(buttonTitle(entry)) {
                        timers.toggle(id, total: total, label: timer.name, sound: app.timerSound, stepID: timer.stepID, next: timer.next)
                    }
                    .buttonStyle(PillButtonStyle(
                        fill: entry.running ? Theme.terracotta : .clear,
                        border: Theme.terracotta,
                        foreground: entry.running ? .white : Theme.terracotta,
                        fontSize: large ? 15.5 : 13.6,
                        horizontalPadding: large ? 24 : 20,
                        verticalPadding: large ? 12 : 9
                    ))
                    .disabled(entry.done)

                    if entry.started || entry.done {
                        Button("↺") { timers.reset(id, total: total) }
                            .buttonStyle(PillButtonStyle(fill: .clear, border: Theme.inkMuted, foreground: Theme.inkMuted, fontSize: 13.6, horizontalPadding: 20, verticalPadding: large ? 12 : 9))
                            .accessibilityLabel("איפוס טיימר")
                    }
                }

                GeometryReader { geo in
                    Capsule().fill(Theme.sand)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Theme.terracotta)
                                .frame(width: geo.size.width * (total > 0 ? remaining / Double(total) : 0))
                        }
                }
                .frame(height: 4)
            }
        }
        .padding(.top, 16)
    }

    private func buttonTitle(_ entry: StepTimers.Entry) -> String {
        if entry.done { return "✓ הסתיים" }
        if entry.running { return "⏸ עצור" }
        return entry.started ? "▶ המשך" : "▶ הפעל טיימר"
    }
}
