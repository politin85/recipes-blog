import SwiftUI

struct RecipeView: View {
    @Environment(AppModel.self) private var app
    @State private var model: RecipeModel
    @State private var stickyTitleVisible = false

    init(recipeID: Int) {
        _model = State(initialValue: RecipeModel(recipeID: recipeID))
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(style: .solid(Theme.terracotta), showsBack: true)
                .zIndex(1)

            switch model.phase {
            case .loading:
                ScrollView { StateBox(spinnerColor: Theme.terracotta, message: "טוען מתכון...") }
            case .failed:
                ScrollView { StateBox(icon: "😕", message: "המתכון לא נמצא או שאירעה שגיאה") }
            case .loaded:
                if let recipe = model.recipe {
                    loaded(recipe)
                }
            }
        }
        .background(Theme.cream.ignoresSafeArea())
        .task {
            await model.load()
            consumeFocusRequest()
        }
        .onChange(of: app.focusRequest) { _, _ in consumeFocusRequest() }
        .onAppear {
            TimerHub.shared.pageAppeared(recipeID: model.recipeID) { [weak model] id in model?.timerFinished(id) }
        }
        .onDisappear {
            TimerHub.shared.pageDisappeared(recipeID: model.recipeID)
            // Leaving the page (not just covering it with another recipe) stops narration.
            if !app.path.contains(.recipe(model.recipeID)) { model.stopAllSpeech() }
        }
    }

    /// A timer bubble / Lock Screen tap asked for a step of this recipe.
    private func consumeFocusRequest() {
        guard model.phase == .loaded, let request = app.focusRequest, request.recipeID == model.recipeID,
              app.path.last == .recipe(model.recipeID) else { return }
        app.focusRequest = nil
        if let step = request.stepID { model.focusStep(step) }
    }

    private func loaded(_ recipe: Recipe) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    RecipeHero(model: model, recipe: recipe) { visible in
                        withAnimation(.easeInOut(duration: 0.25)) { stickyTitleVisible = !visible }
                    }

                    if let story = recipe.storyText, !story.isEmpty {
                        StoryBlock(text: story)
                            .padding(.horizontal, 20)
                            .padding(.top, 24)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        VStack(spacing: 24) {
                            IngredientsCard(model: model, recipe: recipe)
                            if !recipe.tags.isEmpty { TagsCard(tags: recipe.tags) }
                            ListenCard(model: model)
                        }
                        .padding(.bottom, 32)

                        StepsSection(model: model, recipe: recipe)

                        NotesCard(model: model, notes: recipe.notes)
                            .padding(.top, 32)
                            .id("notes")

                        if let nutrition = model.nutrition {
                            NutritionCard(nutrition: nutrition)
                                .padding(.top, 32)
                        }

                        if !recipe.related.isEmpty {
                            RelatedSection(recipes: recipe.related, category: recipe.category)
                                .padding(.top, 32)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .padding(.bottom, 64)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)

                    FooterView()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.scrollRequest?.nonce) { _, _ in
                guard let target = model.scrollRequest?.target else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    if target == -1 { proxy.scrollTo("notes", anchor: .center) }
                    else { proxy.scrollTo("step-\(target)", anchor: UnitPoint(x: 0.5, y: 0.12)) }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !recipe.steps.isEmpty { StickyCookBar(model: model) }
            }
            .overlay(alignment: .bottom) {
                ToastView(model: model).padding(.bottom, 92)
            }
            .overlay {
                if model.showFinish { FinishOverlay(model: model, title: recipe.title) }
            }
            .fullScreenCover(isPresented: Binding(get: { model.cookMode }, set: { if !$0 { model.closeCookMode() } })) {
                CookModeView(model: model, recipe: recipe)
            }
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    if stickyTitleVisible {
                        Text(recipe.title)
                            .font(.display(16))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .background(Theme.stickyTitle)
                            .shadow(color: Theme.ink.opacity(0.2), radius: 4, x: 0, y: 2)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .top)
                .clipped()
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Hero

