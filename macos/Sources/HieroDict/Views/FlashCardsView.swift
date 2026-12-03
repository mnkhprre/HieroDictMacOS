import AppKit
import SwiftUI

struct FlashCardsView: View {
    @ObservedObject var store: HieroDictStore
    let glyphScale: GlyphScale

    @AppStorage("transliterationModel") private var transliterationModelRaw: String = TransliterationModel.british.rawValue
    @AppStorage("flashMixedDeckLimit") private var mixedDeckLimitRaw: Int = FlashMixedDeckLimit.limit50.rawValue
    @AppStorage(FlashSoundPlayer.enabledKey) private var flashSoundsEnabled: Bool = true
    @AppStorage("flashTimerEnabled") private var flashTimerEnabled: Bool = false
    @AppStorage("flashTimerSeconds") private var flashTimerSeconds: Int = 10
    @Environment(\.useColorHieroglyphs) private var useColorHieroglyphs
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hieroFontChoice) private var hieroFontChoice
    @Environment(\.scenePhase) private var scenePhase

    @State private var studyMode: FlashStudyMode = .quiz
    @State private var selectedScope: FlashDeckScope = .allMixed
    @State private var selectedLevel: FlashLevel = .all
    @State private var direction: FlashQuizDirection = .hieroToTranslit
    @State private var isShuffled: Bool = true
    @State private var studySearchQuery: String = ""
    @State private var showStudyDetails: Bool = true

    @State private var deck: [FlashLiteral] = []
    @State private var currentIndex: Int = 0
    @State private var quizChoices: [FlashLiteral] = []
    @State private var selectedChoiceId: Int? = nil
    @State private var isQuizRevealed: Bool = false
    @State private var sessionCorrect: Int = 0
    @State private var sessionAnswered: Int = 0
    @State private var sessionCurrentStreak: Int = 0
    @State private var sessionBestStreak: Int = 0
    @State private var sessionXp: Int = 0
    @State private var lastOutcome: FlashAttemptOutcome? = nil
    @State private var lastAnswerWasCorrect: Bool? = nil
    @State private var lastAnswerTimedOut: Bool = false
    @State private var cardRemainingSeconds: Double = 10
    @State private var timerCardToken: Int = 0
    @State private var showTimerPopover: Bool = false
    @State private var missedLiteralIds: [Int] = []
    @State private var isMistakeReviewPhase: Bool = false
    @State private var mistakeReviewQueue: [FlashLiteral] = []
    @State private var mistakeReviewTotal: Int = 0
    @State private var isSessionFinished: Bool = false

    @State private var isSlidePlaying: Bool = false
    @State private var slideRevealed: Bool = false
    @State private var slideIntervalSeconds: Int = 3

    @State private var confirmResetAll: Bool = false
    @State private var confirmResetCategory: LiteralCategory? = nil
    @State private var selectedLiteralForDetail: FlashLiteral? = nil

    private var translitModel: TransliterationModel {
        TransliterationModel(rawValue: transliterationModelRaw) ?? .british
    }

    private var mixedDeckLimit: FlashMixedDeckLimit {
        FlashMixedDeckLimit(rawValue: mixedDeckLimitRaw) ?? .limit50
    }

    private var isMixedDeckCapped: Bool {
        guard selectedScope == .allMixed, let limit = mixedDeckLimit.maxCards else { return false }
        return filteredLiterals.count > limit
    }

    private var categoryLiterals: [FlashLiteral] {
        store.flashLiterals.filter { selectedScope.matches($0) }
    }

    private var filteredLiterals: [FlashLiteral] {
        categoryLiterals.filter { $0.matchesLevel(selectedLevel) }
    }

    private var studyListItems: [FlashLiteral] {
        let q = studySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = filteredLiterals
        guard !q.isEmpty else { return base }
        return base.filter { item in
            item.gardinerCode.lowercased().contains(q)
                || item.translit.lowercased().contains(q)
                || item.translitRaw.lowercased().contains(q)
                || item.formattedTranslit(for: translitModel).lowercased().contains(q)
                || item.description.lowercased().contains(q)
                || item.glyph.contains(q)
        }
    }

    private var currentCard: FlashLiteral? {
        if isMistakeReviewPhase {
            guard let first = mistakeReviewQueue.first else { return nil }
            return store.flashLiterals.first(where: { $0.id == first.id }) ?? first
        }
        guard !deck.isEmpty, currentIndex >= 0, currentIndex < deck.count else { return nil }
        let id = deck[currentIndex].id
        return store.flashLiterals.first(where: { $0.id == id }) ?? deck[currentIndex]
    }

    private var clampedTimerSeconds: Int {
        min(30, max(3, flashTimerSeconds))
    }

    private var timerSecondsSliderBinding: Binding<Double> {
        Binding(
            get: { Double(clampedTimerSeconds) },
            set: { flashTimerSeconds = min(30, max(3, Int($0.rounded()))) }
        )
    }

    private var isCardTimerRunning: Bool {
        flashTimerEnabled
            && store.selectedSection == .flashCards
            && studyMode == .quiz
            && !isSessionFinished
            && !isQuizRevealed
            && currentCard != nil
            && selectedLiteralForDetail == nil
            && !confirmResetAll
            && confirmResetCategory == nil
            && !showTimerPopover
            && scenePhase == .active
    }

    private var timerTaskKey: String {
        "\(isCardTimerRunning)-\(timerCardToken)-\(clampedTimerSeconds)"
    }

    private var slideTaskKey: String {
        "\(studyMode == .slideShow)-\(isSlidePlaying)-\(currentIndex)-\(slideRevealed)-\(slideIntervalSeconds)-\(deck.count)"
    }

    var body: some View {
        lifecycleObservedLayout
            .sheet(item: $selectedLiteralForDetail) { item in
                FlashLiteralDetailSheet(
                    literal: item,
                    translitModel: translitModel,
                    signLookup: store.signCache,
                    onClose: { selectedLiteralForDetail = nil },
                    onFindWords: {
                        selectedLiteralForDetail = nil
                        store.filterBySign(item.gardinerCode)
                    }
                )
            }
            .alert("Reset All Flash Card Statistics?", isPresented: $confirmResetAll) {
                Button("Reset All", role: .destructive) {
                    store.resetFlashStats(category: nil)
                    sessionCurrentStreak = 0
                    sessionBestStreak = 0
                    sessionXp = 0
                    lastOutcome = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This clears your practiced accuracy history, XP, and daily/answer streaks across all 460 phonetic signs. Your daily goal setting will be kept.")
            }
            .alert(
                "Reset \(confirmResetCategory?.title ?? "") Statistics?",
                isPresented: Binding(
                    get: { confirmResetCategory != nil },
                    set: { if !$0 { confirmResetCategory = nil } }
                )
            ) {
                Button("Reset Category", role: .destructive) {
                    if let cat = confirmResetCategory {
                        store.resetFlashStats(category: cat)
                    }
                    confirmResetCategory = nil
                }
                Button("Cancel", role: .cancel) {
                    confirmResetCategory = nil
                }
            } message: {
                Text("This clears accuracy records for signs in this category.")
            }
    }

    private var mainLayout: some View {
        VStack(spacing: 0) {
            headerControlsBar
            Divider()

            if store.flashLiterals.isEmpty {
                emptyDatabaseView
            } else {
                switch studyMode {
                case .quiz:
                    quizContentView
                case .slideShow:
                    slideShowContentView
                case .studyList:
                    studyListContentView
                case .statistics:
                    statisticsContentView
                }
            }
        }
        .background(
            QuizKeyMonitorView(onKeyDown: handleQuizKeyDown)
                .frame(width: 0, height: 0)
        )
    }

    private var deckObservedLayout: some View {
        mainLayout
            .onAppear {
                store.refreshFlashStreak()
                if deck.isEmpty {
                    rebuildDeck(resetSession: true)
                } else if !isQuizRevealed {
                    resetCardTimer()
                }
            }
            .onChange(of: store.flashLiterals.count) {
                if deck.isEmpty {
                    rebuildDeck(resetSession: true)
                }
            }
            .onChange(of: selectedScope) {
                rebuildDeck(resetSession: true)
            }
            .onChange(of: selectedLevel) {
                rebuildDeck(resetSession: true)
            }
            .onChange(of: mixedDeckLimitRaw) {
                if selectedScope == .allMixed {
                    rebuildDeck(resetSession: true)
                }
            }
            .onChange(of: isShuffled) {
                rebuildDeck(resetSession: true)
            }
            .onChange(of: direction) {
                prepareQuizChoicesForCurrentCard()
            }
    }

    private var lifecycleObservedLayout: some View {
        deckObservedLayout
            .onChange(of: flashTimerEnabled) {
                if !isQuizRevealed {
                    resetCardTimer()
                }
            }
            .onChange(of: flashTimerSeconds) {
                if !isQuizRevealed {
                    resetCardTimer()
                }
            }
            .onChange(of: studyMode) {
                if studyMode != .slideShow {
                    isSlidePlaying = false
                }
                if studyMode == .quiz && quizChoices.isEmpty && !deck.isEmpty {
                    prepareQuizChoicesForCurrentCard()
                }
                if studyMode == .statistics {
                    store.refreshFlashStreak()
                }
            }
            .onChange(of: scenePhase) {
                if scenePhase == .active {
                    store.refreshFlashStreak()
                }
            }
            .onChange(of: store.selectedSection) {
                if store.selectedSection == .flashCards {
                    store.refreshFlashStreak()
                }
            }
            .task(id: timerTaskKey) {
                await runCardTimerLoop()
            }
            .task(id: slideTaskKey) {
                await runSlideAutoAdvance()
            }
    }

    @MainActor
    private func runCardTimerLoop() async {
        guard isCardTimerRunning else { return }
        if cardRemainingSeconds <= 0 {
            handleCardTimeout()
            return
        }
        var lastTick = Date()
        while !Task.isCancelled && isCardTimerRunning {
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled, isCardTimerRunning else { break }
            let now = Date()
            let delta = max(0, now.timeIntervalSince(lastTick))
            lastTick = now
            let nextRemaining = max(0, cardRemainingSeconds - delta)
            cardRemainingSeconds = nextRemaining
            if nextRemaining <= 0 {
                handleCardTimeout()
                break
            }
        }
    }

    @MainActor
    private func runSlideAutoAdvance() async {
        guard studyMode == .slideShow, isSlidePlaying, !deck.isEmpty else { return }
        let delay = max(1, slideIntervalSeconds)
        try? await Task.sleep(for: .seconds(delay))
        guard !Task.isCancelled, studyMode == .slideShow, isSlidePlaying else { return }
        if !slideRevealed {
            withAnimation(.easeInOut(duration: 0.2)) {
                slideRevealed = true
            }
        } else {
            advanceSlide(by: 1)
        }
    }

    private var headerControlsBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Picker("Study Mode", selection: $studyMode) {
                    ForEach(FlashStudyMode.allCases) { item in
                        Label(item.rawValue, systemImage: item.systemImage)
                            .tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 480)

                Spacer()

                HStack(spacing: 6) {
                    dailyStreakBadge
                    xpBadge
                    if studyMode == .quiz {
                        timerControlButton
                    }
                    soundToggleButton
                }

                if studyMode == .quiz || studyMode == .slideShow {
                    Picker("Direction", selection: $direction) {
                        ForEach(FlashQuizDirection.allCases) { dir in
                            Text(dir.rawValue).tag(dir)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)

                    Toggle(isOn: $isShuffled) {
                        Label("Shuffle", systemImage: "shuffle")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                }
            }

            if studyMode != .statistics {
                HStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(FlashDeckScope.allCases) { scope in
                                let count = store.flashLiterals.filter { scope.matches($0) }.count
                                scopeChip(scope: scope, count: count)
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        ForEach(FlashLevel.allCases) { level in
                            let count = categoryLiterals.filter { $0.matchesLevel(level) }.count
                            levelChip(level: level, count: count)
                        }

                        if selectedScope == .allMixed && (studyMode == .quiz || studyMode == .slideShow) {
                            mixedLimitMenu
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var dailyStreakBadge: some View {
        let streak = store.flashStreak
        let goalMet = streak.goalCompletedToday
        let hasActiveStreak = streak.currentDayStreak > 0
        let isBroken = streak.isStreakBroken
        let flameTint: Color = {
            if goalMet { return Color.orange.opacity(0.85) }
            if hasActiveStreak { return Color.orange.opacity(0.6) }
            if isBroken { return Color.red.opacity(0.65) }
            return .secondary
        }()
        let dayLabel: String = {
            if isBroken {
                return "Streak broken (was \(streak.lastBrokenStreak)d)"
            }
            return streak.currentDayStreak == 1 ? "1 day daily streak" : "\(streak.currentDayStreak) days daily streak"
        }()
        let goalLabel: String = {
            if goalMet {
                return "Daily goal complete (\(streak.todayAttempts)/\(streak.dailyGoal) cards)"
            }
            if streak.isStreakAtRisk {
                return "\(streak.todayAttempts)/\(streak.dailyGoal) cards today · \(streak.remainingForDailyGoal) left before midnight to keep streak"
            }
            return "\(streak.todayAttempts)/\(streak.dailyGoal) cards today · \(streak.remainingForDailyGoal) left to earn a streak"
        }()

        return Button {
            studyMode = .statistics
        } label: {
            HStack(spacing: 5) {
                Image(systemName: goalMet ? "flame.fill" : "flame")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(flameTint)
                Text("\(streak.currentDayStreak)d")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                Text("·")
                    .foregroundStyle(.secondary.opacity(0.6))
                Text("\(streak.todayAttempts)/\(streak.dailyGoal)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(goalMet ? Color.green.opacity(0.85) : .secondary)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(goalMet ? Color.orange.opacity(0.08) : AppTheme.cardBackground)
            )
            .overlay(
                Capsule()
                    .stroke(goalMet ? Color.orange.opacity(0.32) : AppTheme.subtleBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help("\(dayLabel) · \(goalLabel)")
    }

    private var xpBadge: some View {
        let streak = store.flashStreak
        return Button {
            studyMode = .statistics
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkle")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AppTheme.slateAccent)
                Text("\(streak.totalXp) XP")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(AppTheme.cardBackground)
            )
            .overlay(
                Capsule()
                    .stroke(AppTheme.subtleBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help("Total XP: \(streak.totalXp) · Earned today: +\(streak.todayXp) XP")
    }

    private var soundToggleButton: some View {
        Button {
            flashSoundsEnabled.toggle()
            if flashSoundsEnabled {
                FlashSoundPlayer.shared.play(.correct, ignoreEnabledFlag: true)
            }
        } label: {
            Image(systemName: flashSoundsEnabled ? "speaker.wave.2.fill" : "speaker.slash")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(flashSoundsEnabled ? AppTheme.slateAccent : .secondary)
                .frame(width: 26, height: 22)
                .background(
                    Capsule()
                        .fill(AppTheme.cardBackground)
                )
                .overlay(
                    Capsule()
                        .stroke(AppTheme.subtleBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(flashSoundsEnabled ? "Flash card sounds: On (click to mute)" : "Flash card sounds: Muted (click to enable)")
    }

    private var timerControlButton: some View {
        Button {
            showTimerPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .medium))
                Text(flashTimerEnabled ? "\(clampedTimerSeconds)s" : "Off")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .contentTransition(.numericText())
            }
            .foregroundStyle(flashTimerEnabled ? AppTheme.slateAccent : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(flashTimerEnabled ? AppTheme.slateAccent.opacity(0.08) : AppTheme.cardBackground)
            )
            .overlay(
                Capsule()
                    .stroke(flashTimerEnabled ? AppTheme.slateAccent.opacity(0.35) : AppTheme.subtleBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(flashTimerEnabled ? "Card timer: \(clampedTimerSeconds)s per card (click to configure)" : "Card timer: Off (click to configure)")
        .popover(isPresented: $showTimerPopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Toggle("Card Timer", isOn: $flashTimerEnabled)
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if flashTimerEnabled {
                        Text("\(clampedTimerSeconds)s")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(AppTheme.slateAccent)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Slider(value: timerSecondsSliderBinding, in: 3...30, step: 1)
                        .disabled(!flashTimerEnabled)

                    HStack(spacing: 6) {
                        ForEach([5, 10, 15, 20], id: \.self) { sec in
                            let isSelected = flashTimerEnabled && clampedTimerSeconds == sec
                            Button("\(sec)s") {
                                flashTimerSeconds = sec
                                if !flashTimerEnabled {
                                    flashTimerEnabled = true
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(isSelected ? AppTheme.slateAccent : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? AppTheme.slateAccent.opacity(0.12) : AppTheme.glyphTileBackground)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isSelected ? AppTheme.slateAccent.opacity(0.45) : AppTheme.subtleBorder, lineWidth: 1)
                            )
                        }
                    }
                }

                Text("Unanswered cards count as incorrect when time runs out.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: 248)
        }
    }

    private var answerStreakPill: some View {
        let current = store.flashStreak.currentAnswerStreak
        let best = store.flashStreak.bestAnswerStreak
        let isCombo = current >= 3
        let tint: Color = isCombo ? Color.orange.opacity(0.85) : (current > 0 ? AppTheme.slateAccent : .secondary)

        return HStack(spacing: 4) {
            Image(systemName: current > 0 ? "flame.fill" : "flame")
                .font(.system(size: 11, weight: .medium))
            Text("\(current)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .contentTransition(.numericText())
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            Capsule()
                .fill(isCombo ? Color.orange.opacity(0.09) : AppTheme.cardBackground)
        )
        .overlay(
            Capsule()
                .stroke(isCombo ? Color.orange.opacity(0.32) : AppTheme.subtleBorder, lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.16), value: current)
        .help("Current correct answer streak: \(current) · All-time best: \(best)")
    }

    private func scopeChip(scope: FlashDeckScope, count: Int) -> some View {
        let isSelected = selectedScope == scope
        return Button {
            selectedScope = scope
        } label: {
            HStack(spacing: 5) {
                if scope == .allMixed {
                    Image(systemName: "shuffle")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(scope.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 11, design: .monospaced))
                    .opacity(isSelected ? 0.9 : 0.7)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? AppTheme.prominentButtonTint : AppTheme.cardBackground)
            )
        }
        .buttonStyle(.plain)
    }

    private var mixedLimitMenu: some View {
        Menu {
            ForEach(FlashMixedDeckLimit.allCases) { option in
                Button {
                    mixedDeckLimitRaw = option.rawValue
                } label: {
                    if mixedDeckLimit == option {
                        Label(option.menuLabel, systemImage: "checkmark")
                    } else {
                        Text(option.menuLabel)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(mixedDeckLimit.shortLabel)
                    .font(.system(size: 11.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
            }
            .foregroundStyle(AppTheme.slateAccent)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(AppTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(AppTheme.subtleBorder, lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.leading, 4)
        .help("Session size for All Mixed (Smart Mix prioritizes weak and unseen signs)")
    }

    private func levelChip(level: FlashLevel, count: Int) -> some View {
        let isSelected = selectedLevel == level
        return Button {
            selectedLevel = level
        } label: {
            Text(level == .all ? "All (\(count))" : "\(level.rawValue) (\(count))")
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .foregroundStyle(isSelected ? AppTheme.slateAccent : Color.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? AppTheme.slateAccent.opacity(0.14) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(isSelected ? AppTheme.slateAccent.opacity(0.45) : AppTheme.subtleBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var emptyDatabaseView: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.on.rectangle.angled")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text("Flash card deck not loaded")
                .font(.headline)
            Text("Restart the app if database migration is still pending.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFilteredDeckView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("No \(selectedScope.title) in \(selectedLevel.rawValue) Tier")
                .font(.system(size: 15, weight: .semibold))
            Text("\(selectedScope.title) only contain cards at higher difficulty tiers.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Button("Show All \(selectedScope.title)") {
                selectedLevel = .all
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.prominentButtonTint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var quizProgressValue: Double {
        if isMistakeReviewPhase {
            let total = max(1, mistakeReviewTotal)
            let cleared = max(0, total - mistakeReviewQueue.count)
            let step = (isQuizRevealed && lastAnswerWasCorrect == true) ? 1 : 0
            return min(Double(total), Double(cleared + step)) / Double(total)
        }
        return Double(currentIndex + (isQuizRevealed ? 1 : 0)) / Double(max(1, deck.count))
    }

    private var nextButtonTitle: String {
        if isMistakeReviewPhase {
            let remainingAfterThis = mistakeReviewQueue.count - (lastAnswerWasCorrect == true ? 1 : 0)
            return remainingAfterThis <= 0 ? "Finish Session" : "Next Review Card"
        }
        if currentIndex + 1 >= deck.count {
            return missedLiteralIds.isEmpty ? "Finish Deck" : "Review \(missedLiteralIds.count) Missed"
        }
        return "Next Card"
    }

    private var quizContentView: some View {
        Group {
            if deck.isEmpty {
                emptyFilteredDeckView
            } else if isSessionFinished {
                quizSummaryView
            } else if let card = currentCard {
                ScrollView {
                    VStack(spacing: 16) {
                        HStack {
                            if isMistakeReviewPhase {
                                HStack(spacing: 8) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text("Mistake Review · \(mistakeReviewQueue.count) left")
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundStyle(AppTheme.slateAccent)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Capsule()
                                            .fill(AppTheme.slateAccent.opacity(0.11))
                                    )

                                    Button("Skip to Summary") {
                                        isMistakeReviewPhase = false
                                        mistakeReviewQueue = []
                                        isSessionFinished = true
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            } else {
                                HStack(spacing: 6) {
                                    Text("Card \(currentIndex + 1) of \(deck.count)")
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    if isMixedDeckCapped && deck.count == mixedDeckLimit.maxCards {
                                        Text("· Smart Mix (\(filteredLiterals.count))")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary.opacity(0.85))
                                    }
                                }
                            }

                            Spacer()

                            HStack(spacing: 10) {
                                answerStreakPill

                                Text("Score: \(sessionCorrect) / \(sessionAnswered)")
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(AppTheme.slateAccent)

                                Button {
                                    rebuildDeck(resetSession: true)
                                } label: {
                                    Label("Restart", systemImage: "arrow.counterclockwise")
                                        .font(.system(size: 12))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        ProgressView(value: quizProgressValue, total: 1.0)
                            .tint(isMistakeReviewPhase ? Color.orange.opacity(0.75) : AppTheme.slateAccent)

                        if flashTimerEnabled {
                            cardTimerBarView
                        }

                        promptCardView(
                            card: card,
                            showAnswerInfo: isQuizRevealed,
                            showPromptGlyph: direction == .hieroToTranslit
                        )

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(Array(quizChoices.enumerated()), id: \.element.id) { idx, choice in
                                quizChoiceButton(index: idx, choice: choice, target: card)
                            }
                        }

                        if isQuizRevealed {
                            quizFeedbackStrip(card: card)
                                .transition(.opacity)
                        } else {
                            HStack(spacing: 12) {
                                Button {
                                    revealUnknownAnswer(for: card)
                                } label: {
                                    Label("Don't Know / Reveal", systemImage: "eye")
                                }
                                .buttonStyle(.bordered)

                                Spacer()

                                Text("Keys 1–4 to answer · Enter or Space to continue")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: 680)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func quizFeedbackStrip(card: FlashLiteral) -> some View {
        let wasCorrect = lastAnswerWasCorrect ?? false
        let outcome = lastOutcome
        let washColor: Color = wasCorrect ? Color.green.opacity(0.08) : Color.red.opacity(0.07)
        let borderColor: Color = wasCorrect ? Color.green.opacity(0.28) : Color.red.opacity(0.26)
        let iconColor: Color = wasCorrect ? Color.green.opacity(0.85) : Color.red.opacity(0.8)

        let detailLine: String = {
            if wasCorrect {
                var parts: [String] = []
                if let outcome, outcome.xpGained > 0 {
                    parts.append("+\(outcome.xpGained) XP")
                }
                if let outcome, outcome.comboBonusXp > 0 {
                    parts.append("\(store.flashStreak.currentAnswerStreak)x streak (+\(outcome.comboBonusXp))")
                }
                if let outcome, outcome.justCompletedDailyGoal {
                    parts.append("Daily goal met (+\(outcome.dailyGoalBonusXp) XP)")
                }
                return parts.joined(separator: " · ")
            } else {
                return "Answer: \(card.formattedTranslit(for: translitModel)) (\(card.gardinerCode)) · Queued for end-of-session review"
            }
        }()

        let feedbackTitle: String = {
            if wasCorrect { return "Correct" }
            return lastAnswerTimedOut ? "Time's Up" : "Incorrect"
        }()

        let feedbackIcon: String = {
            if wasCorrect { return "checkmark.circle.fill" }
            return lastAnswerTimedOut ? "clock.badge.exclamationmark" : "xmark.circle.fill"
        }()

        return HStack(spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: feedbackIcon)
                    .font(.system(size: 16))
                    .foregroundStyle(iconColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(feedbackTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    if !detailLine.isEmpty {
                        Text(detailLine)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }

            Spacer(minLength: 8)

            Button {
                store.filterBySign(card.gardinerCode)
            } label: {
                Label("Words", systemImage: "book")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Find dictionary words containing \(card.gardinerCode)")

            Button {
                advanceQuizCard()
            } label: {
                HStack(spacing: 6) {
                    Text(nextButtonTitle)
                    Text("Space")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.white.opacity(0.18))
                        )
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.prominentButtonTint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(AppTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(washColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(borderColor, lineWidth: 1)
                )
        )
    }

    private var cardTimerBarView: some View {
        let total = Double(clampedTimerSeconds)
        let remaining = max(0, min(total, cardRemainingSeconds))
        let fraction = total > 0 ? (remaining / total) : 0
        let isUrgent = remaining <= min(3.0, total * 0.30)
        let barColor: Color = {
            if lastAnswerTimedOut || remaining <= 0 {
                return Color.red.opacity(0.80)
            }
            if isUrgent {
                return Color.orange.opacity(0.85)
            }
            return AppTheme.slateAccent
        }()
        let secondsDisplay = Int(ceil(remaining))
        let isPaused = !isQuizRevealed && !isCardTimerRunning

        return HStack(spacing: 10) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppTheme.subtleBorder.opacity(0.55))
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(0, geo.size.width * fraction))
                }
            }
            .frame(height: 4.5)

            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 10.5, weight: .medium))
                if lastAnswerTimedOut {
                    Text("Time's up")
                        .font(.system(size: 11, weight: .semibold))
                } else {
                    Text("\(secondsDisplay)s")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .contentTransition(.numericText())
                    if isPaused {
                        Text("· Paused")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .foregroundStyle((lastAnswerTimedOut || isUrgent) ? barColor : .secondary)
            .fixedSize()
        }
        .padding(.horizontal, 2)
    }

    private func promptCardView(card: FlashLiteral, showAnswerInfo: Bool, showPromptGlyph: Bool) -> some View {
        let tileBg = AppTheme.resolvedGlyphTileBackground(useColor: useColorHieroglyphs, colorScheme: colorScheme)
        let tileInk = AppTheme.resolvedGlyphInkColor(useColor: useColorHieroglyphs, colorScheme: colorScheme)
        let _ = hieroFontChoice
        let badgeTitle = (selectedScope == .allMixed && !showAnswerInfo) ? "Mixed Deck" : card.category.title

        return VStack(spacing: 14) {
            HStack {
                Text(badgeTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(AppTheme.slateAccent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(AppTheme.slateAccent.opacity(0.12)))

                if showAnswerInfo {
                    Text(card.gardinerCode)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(AppTheme.glyphTileBackground))
                }

                Spacer()

                if card.totalAttempts > 0, let acc = card.accuracy {
                    Text("\(Int((acc * 100).rounded()))% (\(card.correctCount)/\(card.totalAttempts))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            if showPromptGlyph {
                HieroGlyphTileView(
                    glyph: card.glyph,
                    code: card.gardinerCode,
                    size: max(68, glyphScale.detailFontSize * 1.45),
                    signLookup: store.signCache,
                    monochromeColor: tileInk
                )
                .frame(height: 118)
                .padding(.horizontal, 30)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tileBg)
                )
            } else {
                VStack(spacing: 6) {
                    Text(card.formattedTranslit(for: translitModel))
                        .font(.system(size: 42, weight: .bold, design: .serif))
                        .foregroundStyle(.primary)
                    Text("Select matching hieroglyph")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(height: 118)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.glyphTileBackground)
                )
            }

            if showAnswerInfo {
                VStack(spacing: 6) {
                    if showPromptGlyph {
                        Text(card.formattedTranslit(for: translitModel))
                            .font(.system(size: 24, weight: .bold, design: .serif))
                            .foregroundStyle(.primary)
                    } else {
                        HieroGlyphTileView(
                            glyph: card.glyph,
                            code: card.gardinerCode,
                            size: 46,
                            signLookup: store.signCache,
                            monochromeColor: tileInk
                        )
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(tileBg)
                        )
                    }

                    if !card.description.isEmpty {
                        Text("\(card.gardinerCode) · \(card.description)")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.subtleBorder, lineWidth: 1)
                )
        )
    }

    private func quizChoiceButton(index: Int, choice: FlashLiteral, target: FlashLiteral) -> some View {
        let tileBg = AppTheme.resolvedGlyphTileBackground(useColor: useColorHieroglyphs, colorScheme: colorScheme)
        let tileInk = AppTheme.resolvedGlyphInkColor(useColor: useColorHieroglyphs, colorScheme: colorScheme)
        let isCorrectChoice = choice.id == target.id
        let isSelectedChoice = selectedChoiceId == choice.id

        let borderColor: Color = {
            guard isQuizRevealed else { return AppTheme.subtleBorder }
            if isCorrectChoice { return Color.green.opacity(0.65) }
            if isSelectedChoice { return Color.red.opacity(0.6) }
            return AppTheme.subtleBorder
        }()

        let fillColor: Color = {
            guard isQuizRevealed else { return AppTheme.cardBackground }
            if isCorrectChoice { return Color.green.opacity(0.09) }
            if isSelectedChoice { return Color.red.opacity(0.08) }
            return AppTheme.cardBackground
        }()

        let keycapTextColor: Color = {
            guard isQuizRevealed else { return .secondary }
            if isCorrectChoice { return Color.green.opacity(0.85) }
            if isSelectedChoice { return Color.red.opacity(0.8) }
            return .secondary.opacity(0.6)
        }()

        return Button {
            selectQuizChoice(choice, target: target)
        } label: {
            ZStack(alignment: .topLeading) {
                VStack(spacing: 6) {
                    if direction == .hieroToTranslit {
                        Text(choice.formattedTranslit(for: translitModel))
                            .font(.system(size: 22, weight: .semibold, design: .serif))
                            .foregroundStyle(.primary)
                    } else {
                        HieroGlyphTileView(
                            glyph: choice.glyph,
                            code: choice.gardinerCode,
                            size: 40,
                            signLookup: store.signCache,
                            monochromeColor: tileInk
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(tileBg)
                        )
                    }

                    if isQuizRevealed {
                        Text("\(choice.gardinerCode) · \(choice.description)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 74)
                .padding(.horizontal, 26)
                .padding(.vertical, 10)

                Text("\(index + 1)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(keycapTextColor)
                    .frame(width: 20, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(AppTheme.glyphTileBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(AppTheme.subtleBorder, lineWidth: 1)
                    )
                    .padding(8)
            }
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(fillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(borderColor, lineWidth: isQuizRevealed && (isCorrectChoice || isSelectedChoice) ? 1.5 : 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isQuizRevealed)
    }

    private var quizSummaryView: some View {
        let pct = sessionAnswered > 0 ? Int((Double(sessionCorrect) / Double(sessionAnswered) * 100).rounded()) : 0
        let missedCards = missedLiteralIds.compactMap { id in
            store.flashLiterals.first(where: { $0.id == id })
        }
        let streak = store.flashStreak

        return ScrollView {
            VStack(spacing: 18) {
                Image(systemName: pct >= 80 ? "rosette" : "checkmark.seal")
                    .font(.system(size: 40))
                    .foregroundStyle(pct >= 80 ? Color.green.opacity(0.8) : AppTheme.slateAccent)

                Text("Session Complete")
                    .font(.system(size: 22, weight: .bold))

                Text("You answered \(sessionCorrect) of \(sessionAnswered) attempts correctly (\(pct)%).")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    summaryMetricPill(
                        icon: "target",
                        tint: pct >= 80 ? Color.green.opacity(0.8) : AppTheme.slateAccent,
                        title: "Accuracy",
                        value: "\(pct)%"
                    )
                    summaryMetricPill(
                        icon: "sparkle",
                        tint: AppTheme.slateAccent,
                        title: "Session XP",
                        value: "+\(sessionXp)"
                    )
                    summaryMetricPill(
                        icon: "bolt.fill",
                        tint: sessionBestStreak >= 3 ? Color.orange.opacity(0.8) : AppTheme.slateAccent,
                        title: "Best Run",
                        value: "\(sessionBestStreak)"
                    )
                    summaryMetricPill(
                        icon: streak.goalCompletedToday ? "flame.fill" : "flame",
                        tint: streak.goalCompletedToday ? Color.orange.opacity(0.85) : .secondary,
                        title: "Goal \(streak.todayAttempts)/\(streak.dailyGoal)",
                        value: "\(streak.currentDayStreak)d"
                    )
                }

                HStack(spacing: 12) {
                    Button {
                        rebuildDeck(resetSession: true)
                    } label: {
                        Label(
                            isMixedDeckCapped ? "New \(mixedDeckLimit.maxCards ?? deck.count)-Card Mix" : "Practice Full Deck Again",
                            systemImage: "arrow.counterclockwise"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.prominentButtonTint)

                    if !missedCards.isEmpty {
                        Button {
                            deck = isShuffled ? missedCards.shuffled() : missedCards
                            currentIndex = 0
                            selectedChoiceId = nil
                            isQuizRevealed = false
                            sessionCorrect = 0
                            sessionAnswered = 0
                            sessionCurrentStreak = 0
                            sessionBestStreak = 0
                            sessionXp = 0
                            lastOutcome = nil
                            lastAnswerWasCorrect = nil
                            lastAnswerTimedOut = false
                            missedLiteralIds = []
                            isMistakeReviewPhase = false
                            mistakeReviewQueue = []
                            mistakeReviewTotal = 0
                            isSessionFinished = false
                            prepareQuizChoicesForCurrentCard()
                            resetCardTimer()
                        } label: {
                            Label("Practice \(missedCards.count) Missed Again", systemImage: "exclamationmark.arrow.circlepath")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if !missedCards.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Missed in this session")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)

                        ForEach(missedCards) { card in
                            HStack(spacing: 12) {
                                HieroGlyphTileView(
                                    glyph: card.glyph,
                                    code: card.gardinerCode,
                                    size: 28,
                                    signLookup: store.signCache,
                                    monochromeColor: AppTheme.resolvedGlyphInkColor(useColor: useColorHieroglyphs, colorScheme: colorScheme)
                                )
                                .frame(width: 44, height: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(AppTheme.resolvedGlyphTileBackground(useColor: useColorHieroglyphs, colorScheme: colorScheme))
                                )

                                Text(card.formattedTranslit(for: translitModel))
                                    .font(.system(size: 15, weight: .semibold, design: .serif))
                                    .frame(width: 68, alignment: .leading)

                                Text("\(card.gardinerCode) · \(card.description)")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(AppTheme.cardBackground)
                            )
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .frame(maxWidth: 620)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    private var slideShowContentView: some View {
        Group {
            if deck.isEmpty {
                emptyFilteredDeckView
            } else if let card = currentCard {
                ScrollView {
                    VStack(spacing: 18) {
                        HStack {
                            HStack(spacing: 6) {
                                Text("Slide \(currentIndex + 1) of \(deck.count)")
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                if isMixedDeckCapped {
                                    Text("· Smart Mix (\(filteredLiterals.count))")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary.opacity(0.85))
                                }
                            }

                            Spacer()

                            HStack(spacing: 8) {
                                Text("Delay")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                Picker("Delay", selection: $slideIntervalSeconds) {
                                    ForEach([1, 2, 3, 4, 5], id: \.self) { sec in
                                        Text("\(sec)s").tag(sec)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 68)
                            }
                        }

                        promptCardView(
                            card: card,
                            showAnswerInfo: slideRevealed,
                            showPromptGlyph: direction == .hieroToTranslit
                        )

                        HStack(spacing: 12) {
                            Button {
                                isSlidePlaying = false
                                advanceSlide(by: -1)
                            } label: {
                                Label("Previous", systemImage: "backward.fill")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                slideRevealed.toggle()
                            } label: {
                                Label(slideRevealed ? "Hide Answer" : "Reveal Answer", systemImage: slideRevealed ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                isSlidePlaying.toggle()
                            } label: {
                                Label(isSlidePlaying ? "Pause" : "Auto-Play", systemImage: isSlidePlaying ? "pause.fill" : "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.prominentButtonTint)

                            Button {
                                isSlidePlaying = false
                                advanceSlide(by: 1)
                            } label: {
                                Label("Next", systemImage: "forward.fill")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: 680)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var studyListContentView: some View {
        let items = studyListItems
        let tileBg = AppTheme.resolvedGlyphTileBackground(useColor: useColorHieroglyphs, colorScheme: colorScheme)
        let tileInk = AppTheme.resolvedGlyphInkColor(useColor: useColorHieroglyphs, colorScheme: colorScheme)

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.slateAccent)
                    TextField(
                        "Search \(selectedScope == .allMixed ? "all signs" : selectedScope.title.lowercased()) by translit, code, or sign…",
                        text: $studySearchQuery
                    )
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                    if !studySearchQuery.isEmpty {
                        Button {
                            studySearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AppTheme.cardBackground)
                )

                Toggle("Show Details", isOn: $showStudyDetails)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12.5))

                Text("\(items.count) signs")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            Divider()

            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("No matching phonetic signs")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: showStudyDetails ? 250 : 150, maximum: 320), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(items) { item in
                            Button {
                                selectedLiteralForDetail = item
                            } label: {
                                HStack(spacing: 12) {
                                    HieroGlyphTileView(
                                        glyph: item.glyph,
                                        code: item.gardinerCode,
                                        size: max(26, glyphScale.listFontSize),
                                        signLookup: store.signCache,
                                        monochromeColor: tileInk
                                    )
                                    .frame(width: 48, height: 48)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(tileBg)
                                    )

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(item.formattedTranslit(for: translitModel))
                                                .font(.system(size: 17, weight: .bold, design: .serif))
                                                .foregroundStyle(.primary)
                                            if showStudyDetails {
                                                Text(item.gardinerCode)
                                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(AppTheme.slateAccent)
                                            }
                                            Spacer()
                                            if let acc = item.accuracy {
                                                Text("\(Int((acc * 100).rounded()))%")
                                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(acc >= 0.8 ? Color.green : Color.orange)
                                            }
                                        }

                                        if showStudyDetails && !item.description.isEmpty {
                                            Text(item.description)
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }

                                        if showStudyDetails {
                                            HStack(spacing: 4) {
                                                if item.inBeginner { tierPill("Beg", tint: .green) }
                                                if item.inIntermediate { tierPill("Int", tint: .blue) }
                                                if item.inAdvanced { tierPill("Adv", tint: .purple) }
                                            }
                                        }
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(AppTheme.cardBackground)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(AppTheme.subtleBorder, lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                }
            }
        }
    }

    private func tierPill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tint.opacity(0.12)))
    }

    private var statisticsContentView: some View {
        let all = store.flashLiterals
        let practiced = all.filter { $0.totalAttempts > 0 }
        let totalCorrect = all.reduce(0) { $0 + $1.correctCount }
        let totalWrong = all.reduce(0) { $0 + $1.wrongCount }
        let totalAttempts = totalCorrect + totalWrong
        let overallAccuracy = totalAttempts > 0 ? Int((Double(totalCorrect) / Double(totalAttempts) * 100).rounded()) : 0
        let mastered = practiced.filter { ($0.accuracy ?? 0) >= 0.8 && $0.correctCount >= 2 }
        let needsReview = practiced
            .filter { ($0.accuracy ?? 1.0) < 0.8 || $0.wrongCount > 0 }
            .sorted {
                let a1 = $0.accuracy ?? 0
                let a2 = $1.accuracy ?? 0
                if a1 != a2 { return a1 < a2 }
                return $0.wrongCount > $1.wrongCount
            }

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                FlashStreakCalendarCard(
                    streak: store.flashStreak,
                    calendar: store.flashMonthCalendar,
                    onSelectGoal: { goal in
                        store.setDailyFlashGoal(goal)
                    },
                    onPreviousMonth: {
                        store.navigateFlashCalendar(byMonths: -1)
                    },
                    onNextMonth: {
                        store.navigateFlashCalendar(byMonths: 1)
                    }
                )

                FlashProgressChartCard(
                    series: store.flashProgressSeries,
                    dailyGoal: store.flashStreak.dailyGoal,
                    totalXp: store.flashStreak.totalXp
                )

                HStack(spacing: 12) {
                    statSummaryCard(title: "Cards Practiced", value: "\(practiced.count) / \(all.count)", subtitle: "Unique phonetic signs")
                    statSummaryCard(title: "Total Attempts", value: "\(totalAttempts)", subtitle: "\(totalCorrect) right · \(totalWrong) wrong")
                    statSummaryCard(title: "Overall Accuracy", value: totalAttempts > 0 ? "\(overallAccuracy)%" : "—", subtitle: "Across practiced cards")
                    statSummaryCard(title: "Mastered", value: "\(mastered.count)", subtitle: "80%+ with 2+ correct")
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Category Breakdown")
                            .font(.system(size: 15, weight: .bold))
                        Spacer()
                        if totalAttempts > 0 || store.flashStreak.totalActiveDays > 0 || store.flashStreak.bestAnswerStreak > 0 || store.flashStreak.totalXp > 0 {
                            Button("Reset All Statistics", role: .destructive) {
                                confirmResetAll = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    ForEach(LiteralCategory.allCases) { cat in
                        let catCards = all.filter { $0.category == cat }
                        let catPracticed = catCards.filter { $0.totalAttempts > 0 }.count
                        let cRight = catCards.reduce(0) { $0 + $1.correctCount }
                        let cWrong = catCards.reduce(0) { $0 + $1.wrongCount }
                        let cTotal = cRight + cWrong
                        let cAcc = cTotal > 0 ? Double(cRight) / Double(cTotal) : 0

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(cat.title)
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text("(\(catPracticed)/\(catCards.count) practiced)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(cTotal > 0 ? "\(Int((cAcc * 100).rounded()))% (\(cRight)/\(cTotal))" : "No attempts")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                if cTotal > 0 {
                                    Button("Reset") {
                                        confirmResetCategory = cat
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                            ProgressView(value: cTotal > 0 ? cAcc : 0, total: 1.0)
                                .tint(cAcc >= 0.8 ? Color.green : AppTheme.slateAccent)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AppTheme.cardBackground)
                        )
                    }
                }

                if !needsReview.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Signs Needing Review")
                            .font(.system(size: 15, weight: .bold))

                        ForEach(Array(needsReview.prefix(25))) { item in
                            HStack(spacing: 12) {
                                HieroGlyphTileView(
                                    glyph: item.glyph,
                                    code: item.gardinerCode,
                                    size: 26,
                                    signLookup: store.signCache,
                                    monochromeColor: AppTheme.resolvedGlyphInkColor(useColor: useColorHieroglyphs, colorScheme: colorScheme)
                                )
                                .frame(width: 40, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(AppTheme.resolvedGlyphTileBackground(useColor: useColorHieroglyphs, colorScheme: colorScheme))
                                )

                                Text(item.formattedTranslit(for: translitModel))
                                    .font(.system(size: 15, weight: .semibold, design: .serif))
                                    .frame(width: 68, alignment: .leading)

                                Text("\(item.gardinerCode) · \(item.description)")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                Spacer()

                                Text("\(item.correctCount)/\(item.totalAttempts) (\(Int(((item.accuracy ?? 0) * 100).rounded()))%)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color.orange)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(AppTheme.cardBackground)
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: 760)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }

    private func statSummaryCard(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AppTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(AppTheme.subtleBorder, lineWidth: 1)
                )
        )
    }

    private func summaryMetricPill(icon: String, tint: Color, title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AppTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(AppTheme.subtleBorder, lineWidth: 1)
                )
        )
    }

    private func rebuildDeck(resetSession: Bool) {
        let base = filteredLiterals
        if selectedScope == .allMixed, let limit = mixedDeckLimit.maxCards, base.count > limit {
            let picked = selectSmartMixedDeck(from: base, limit: limit)
            deck = isShuffled ? picked.shuffled() : picked.sorted { $0.sortOrder < $1.sortOrder }
        } else {
            deck = isShuffled ? base.shuffled() : base
        }
        currentIndex = 0
        slideRevealed = false
        if resetSession {
            selectedChoiceId = nil
            isQuizRevealed = false
            sessionCorrect = 0
            sessionAnswered = 0
            sessionCurrentStreak = 0
            sessionBestStreak = 0
            sessionXp = 0
            lastOutcome = nil
            lastAnswerWasCorrect = nil
            lastAnswerTimedOut = false
            missedLiteralIds = []
            isMistakeReviewPhase = false
            mistakeReviewQueue = []
            mistakeReviewTotal = 0
            isSessionFinished = false
        }
        prepareQuizChoicesForCurrentCard()
        resetCardTimer()
    }

    private func selectSmartMixedDeck(from pool: [FlashLiteral], limit: Int) -> [FlashLiteral] {
        guard limit > 0, pool.count > limit else { return pool }

        var weakPool: [FlashLiteral] = []
        var unseenPool: [FlashLiteral] = []
        var masteredPool: [FlashLiteral] = []

        for item in pool {
            if item.totalAttempts > 0 && ((item.accuracy ?? 1.0) < 0.80 || item.wrongCount >= item.correctCount) {
                weakPool.append(item)
            } else if item.totalAttempts < 2 {
                unseenPool.append(item)
            } else {
                masteredPool.append(item)
            }
        }

        let orderedWeak = weakPool
            .map { (item: $0, score: ($0.accuracy ?? 0.0) + Double.random(in: -0.08...0.08)) }
            .sorted {
                if $0.score != $1.score { return $0.score < $1.score }
                return $0.item.lastPracticedAt < $1.item.lastPracticedAt
            }
            .map(\.item)

        let zeroAttempt = unseenPool.filter { $0.totalAttempts == 0 }.shuffled()
        let singleAttempt = unseenPool.filter { $0.totalAttempts > 0 }.shuffled()
        let orderedUnseen = zeroAttempt + singleAttempt

        let orderedMastered = masteredPool
            .sorted { $0.lastPracticedAt < $1.lastPracticedAt }
            .enumerated()
            .map { idx, item in (item: item, score: Double(idx) + Double.random(in: 0...Double(max(1, masteredPool.count / 4)))) }
            .sorted { $0.score < $1.score }
            .map(\.item)

        let weakQuota = Int((Double(limit) * 0.45).rounded())
        let unseenQuota = Int((Double(limit) * 0.35).rounded())
        let masteredQuota = max(0, limit - weakQuota - unseenQuota)

        let weakTake = min(weakQuota, orderedWeak.count)
        let unseenTake = min(unseenQuota, orderedUnseen.count)
        let masteredTake = min(masteredQuota, orderedMastered.count)

        var selected: [FlashLiteral] = []
        selected.reserveCapacity(limit)
        selected.append(contentsOf: orderedWeak.prefix(weakTake))
        selected.append(contentsOf: orderedUnseen.prefix(unseenTake))
        selected.append(contentsOf: orderedMastered.prefix(masteredTake))

        if selected.count < limit {
            var spillover: [FlashLiteral] = []
            if weakTake < orderedWeak.count {
                spillover.append(contentsOf: orderedWeak.dropFirst(weakTake))
            }
            if unseenTake < orderedUnseen.count {
                spillover.append(contentsOf: orderedUnseen.dropFirst(unseenTake))
            }
            if masteredTake < orderedMastered.count {
                spillover.append(contentsOf: orderedMastered.dropFirst(masteredTake))
            }
            selected.append(contentsOf: spillover.prefix(limit - selected.count))
        }

        return selected
    }

    private func prepareQuizChoicesForCurrentCard() {
        guard let target = currentCard else {
            quizChoices = []
            return
        }

        let targetAnswerKey = answerKey(for: target)
        var pool = filteredLiterals.filter { $0.id != target.id }
        if pool.count < 3 {
            pool = categoryLiterals.filter { $0.id != target.id }
        }
        if pool.count < 3 {
            pool = store.flashLiterals.filter { $0.id != target.id }
        }

        var usedKeys: Set<String> = [targetAnswerKey]
        var distractors: [FlashLiteral] = []
        for candidate in pool.shuffled() {
            let key = answerKey(for: candidate)
            if !usedKeys.contains(key) {
                usedKeys.insert(key)
                distractors.append(candidate)
                if distractors.count == 3 {
                    break
                }
            }
        }

        quizChoices = ([target] + distractors).shuffled()
    }

    private func answerKey(for literal: FlashLiteral) -> String {
        switch direction {
        case .hieroToTranslit:
            return literal.formattedTranslit(for: translitModel)
        case .translitToHiero:
            return literal.glyph
        }
    }

    private func handleQuizKeyDown(_ event: NSEvent) -> Bool {
        guard store.selectedSection == .flashCards,
              studyMode == .quiz,
              !isSessionFinished,
              selectedLiteralForDetail == nil,
              !confirmResetAll,
              confirmResetCategory == nil,
              !showTimerPopover,
              currentCard != nil else {
            return false
        }

        let modifiers = event.modifierFlags.intersection([.command, .option, .control])
        guard modifiers.isEmpty else { return false }

        if NSApp.keyWindow?.firstResponder is NSTextView {
            return false
        }

        if !isQuizRevealed {
            let chars = event.charactersIgnoringModifiers ?? ""
            let choiceIndex: Int?
            switch chars {
            case "1": choiceIndex = 0
            case "2": choiceIndex = 1
            case "3": choiceIndex = 2
            case "4": choiceIndex = 3
            default: choiceIndex = nil
            }
            if let idx = choiceIndex, idx < quizChoices.count, let card = currentCard {
                selectQuizChoice(quizChoices[idx], target: card)
                return true
            }
            return false
        } else {
            let isReturnOrSpace = event.keyCode == 36
                || event.keyCode == 76
                || event.keyCode == 49
                || event.charactersIgnoringModifiers == "\r"
                || event.charactersIgnoringModifiers == " "
            if isReturnOrSpace {
                advanceQuizCard()
                return true
            }
            return false
        }
    }

    private func resetCardTimer() {
        cardRemainingSeconds = Double(clampedTimerSeconds)
        lastAnswerTimedOut = false
        timerCardToken += 1
    }

    private func handleCardTimeout() {
        guard !isQuizRevealed, let target = currentCard else { return }
        selectedChoiceId = nil
        isQuizRevealed = true
        sessionAnswered += 1
        sessionCurrentStreak = 0
        lastAnswerWasCorrect = false
        lastAnswerTimedOut = true
        cardRemainingSeconds = 0
        if !missedLiteralIds.contains(target.id) {
            missedLiteralIds.append(target.id)
        }
        let outcome = store.recordFlashAttempt(literalId: target.id, isCorrect: false)
        lastOutcome = outcome
        sessionXp += outcome.xpGained
        FlashSoundPlayer.shared.playForAttempt(isCorrect: false, outcome: outcome)
    }

    private func selectQuizChoice(_ choice: FlashLiteral, target: FlashLiteral) {
        guard !isQuizRevealed else { return }
        selectedChoiceId = choice.id
        isQuizRevealed = true
        sessionAnswered += 1
        let isCorrect = choice.id == target.id
        lastAnswerWasCorrect = isCorrect
        lastAnswerTimedOut = false
        if isCorrect {
            sessionCorrect += 1
            sessionCurrentStreak += 1
            sessionBestStreak = max(sessionBestStreak, sessionCurrentStreak)
        } else {
            sessionCurrentStreak = 0
            if !missedLiteralIds.contains(target.id) {
                missedLiteralIds.append(target.id)
            }
        }
        let outcome = store.recordFlashAttempt(literalId: target.id, isCorrect: isCorrect)
        lastOutcome = outcome
        sessionXp += outcome.xpGained
        FlashSoundPlayer.shared.playForAttempt(isCorrect: isCorrect, outcome: outcome)
    }

    private func revealUnknownAnswer(for target: FlashLiteral) {
        guard !isQuizRevealed else { return }
        selectedChoiceId = nil
        isQuizRevealed = true
        sessionAnswered += 1
        sessionCurrentStreak = 0
        lastAnswerWasCorrect = false
        lastAnswerTimedOut = false
        if !missedLiteralIds.contains(target.id) {
            missedLiteralIds.append(target.id)
        }
        let outcome = store.recordFlashAttempt(literalId: target.id, isCorrect: false)
        lastOutcome = outcome
        sessionXp += outcome.xpGained
        FlashSoundPlayer.shared.playForAttempt(isCorrect: false, outcome: outcome)
    }

    private func advanceQuizCard() {
        let isHighSessionAccuracy = sessionAnswered == 0 || (Double(sessionCorrect) / Double(sessionAnswered)) >= 0.80

        if isMistakeReviewPhase {
            if !mistakeReviewQueue.isEmpty {
                let completed = mistakeReviewQueue.removeFirst()
                if lastAnswerWasCorrect == false {
                    mistakeReviewQueue.append(completed)
                }
            }
            if mistakeReviewQueue.isEmpty {
                isMistakeReviewPhase = false
                isSessionFinished = true
                FlashSoundPlayer.shared.play(.sessionComplete(highAccuracy: isHighSessionAccuracy))
                return
            }
            selectedChoiceId = nil
            isQuizRevealed = false
            lastOutcome = nil
            lastAnswerWasCorrect = nil
            prepareQuizChoicesForCurrentCard()
            resetCardTimer()
            return
        }

        if currentIndex + 1 >= deck.count {
            let reviewCards = missedLiteralIds.compactMap { id in
                store.flashLiterals.first(where: { $0.id == id })
            }
            if !reviewCards.isEmpty {
                mistakeReviewQueue = isShuffled ? reviewCards.shuffled() : reviewCards
                mistakeReviewTotal = mistakeReviewQueue.count
                isMistakeReviewPhase = true
                selectedChoiceId = nil
                isQuizRevealed = false
                lastOutcome = nil
                lastAnswerWasCorrect = nil
                prepareQuizChoicesForCurrentCard()
                resetCardTimer()
                return
            }
            isSessionFinished = true
            FlashSoundPlayer.shared.play(.sessionComplete(highAccuracy: isHighSessionAccuracy))
            return
        }

        currentIndex += 1
        selectedChoiceId = nil
        isQuizRevealed = false
        lastOutcome = nil
        lastAnswerWasCorrect = nil
        prepareQuizChoicesForCurrentCard()
        resetCardTimer()
    }

    private func advanceSlide(by delta: Int) {
        guard !deck.isEmpty else { return }
        let next = (currentIndex + delta + deck.count) % deck.count
        currentIndex = next
        slideRevealed = false
    }
}

private struct FlashLiteralDetailSheet: View {
    @Environment(\.useColorHieroglyphs) private var useColorHieroglyphs
    @Environment(\.colorScheme) private var colorScheme

    let literal: FlashLiteral
    let translitModel: TransliterationModel
    let signLookup: [String: GardinerSign]
    let onClose: () -> Void
    let onFindWords: () -> Void

    var body: some View {
        let tileBg = AppTheme.resolvedGlyphTileBackground(useColor: useColorHieroglyphs, colorScheme: colorScheme)
        let tileInk = AppTheme.resolvedGlyphInkColor(useColor: useColorHieroglyphs, colorScheme: colorScheme)

        VStack(spacing: 16) {
            HStack {
                Text("\(literal.category.title) · \(literal.gardinerCode)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            HieroGlyphTileView(
                glyph: literal.glyph,
                code: literal.gardinerCode,
                size: 64,
                signLookup: signLookup,
                monochromeColor: tileInk
            )
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tileBg)
            )

            Text(literal.formattedTranslit(for: translitModel))
                .font(.system(size: 28, weight: .bold, design: .serif))

            if !literal.description.isEmpty {
                Text(literal.description)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 6) {
                ForEach(literal.levelBadges, id: \.self) { badge in
                    Text(badge)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AppTheme.slateAccent.opacity(0.14)))
                        .foregroundStyle(AppTheme.slateAccent)
                }
            }

            if literal.totalAttempts > 0, let acc = literal.accuracy {
                Text("Practice accuracy: \(Int((acc * 100).rounded()))% (\(literal.correctCount) / \(literal.totalAttempts))")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 10) {
                Button("Close", action: onClose)
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)

                Button(action: onFindWords) {
                    Label("Words with \(literal.gardinerCode)", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.prominentButtonTint)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
