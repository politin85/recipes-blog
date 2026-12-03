import SwiftUI

/// Full-screen step-by-step cooking: one step per page, swipe or Back/Next, the screen stays on.
struct CookModeView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: RecipeModel
    let recipe: Recipe
    @State private var showIngredients = false
    @State private var readTask: Task<Void, Never>?

    private var steps: [RecipeStep] { recipe.steps }
    private var isLast: Bool { model.cookIndex == steps.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            segments
            header
            TabView(selection: $model.cookIndex) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    page(step, index: index).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut(duration: 0.25), value: model.cookIndex)
            nav
        }
        .background(Theme.cream.ignoresSafeArea())
        .sheet(isPresented: $showIngredients) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("מרכיבים").font(.display(20)).foregroundStyle(Theme.ink)
                        Text("ל-\(model.servingsText) מנות").font(.rubik(13.6)).foregroundStyle(Theme.inkMuted)
                        Spacer()
                        Button("סגור") { showIngredients = false }
                            .font(.rubik(15, .semibold)).foregroundStyle(Theme.terracotta)
                    }
                    IngredientRows(model: model, recipe: recipe)
                }
                .padding(24)
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(.white)
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleAutoRead()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            readTask?.cancel()
        }
        .onChange(of: model.cookIndex) { _, _ in
            model.cookIndexChanged()
            scheduleAutoRead()
        }
        .overlay(alignment: .bottom) { ToastView(model: model).padding(.bottom, 100) }
        .sensoryFeedback(.impact(weight: .light), trigger: model.doneCount)
    }

    private func scheduleAutoRead() {
        readTask?.cancel()
        guard app.cookAutoRead, steps.indices.contains(model.cookIndex) else { return }
        let step = steps[model.cookIndex]
        readTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, model.cookMode else { return }
            let clip = model.speech(for: step)
            if clip.state == .idle { clip.toggle(text: model.stepSpeechText(step), voice: app.narrationVoice) }
        }
    }

    // MARK: Parts

    private var segments: some View {
        HStack(spacing: 3) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                Capsule()
                    .fill(index == model.cookIndex ? Theme.terracotta : (model.isDone(step) ? Theme.olive : Theme.sandDark))
                    .frame(height: 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.title)
                    .font(.rubik(15.5, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text("מצב בישול · ☀️ המסך נשאר דולק")
                    .font(.rubik(12))
                    .foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            roundButton("list.bullet", "מרכיבים") { showIngredients = true }
            roundButton("xmark", "יציאה ממצב בישול") { model.closeCookMode() }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func roundButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .background(.white, in: Circle())
                .overlay(Circle().strokeBorder(Theme.sandDark, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func page(_ step: RecipeStep, index: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if step.imageUrl != nil {
                    RemoteImage(urlString: step.imageUrl, width: 1200) { Theme.sand }
                        .frame(height: 230)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                }

                Text("שלב \(index + 1) מתוך \(steps.count) · \(step.displayTitle)\(model.isDone(step) ? " · ✓ בוצע" : "")")
                    .font(.rubik(14, .semibold))
                    .foregroundStyle(Theme.terracotta)

                StepTextView(runs: model.runs(for: step), size: 21, lineSpacing: 10)

                if let timers = model.timers {
                    ForEach(model.timerList(for: step)) { t in
                        TimerBlock(timers: timers, timer: t, large: true)
                    }
                }

                let clip = model.speech(for: step)
                Button(SpeechLabel.step(clip.state)) {
                    clip.toggle(text: model.stepSpeechText(step), voice: app.narrationVoice, failureResetDelay: .seconds(2))
                }
                .buttonStyle(PillButtonStyle(fill: .white, foreground: Theme.inkLight, fontSize: 14.4, horizontalPadding: 20, verticalPadding: 11))
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
            }
        }
    }

    private var nav: some View {
        HStack(spacing: 12) {
            Button {
                model.cookPrev()
            } label: {
                Text("‹ הקודם")
                    .font(.rubik(17, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 120, height: 58)
                    .background(.white, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.sandDark, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .disabled(model.cookIndex == 0)
            .opacity(model.cookIndex == 0 ? 0.35 : 1)

            Button {
                withAnimation { model.cookNext() }
            } label: {
                Text(isLast ? "סיימתי! 🎉" : "הבא ›")
                    .font(.rubik(17, .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(Theme.terracotta, in: Capsule())
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }
}