struct RecipeHero: View {
    @Environment(AppModel.self) private var app
    let model: RecipeModel
    let recipe: Recipe
    let onTitleVisibility: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let category = recipe.category, !category.isEmpty {
                Text(category)
                    .font(.rubik(12.8, .semibold))
                    .foregroundStyle(.white)
                    .textStroke()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.2), in: Capsule())
                    .padding(.bottom, 12)
            }

            strip {
                Text(recipe.title)
                    .font(.display(22))
                    .kerning(-0.2)
            }
            .onScrollVisibilityChange(threshold: 0.05) { onTitleVisibility($0) }

            if let description = recipe.description, !description.isEmpty {
                strip {
                    Text(description)
                        .font(.rubik(13, .semibold))
                        .lineSpacing(4)
                }
            }

            stats

            let isFav = app.isFavorite(recipe.id)
            HStack(spacing: 8) {
                Button {
                    app.toggleFavorite(recipe.id)
                } label: {
                    heroPill(isFav ? "⭐ במועדפים" : "☆ הוסף למועדפים", on: isFav)
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: isFav)

                ShareLink(item: model.shareURL, subject: Text(recipe.title), message: Text(model.shareText)) {
                    heroPill("↗ שתף", on: false)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 16)
        }
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, minHeight: 208, alignment: .bottomLeading)
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 32)
        .background {
            LinearGradient(colors: [Theme.terracotta, Theme.terracottaDark], startPoint: .topLeading, endPoint: .bottomTrailing)
            if recipe.imageUrl != nil {
                // The web hero uses the crop position as background-position and ignores the zoom.
                RemoteImage(urlString: recipe.imageUrl, applyZoom: false, width: 1400) { Color.clear }
            }
        }
        .clipped()
    }

    private func heroPill(_ title: String, on: Bool) -> some View {
        Text(title)
            .font(.rubik(14.1, .semibold))
            .foregroundStyle(.white)
            .textStroke()
            .padding(.horizontal, 20)
            .frame(minHeight: 40)
            .background(.white.opacity(on ? 0.25 : 0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5))
    }

    /// `.hero-strip`: white stroked text on a translucent dark band.
    private func strip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .foregroundStyle(.white)
            .textStroke()
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 3))
    }

    private var stats: some View {
        FlowLayout(spacing: 10, lineSpacing: 6) {
            if let prep = recipe.prepTime, prep > 0 {
                stat("הכנה", Amount.duration(prep))
                separator
            }
            if let cook = recipe.cookTime, cook > 0 {
                stat("בישול/אפייה", Amount.duration(cook))
                separator
            }
            if recipe.totalMinutes > 0 {
                stat("סה\"כ", Amount.duration(recipe.totalMinutes))
                separator
            }
            if let servings = recipe.servings, servings > 0 {
                stat("מנות", "\(servings)")
            }
            // Every column is centered and the same height, so labels and values line up.
            if let difficulty = recipe.difficulty, let label = Labels.difficulty[difficulty] {
                if (recipe.servings ?? 0) > 0 { separator }
                VStack(spacing: 4) {
                    statLabel("קושי")
                    Text(label)
                        .font(.rubik(12, .semibold))
                        .foregroundStyle(.white)
                        .textStroke()
                        .padding(.horizontal, 12)
                        .frame(height: 20)
                        .background(pillColor(difficulty), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 3))
    }

    private func pillColor(_ difficulty: String) -> Color {
        switch difficulty {
        case "easy": Color(hex: 0xC8F0CC)
        case "medium": Color(hex: 0xFDE9A0)
        default: Color(hex: 0xFDD0D0)
        }
    }

    private func statLabel(_ text: String) -> some View {
        Text(text)
            .font(.rubik(12, .semibold))
            .foregroundStyle(.white)
            .textStroke()
            .lineLimit(1)
            .frame(height: 16)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            statLabel(label)
            Text(value)
                .font(.rubik(12, .semibold))
                .foregroundStyle(.white)
                .textStroke()
                .frame(height: 20)
        }
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: 36)
    }
}

struct StoryBlock: View {
    let text: String

