import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: HieroDictStore
    @AppStorage("glyphScale") private var glyphScaleRaw: String = GlyphScale.medium.rawValue
    @AppStorage("themePreference") private var themePreferenceRaw: String = ThemePreference.system.rawValue
    @AppStorage("enableWindowBlur") private var enableWindowBlur: Bool = false
    @AppStorage("transliterationModel") private var transliterationModelRaw: String = TransliterationModel.british.rawValue
    @AppStorage("showPronunciation") private var showPronunciation: Bool = false
    @AppStorage(FlashSoundPlayer.enabledKey) private var flashSoundsEnabled: Bool = true
    @AppStorage(FlashSoundPlayer.volumeKey) private var flashSoundVolume: Double = 0.65
    @AppStorage(FlashSoundPlayer.styleKey) private var flashSoundStyleRaw: String = FlashSoundStyle.warm.rawValue
    @AppStorage("flashTimerEnabled") private var flashTimerEnabled: Bool = false
    @AppStorage("flashTimerSeconds") private var flashTimerSeconds: Int = 10

    private var selectedSoundStyle: FlashSoundStyle {
        FlashSoundStyle(rawValue: flashSoundStyleRaw) ?? .warm
    }

    private var clampedTimerSeconds: Int {
        min(30, max(3, flashTimerSeconds))
    }

    private var timerSliderBinding: Binding<Double> {
        Binding(
            get: { Double(clampedTimerSeconds) },
            set: { flashTimerSeconds = min(30, max(3, Int($0.rounded()))) }
        )
    }

    @State private var clearedBannerVisible = false
    @State private var clearedTask: Task<Void, Never>? = nil

    var body: some View {
        Form {
            Section("Hieroglyph Rendering & Font") {
                Toggle(isOn: $store.useColorHieroglyphs) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Colored Hieroglyphs")
                        Text("Display polychrome painted hieroglyphs when available; falls back to font.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Picker("Fallback / Monochrome Font", selection: $store.hieroFontChoice) {
                    ForEach(HieroFontChoice.allCases) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .pickerStyle(.menu)
            }

            Section("Transliteration & Pronunciation") {
                Picker("Transliteration Model", selection: $transliterationModelRaw) {
                    ForEach(TransliterationModel.allCases) { model in
                        Text(model.rawValue).tag(model.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Toggle(isOn: $showPronunciation) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Schematic Pronunciation")
                        Text("Show an Egyptological pronunciation guide beside transliterations.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Hieroglyph Size") {
                Picker("Display Scale", selection: $glyphScaleRaw) {
                    ForEach(GlyphScale.allCases) { scale in
                        Text(scale.rawValue).tag(scale.rawValue)
                    }
                }
                .pickerStyle(.menu)
            }

            Section("Appearance") {
                Picker("Theme", selection: $themePreferenceRaw) {
                    ForEach(ThemePreference.allCases) { pref in
                        Text(pref.rawValue).tag(pref.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Toggle(isOn: $enableWindowBlur) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Window Blur / Translucency")
                        Text("Off by default for maximum text and hieroglyph clarity.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Flash Cards Timer") {
                Toggle(isOn: $flashTimerEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Per-Card Countdown Timer")
                        Text("Count unanswered flash cards as incorrect when time runs out.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("Time Limit") {
                    HStack(spacing: 8) {
                        Slider(value: timerSliderBinding, in: 3...30, step: 1)
                            .frame(width: 140)
                        Text("\(clampedTimerSeconds)s")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                .disabled(!flashTimerEnabled)
            }

            Section("Flash Cards Audio") {
                Toggle(isOn: $flashSoundsEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Achievement & Feedback Sounds")
                        Text("Play subtle chimes for answers, combo streaks, daily goals, and finished sessions.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Picker("Sound Style", selection: $flashSoundStyleRaw) {
                    ForEach(FlashSoundStyle.allCases) { style in
                        Text(style.rawValue).tag(style.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .disabled(!flashSoundsEnabled)

                Text(selectedSoundStyle.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LabeledContent("Volume") {
                    HStack(spacing: 8) {
                        Slider(value: $flashSoundVolume, in: 0.1...1.0)
                            .frame(width: 140)
                        Text("\(Int((flashSoundVolume * 100).rounded()))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                .disabled(!flashSoundsEnabled)

                HStack(spacing: 8) {
                    Text("Preview")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Correct") {
                        FlashSoundPlayer.shared.play(.correct, ignoreEnabledFlag: true, styleOverride: selectedSoundStyle, volumeOverride: flashSoundVolume)
                    }
                    .controlSize(.small)
                    Button("Combo") {
                        FlashSoundPlayer.shared.play(.combo, ignoreEnabledFlag: true, styleOverride: selectedSoundStyle, volumeOverride: flashSoundVolume)
                    }
                    .controlSize(.small)
                    Button("Daily Goal") {
                        FlashSoundPlayer.shared.play(.dailyGoal, ignoreEnabledFlag: true, styleOverride: selectedSoundStyle, volumeOverride: flashSoundVolume)
                    }
                    .controlSize(.small)
                }
            }

            Section("SQLite Database") {
                LabeledContent("Entries") {
                    Text("\(store.allEntries.count) Middle Egyptian words")
                }
                LabeledContent("Gardiner Signs") {
                    Text("\(store.totalSignCount) signs")
                }
                HStack {
                    Button("Clear All Bookmarked Words", role: .destructive) {
                        store.clearAllFavorites()
                        clearedTask?.cancel()
                        clearedBannerVisible = true
                        clearedTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2.0))
                            guard !Task.isCancelled else { return }
                            clearedBannerVisible = false
                        }
                    }
                    if clearedBannerVisible {
                        Text("Saved bookmarks cleared")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
        .onDisappear {
            clearedTask?.cancel()
        }
    }
}
