import SwiftUI

/// Every running timer as its own round, draggable bubble over every screen.
/// Tap → the recipe on that step. Long-press a finished one → dismiss.
struct GlobalTimerBubbles: View {
    @Environment(AppModel.self) private var app
    private var hub: TimerHub { TimerHub.shared }

    static let size: CGFloat = 64

    var body: some View {
        GeometryReader { geo in
            let bubbles = hub.bubbles
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(Array(bubbles.enumerated()), id: \.element.id) { index, bubble in
                    DraggableBubble(bubble: bubble,
                                    defaultCenter: defaultCenter(index: index, in: geo.size),
                                    area: geo.size) {
                        app.goToTimerStep(recipeID: bubble.recipeID, stepID: bubble.stepID)
                    }
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        // Screen coordinates, not mirrored for Hebrew: the bubble follows the finger.
        .environment(\.layoutDirection, .leftToRight)
        .animation(.spring(duration: 0.3), value: hub.bubbles.map(\.id))
    }

    /// Stacked up the left edge above the bottom bar, one per timer, so they never overlap.
    private func defaultCenter(index: Int, in size: CGSize) -> CGPoint {
        let s = Self.size + 12
        let perColumn = max(1, Int((size.height - 240) / s))
        let col = index / perColumn, row = index % perColumn
        return CGPoint(x: size.width - 14 - Self.size / 2 - CGFloat(col) * s,
                       y: size.height - 110 - Self.size / 2 - CGFloat(row) * s)
    }
}

private struct DraggableBubble: View {
    let bubble: TimerHub.Bubble
    let defaultCenter: CGPoint
    let area: CGSize
    let onTap: () -> Void
    @State private var drag: CGSize = .zero

    private var hub: TimerHub { TimerHub.shared }

    private var center: CGPoint {
        let saved = hub.positions[bubble.id] ?? defaultCenter
        return clamp(CGPoint(x: saved.x + drag.width, y: saved.y + drag.height))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let e = hub.entry(bubble)
            let remaining = e?.remaining(at: context.date) ?? 0
            let total = Double(max(e?.total ?? 1, 1))
            let done = e?.done ?? false
            let running = e?.running ?? false

            ZStack {
                Circle().fill(done ? Theme.olive : Theme.ink)
                Circle()
                    .trim(from: 0, to: done ? 1 : remaining / total)
                    .stroke(done ? Color.white.opacity(0.9) : Theme.terracottaLight,
                            style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(4)
                VStack(spacing: 0) {
                    Text(done ? "✓" : StepTimers.format(Int(remaining.rounded(.up))))
                        .font(.system(size: done ? 20 : 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.6)
                    if !running && !done {
                        Image(systemName: "pause.fill").font(.system(size: 9)).foregroundStyle(.white.opacity(0.8))
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(width: GlobalTimerBubbles.size, height: GlobalTimerBubbles.size)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            .overlay(alignment: .top) {
                Text(bubble.name)
                    .environment(\.layoutDirection, .rightToLeft)
                    .font(.rubik(10.5, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.white, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.sandDark, lineWidth: 1))
                    .fixedSize()
                    .frame(width: 120)
                    .offset(y: -14)
            }
            .scaleEffect(drag == .zero ? 1 : 1.08)
        }
        .contentShape(Circle())
        .position(center)
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { drag = $0.translation }
                .onEnded { v in
                    let base = hub.positions[bubble.id] ?? defaultCenter
                    hub.setPosition(clamp(CGPoint(x: base.x + v.translation.width, y: base.y + v.translation.height)),
                                    for: bubble.id)
                    drag = .zero
                }
        )
        .simultaneousGesture(TapGesture().onEnded { onTap() })
        .contextMenu {
            Button("פתח את השלב", systemImage: "arrow.up.forward") { onTap() }
            if hub.entry(bubble)?.done == true {
                Button("הסר", systemImage: "xmark", role: .destructive) { hub.dismiss(bubble) }
            }
            Button("החזר למקום", systemImage: "arrow.uturn.backward") { hub.setPosition(nil, for: bubble.id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("טיימר \(bubble.name)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
        .accessibilityIdentifier("timerBubble")
    }

    private func clamp(_ p: CGPoint) -> CGPoint {
        let r = GlobalTimerBubbles.size / 2 + 6
        return CGPoint(x: min(max(p.x, r), area.width - r), y: min(max(p.y, r + 16), area.height - r))
    }
}

/// "⏰ … הסתיים" over any screen when the recipe page isn't open, with a jump to the step.
struct GlobalTimerAlert: View {
    @Environment(AppModel.self) private var app
    private var hub: TimerHub { TimerHub.shared }

    var body: some View {
        ZStack {
            if let alert = hub.alert {
                HStack(spacing: 12) {
                    Text(alert.text)
                        .font(.rubik(14.4))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                    Button("לשלב") {
                        hub.alert = nil
                        app.goToTimerStep(recipeID: alert.recipeID, stepID: alert.stepID)
                    }
                    .font(.rubik(14, .semibold))
                    .foregroundStyle(Theme.sand)
                    .underline()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14))
                .shadowLg()
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: alert.id) {
                    try? await Task.sleep(for: .seconds(15))
                    if hub.alert?.id == alert.id { withAnimation { hub.alert = nil } }
                }
            }
        }
        .animation(.spring(duration: 0.3), value: hub.alert)
    }
}