    /// The first sentence (12–180 chars, ending in . ! ?) becomes a pull quote, like the web.
    private var parts: (quote: String?, rest: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = t.firstMatch(of: /^([^\n]{12,180}?[.!?])\s+([\s\S]+)$/) {
            return (String(m.1), String(m.2))
        }
        return (nil, t)
    }

    var body: some View {
        let parts = parts
        VStack(alignment: .leading, spacing: 4) {
            Text("הסיפור מאחורי המתכון")
                .font(.rubik(12.5, .semibold))
                .foregroundStyle(Theme.terracotta)
            if let quote = parts.quote {
                Text("\u{201D}")
                    .font(.custom("Georgia", size: 64))
                    .foregroundStyle(Theme.terracotta)
                    .frame(height: 34, alignment: .top)
                    .clipped()
                Text(quote)
                    .font(.display(21.6))
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(6)
                    .padding(.bottom, 8)
            }
            Text(parts.rest)
                .font(.rubik(16.8))
                .foregroundStyle(Theme.inkLight)
                .lineSpacing(13)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.white)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.terracotta).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLg))
        .shadowSm()
    }
}

// MARK: - Sidebar cards

struct IngredientsCard: View {
    let model: RecipeModel
    let recipe: Recipe

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ServingsControl(model: model)
                .padding(.bottom, 16)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.sand).frame(height: 1) }
                .padding(.bottom, 20)

            HStack(alignment: .firstTextBaseline) {
                CardHeading(title: "מרכיבים")
                Text("\(model.progress.checked.count)/\(recipe.ingredients.count)")
                    .font(.rubik(12.8, .medium).monospacedDigit())
                    .foregroundStyle(Theme.inkMuted)
                    .environment(\.layoutDirection, .leftToRight)
                Spacer()
                Button(model.allChecked ? "נקה סימונים" : "סמן הכל") {
                    withAnimation(.snappy) { model.toggleAllIngredients() }
                }
                .font(.rubik(13.1, .semibold))
                .foregroundStyle(Theme.terracotta)
            }

            IngredientRows(model: model, recipe: recipe)
        }
        .padding(24)
        .card()
    }
}

/// −/+ stepper and ½× 1× 2× against the original recipe.
struct ServingsControl: View {
    let model: RecipeModel

