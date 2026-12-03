import SwiftUI

/// Sticky bottom bar: "מצב בישול" + share.
struct StickyCookBar: View {
    let model: RecipeModel

    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.openCookMode()
            } label: {
                Text("👨‍🍳 מצב בישול")
                    .font(.rubik(16, .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: 360, minHeight: 50)
                    .background(Theme.terracotta, in: Capsule())
            }
            .buttonStyle(.plain)

            ShareLink(item: model.shareURL, message: Text(model.shareText)) {
                Text("↗ שתף")
                    .font(.rubik(15))
                    .foregroundStyle(Theme.inkLight)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 50)
                    .background(.white, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.sandDark, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Rectangle().fill(Theme.sandDark).frame(height: 1) }
    }
}

/// Floating round timers that stay visible while scrolling; tap to jump to the step.
struct TimerBubbles: View {
    let model: RecipeModel

    var body: some View {
        if let timers = model.timers, !timers.activeIDs.isEmpty {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                VStack(spacing: 10) {
                    ForEach(timers.activeIDs, id: \.self) { id in
                        if let t = model.timer(withID: id) {
                            bubble(timers.entry(id, total: t.total), timer: t, now: context.date, timers: timers)
                        }
                    }
                }
            }
            .transition(.scale.combined(with: .opacity))
        }
    }

    private func bubble(_ e: StepTimers.Entry, timer: RecipeModel.StepTimer, now: Date, timers: StepTimers) -> some View {
        let remaining = e.remaining(at: now)
        let frac = timer.total > 0 ? remaining / Double(timer.total) : 0
        return Button {
            if e.done { timers.dismiss(timer.id); model.perform(.finishStep(timer.stepID)) }
            else { model.focusStep(timer.stepID) }
        } label: {
            ZStack {
                Circle().fill(e.done ? AnyShapeStyle(Theme.olive) : AnyShapeStyle(.regularMaterial))
                if !e.done {
                    Circle().stroke(Theme.sand, lineWidth: 4).padding(4)
                    Circle().trim(from: 0, to: frac)
                        .stroke(e.running ? Theme.terracotta : Theme.inkMuted, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(4)
                }
                Text(e.done ? "✓" : StepTimers.format(Int(remaining.rounded(.up))))
                    .font(.rubik(e.done ? 20 : 11.5, .semibold).monospacedDigit())
                    .foregroundStyle(e.done ? .white : Theme.ink)
                    .minimumScaleFactor(0.7)
                    .padding(8)
            }
            .frame(width: 64, height: 64)
            .shadowMd()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("טיימר \(timer.name)")
    }
}

struct ToastView: View {
    let model: RecipeModel

    var body: some View {
        ZStack {
            if let toast = model.toast {
                HStack(spacing: 12) {
                    Text(toast.text)
                        .font(.rubik(14.4))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                    if let label = toast.actionLabel, let action = toast.action {
                        Button(label) { withAnimation { model.perform(action) } }
                            .font(.rubik(14, .semibold))
                            .foregroundStyle(Theme.sand)
                            .underline()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14))
                .shadowLg()
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(toast.text.hasPrefix("⏰") ? 15 : 6))
                    if model.toast?.id == toast.id { withAnimation { model.toast = nil } }
                }
            }
        }
        .animation(.spring(duration: 0.3), value: model.toast)
    }
}

/// "כל הכבוד, הכנת את זה!" with confetti, after the last step.
struct FinishOverlay: View {
    let model: RecipeModel
    let title: String

    var body: some View {
        ZStack {
            Theme.ink.opacity(0.45).ignoresSafeArea()
                .onTapGesture { model.closeFinish(goToNotes: false) }
            VStack(spacing: 10) {
                Text("🍽️").font(.system(size: 52))
                Text("כל הכבוד, הכנת את זה!")
                    .font(.display(26))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Text("כל השלבים של \(title) הושלמו. בתיאבון!")
                    .font(.rubik(15.5))
                    .foregroundStyle(Theme.inkLight)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 10)
                Button {
                    model.closeFinish(goToNotes: true)
                } label: {
                    Text("📝 הוסף הערה לפעם הבאה")
                        .font(.rubik(16, .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Theme.terracotta, in: Capsule())
                }
                .buttonStyle(.plain)
                Button("סגור") { model.closeFinish(goToNotes: false) }
                    .font(.rubik(15.5))
                    .foregroundStyle(Theme.inkMuted)
                    .padding(10)
            }
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 12)
            .frame(maxWidth: 380)
            .background(.white, in: RoundedRectangle(cornerRadius: 28))
            .shadowLg()
            .padding(20)

            ConfettiView().allowsHitTesting(false).ignoresSafeArea()
        }
        .transition(.opacity)
        .sensoryFeedback(.success, trigger: true)
    }
}

struct ConfettiView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    private struct Piece { let x: Double; let delay: Double; let speed: Double; let spin: Double; let color: Color }
    private let pieces: [Piece] = {
        let colors = [Theme.terracotta, Theme.terracottaLight, Theme.olive, Theme.oliveLight, Theme.sandDark, Color(hex: 0xE8A54B)]
        return (0..<90).map { i in
            Piece(x: .random(in: 0...1), delay: .random(in: 0...0.6), speed: .random(in: 0.28...0.5),
                  spin: .random(in: 2...8), color: colors[i % colors.count])
        }
    }()

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSince(start)
                Canvas { ctx, size in
                    for p in pieces {
                        let progress = (t - p.delay) * p.speed
                        guard progress > 0, progress < 1.1 else { continue }
                        let y = progress * (size.height + 40) - 20
                        let x = p.x * size.width + sin(t * 2 + p.spin) * 20
                        var c = ctx
                        c.translateBy(x: x, y: y)
                        c.rotate(by: .radians(t * p.spin))
                        c.fill(Path(roundedRect: CGRect(x: -4, y: -7, width: 8, height: 14), cornerRadius: 2), with: .color(p.color))
                    }
                }
            }
        }
    }
}