    var body: some View {
        FlowLayout(spacing: 10) {
            Text("כמות").font(.rubik(13.6)).foregroundStyle(Theme.inkMuted)
            HStack(spacing: 0) {
                stepButton("minus", -1, "פחות מנות")
                Text(model.servingsText)
                    .font(.rubik(17, .semibold).monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .frame(minWidth: 36)
                    .contentTransition(.numericText())
                stepButton("plus", 1, "יותר מנות")
            }
            .overlay(Capsule().strokeBorder(Theme.sandDark, lineWidth: 1.5))
            Text("מנות").font(.rubik(13.6)).foregroundStyle(Theme.inkMuted)
            HStack(spacing: 4) {
                multiplier("½×", 0.5)
                multiplier("1×", 1)
                multiplier("2×", 2)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .sensoryFeedback(.selection, trigger: model.ratio)
    }

    private func stepButton(_ icon: String, _ dir: Int, _ label: String) -> some View {
        Button {
            withAnimation(.snappy) { model.stepServings(dir) }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.terracotta)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func multiplier(_ title: String, _ r: Double) -> some View {
        let active = model.isRatio(r)
        return Button(title) {
            withAnimation(.snappy) { model.setRatio(r) }
        }
        .buttonStyle(PillButtonStyle(
            fill: active ? Theme.terracotta : .white,
            border: active ? Theme.terracotta : Theme.sandDark,
            foreground: active ? .white : Theme.inkMuted,
            fontSize: 13.1, horizontalPadding: 12, verticalPadding: 6
        ))
    }
}

/// The ingredient checklist rows (also used in cook mode's ingredients sheet).
struct IngredientRows: View {
    let model: RecipeModel
    let recipe: Recipe

    var body: some View {
        let base = model.bakersBase
        VStack(spacing: 0) {
            if base > 0 {
                HStack(spacing: 12) {
                    Spacer()
                    Text("כמות")
                    Text("% אופה").frame(width: 46, alignment: .trailing)
                }
                .font(.rubik(11))
                .foregroundStyle(Theme.inkMuted)
                .padding(.bottom, 2)
            }
            ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { index, ingredient in
                if let heading = sectionHeading(at: index) {
                    Text(heading)
                        .font(.rubik(14.5, .semibold))
                        .foregroundStyle(Theme.terracotta)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, index == 0 ? 2 : 14)
                        .padding(.bottom, 4)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.sand).frame(height: 1) }
                }
                row(index, ingredient, base: base, isLast: index == recipe.ingredients.count - 1)
            }
        }
    }

    /// Like recipe.html: a heading when a row starts a new (non-empty) section.
    private func sectionHeading(at index: Int) -> String? {
        let sec = (recipe.ingredients[index].section ?? "").trimmed
        guard !sec.isEmpty else { return nil }
        let previous = recipe.ingredients[..<index].last { !($0.section ?? "").trimmed.isEmpty }?.section?.trimmed
        return previous == sec ? nil : sec
    }

    private func row(_ index: Int, _ ingredient: RecipeIngredient, base: Double, isLast: Bool) -> some View {
        let checked = model.isChecked(index)
        let amount = Amount.scaled(ingredient, ratio: model.ratio)
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle().strokeBorder(checked ? Theme.terracotta : Theme.sandDark, lineWidth: 1.5)
                if checked {
                    Circle().fill(Theme.terracotta)
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(ingredient.label)
                    .font(.rubik(15.2))
                    .foregroundStyle(checked ? Theme.inkMuted.opacity(0.7) : Theme.ink)
                    .strikethrough(checked, color: Theme.terracotta)
                if let note = ingredient.note, !note.isEmpty {
                    Text(note)
                        .font(.rubik(12.5))
                        .italic()
                        .foregroundStyle(Theme.inkMuted)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if !amount.isEmpty {
                    Text(amount).font(.rubik(15.5, .semibold).monospacedDigit())
                        .foregroundStyle(checked ? Theme.inkMuted.opacity(0.7) : Theme.ink)
                        .contentTransition(.numericText())
                }
                if let unit = ingredient.unit, !unit.isEmpty {
                    Text(unit).font(.rubik(12.5)).foregroundStyle(Theme.inkMuted)
                }
            }
            .lineLimit(1)
            .fixedSize()

            if base > 0 {
                Text(model.bakersPercent(ingredient, base: base))
                    .font(.rubik(12.5).monospacedDigit())
                    .foregroundStyle(Theme.olive)
                    .frame(width: 46, alignment: .trailing)
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            if !isLast { Rectangle().fill(Theme.sand).frame(height: 1) }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(duration: 0.25)) { model.toggleIngredient(index) }
        }
        .sensoryFeedback(.selection, trigger: checked)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(checked ? [.isButton, .isSelected] : .isButton)
    }
}

struct TagsCard: View {
    let tags: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardHeading(title: "תגיות")
            FlowLayout(spacing: 8) {
                ForEach(tags, id: \.self) { TagChip(text: "#" + $0, fontSize: 12.8, horizontalPadding: 16) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .card()
    }
}

/// "האזנה למתכון": narrates the whole recipe with the device's Hebrew voice.
struct ListenCard: View {
    @Environment(AppModel.self) private var app
    let model: RecipeModel

    private var label: String {
        switch model.recipeSpeech.state {
        case .idle: "הפעל קריינות"
        case .playing: "⏸ השהה"
        case .paused: "▶ המשך"
        case .failed: "שגיאה — נסה שוב"
        }
    }

    var body: some View {
        let clip = model.recipeSpeech
        VStack(alignment: .leading, spacing: 0) {
            CardHeading(title: "האזנה למתכון")
            Button {
                clip.toggle(text: model.fullSpeechText, voice: app.narrationVoice)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.2").font(.system(size: 15, weight: .medium))
                    Text(label).font(.rubik(15.2, .medium))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Theme.terracotta, in: RoundedRectangle(cornerRadius: Theme.radius))
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .card()
    }
}
