import SwiftUI

struct HieroEntry: Identifiable, Hashable {
    let id: Int
    let mdc: String
    let glyph: String
    let translit: String
    let translitRaw: String
    let translation: String
    let meaning: String
    let pos: String
    let gardinerCodes: [String]
    var isFavorite: Bool

    var displayTranslit: String {
        translit.isEmpty ? translitRaw : translit
    }

    func formattedTranslit(for model: TransliterationModel) -> String {
        let base = translit.isEmpty ? translitRaw : translit
        switch model {
        case .british:
            return base
        case .european:
            return base
                .replacingOccurrences(of: "ỉ", with: "j")
                .replacingOccurrences(of: "ḳ", with: "q")
        case .computer:
            if !translitRaw.isEmpty {
                return translitRaw
            }
            let asciiMap: [Character: Character] = [
                "ꜣ": "A", "ỉ": "i", "ꜥ": "a", "ḥ": "H", "ḫ": "x",
                "ẖ": "X", "š": "S", "ḳ": "q", "ṯ": "T", "ḏ": "D"
            ]
            return String(base.map { asciiMap[$0] ?? $0 })
        }
    }

    func schematicPronunciation() -> String {
        let source = translit.isEmpty ? translitRaw : translit
        guard !source.isEmpty else { return "" }

        var output = ""
        var token = ""

        func flushToken() {
            guard !token.isEmpty else { return }
            let chars = Array(token)
            token.removeAll(keepingCapacity: true)
            var units: [(text: String, isVowel: Bool)] = []
            let vowelsNext: Set<Character> = ["ꜣ", "ꜥ", "ỉ", "i", "y", "A", "a"]

            for i in chars.indices {
                let ch = chars[i]
                if ch == "2" || ch == "3" || ch == "^" { continue }
                switch ch {
                case "ꜣ", "ꜥ", "A", "a":
                    units.append(("a", true))
                case "ỉ", "i":
                    units.append(("i", true))
                case "y":
                    units.append(("y", true))
                case "w":
                    let nextChar: Character? = (i + 1 < chars.count) ? chars[i + 1] : nil
                    if (nextChar.map { vowelsNext.contains($0) } ?? false) || (i == 0 && chars.count > 1) {
                        units.append(("w", false))
                    } else {
                        units.append(("u", true))
                    }
                case "ḥ", "H":
                    units.append(("h", false))
                case "ḫ", "x", "ẖ", "X":
                    units.append(("kh", false))
                case "š", "S":
                    units.append(("sh", false))
                case "ḳ", "q":
                    units.append(("k", false))
                case "ṯ", "T":
                    units.append(("tj", false))
                case "ḏ", "D":
                    units.append(("dj", false))
                default:
                    if ch.isLetter {
                        units.append((String(ch).lowercased(), false))
                    }
                }
            }

            let sonorants: Set<String> = ["n", "m", "r"]
            for i in units.indices {
                let cur = units[i]
                output += cur.text
                if !cur.isVowel && i + 1 < units.count {
                    let nxt = units[i + 1]
                    if !nxt.isVowel {
                        let prevIsVowel = i > 0 && units[i - 1].isVowel
                        let isSonorantCoda = prevIsVowel &&
                            sonorants.contains(cur.text) &&
                            !sonorants.contains(nxt.text) &&
                            i + 1 == units.count - 1
                        if !isSonorantCoda {
                            output += "e"
                        }
                    }
                }
            }
        }

        for ch in source {
            if ch.isWhitespace || ch == "-" || ch == "." || ch == "/" || ch == "," {
                flushToken()
                output.append(ch)
            } else {
                token.append(ch)
            }
        }
        flushToken()
        return output
    }
}

enum TransliterationModel: String, CaseIterable, Identifiable {
    case british = "British (Allen)"
    case european = "European (Continental)"
    case computer = "Computer (MdC ASCII)"

    var id: String { rawValue }
}

struct GardinerSign: Identifiable, Hashable {
    let code: String
    let categoryCode: String
    let glyph: String
    let name: String
    let meaning: String
    let num: Int

    var id: String { code }
}

struct GardinerCategory: Identifiable, Hashable {
    let code: String
    let title: String
    let description: String
    let count: Int
    let sortOrder: Int
    let signs: [GardinerSign]

    var id: String { code }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case search = "Search"
    case dictionary = "Dictionary"
    case signList = "Sign List"
    case pharaohs = "Pharaohs"
    case flashCards = "Flash Cards"
    case about = "About"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .search: return "magnifyingglass"
        case .dictionary: return "book.closed"
        case .signList: return "square.grid.2x2"
        case .pharaohs: return "crown"
        case .flashCards: return "rectangle.on.rectangle.angled"
        case .about: return "info.circle"
        }
    }
}

enum PharaohTitularyType: String, CaseIterable, Identifiable, Hashable {
    case horus = "HORUS"
    case nebti = "NEBTI"
    case goldenHorus = "GOLDEN_HORUS"
    case prenomen = "PRENOMEN"
    case nomen = "NOMEN"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .horus: return "Horus Name"
        case .nebti: return "Nebty (Two Ladies)"
        case .goldenHorus: return "Golden Horus"
        case .prenomen: return "Prenomen (Throne)"
        case .nomen: return "Nomen (Birth)"
        }
    }

    var shortLabel: String {
        switch self {
        case .horus: return "Horus"
        case .nebti: return "Nebty"
        case .goldenHorus: return "Golden Horus"
        case .prenomen: return "Prenomen"
        case .nomen: return "Nomen"
        }
    }

    var sortOrder: Int {
        switch self {
        case .horus: return 0
        case .nebti: return 1
        case .goldenHorus: return 2
        case .prenomen: return 3
        case .nomen: return 4
        }
    }
}

struct PharaohKingdom: Identifiable, Hashable {
    let id: Int
    let name: String
    let dateStart: Int
    let dateEnd: Int
    let sortOrder: Int

    var dateRangeLabel: String {
        guard dateStart > 0 else { return "" }
        return "\(dateStart)–\(dateEnd) BC"
    }
}

struct PharaohDynasty: Identifiable, Hashable {
    let id: String
    let kingdomId: Int
    let name: String
    let dateStart: Int
    let dateEnd: Int
    let sortOrder: Int

    var dateRangeLabel: String {
        guard dateStart > 0 else { return "" }
        return "\(dateStart)–\(dateEnd) BC"
    }
}

enum RoyalEnclosureKind: String, CaseIterable, Identifiable, Hashable {
    case cartouche = "Shenu Cartouche"
    case serekh = "Serekh Palace"
    case open = "Open Protocol"

    var id: String { rawValue }
}

enum CartoucheDisplayLayout: String, CaseIterable, Identifiable, Hashable {
    case epigraphic = "Epigraphic"
    case vertical = "Vertical"
    case rtl = "RTL"
    case linear = "Linear"

    var id: String { rawValue }
}

struct PharaohCartouche: Identifiable, Hashable {
    let id: Int
    let pharaohId: String
    let nameType: PharaohTitularyType
    let transliteration: String
    let mdcRaw: String
    let mdcNormalized: String
    let isVariant: Bool
    let signCodes: [String]

    var enclosureKind: RoyalEnclosureKind {
        if mdcNormalized.contains("<S-") || mdcNormalized.contains("<h-") {
            return .serekh
        }
        if mdcNormalized.contains("<-") {
            return .cartouche
        }
        return .open
    }

    var hasRotationOrMirrorModifiers: Bool {
        mdcNormalized.contains("\\R") || mdcNormalized.contains("\\H")
    }

    var hasScalingModifiers: Bool {
        mdcNormalized.range(of: "\\\\[0-9]", options: .regularExpression) != nil
    }

    var hasDamageOrLacuna: Bool {
        mdcNormalized.contains("#") || mdcNormalized.contains("//") || mdcNormalized.contains("h/")
    }
}

struct Pharaoh: Identifiable, Hashable {
    let id: String
    let kingdomId: Int
    let dynastyId: String
    let name: String
    let altNames: String
    let horusTranslit: String
    let nebtiTranslit: String
    let goldenHorusTranslit: String
    let prenomenTranslit: String
    let nomenTranslit: String
    let sortOrder: Int
    let cartouches: [PharaohCartouche]

    var primaryCartouche: PharaohCartouche? {
        cartouches.first { !$0.isVariant && $0.nameType == .prenomen }
            ?? cartouches.first { !$0.isVariant && $0.nameType == .nomen }
            ?? cartouches.first { !$0.isVariant }
            ?? cartouches.first
    }
}

struct CartoucheSignFrequency: Identifiable, Hashable {
    let code: String
    let count: Int
    let sign: GardinerSign?

    var id: String { code }
}

enum DictionaryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case favorites = "Favorites"
    case nouns = "Nouns"
    case verbs = "Verbs"
    case adjectives = "Adjectives"
    case biliteral = "2-lit"

    var id: String { rawValue }
}

enum GlyphScale: String, CaseIterable, Identifiable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"

    var id: String { rawValue }

    var listFontSize: CGFloat {
        switch self {
        case .small: return 22
        case .medium: return 28
        case .large: return 34
        }
    }

    var detailFontSize: CGFloat {
        switch self {
        case .small: return 44
        case .medium: return 56
        case .large: return 68
        }
    }
}

enum ThemePreference: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum HieroFontChoice: String, CaseIterable, Identifiable {
    case uniHieroglyphica = "UniHieroglyphica"
    case notoSans = "Noto Sans"
    case abydos = "Abydos"

    var id: String { rawValue }

    var resourceFileName: String {
        switch self {
        case .uniHieroglyphica: return "UniHieroglyphica"
        case .notoSans: return "NotoSansEgyptianHieroglyphs-Regular"
        case .abydos: return "abydos_r"
        }
    }

    var fallbackPostScriptName: String {
        switch self {
        case .uniHieroglyphica: return "UniHieroglyphica-Regular"
        case .notoSans: return "NotoSansEgyptianHieroglyphs-Regular"
        case .abydos: return "Abydos"
        }
    }

    var cadratReferenceHeight: CGFloat {
        switch self {
        case .uniHieroglyphica: return 94.0
        case .notoSans: return 106.0
        case .abydos: return 94.0
        }
    }
}

struct TranslitGuideItem: Identifiable {
    let symbol: String
    let sign: String
    let description: String

    var id: String { symbol }

    static let allItems: [TranslitGuideItem] = [
        TranslitGuideItem(symbol: "ꜣ", sign: "G1 (vulture)", description: "Glottal stop, 'alef'"),
        TranslitGuideItem(symbol: "ỉ", sign: "M17 (reed)", description: "Yodh / i sound"),
        TranslitGuideItem(symbol: "ꜥ", sign: "D36 (arm)", description: "Voiced pharyngeal, 'ayin'"),
        TranslitGuideItem(symbol: "w", sign: "G43 (quail)", description: "W or u sound"),
        TranslitGuideItem(symbol: "b", sign: "D58 (foot)", description: "Standard b sound"),
        TranslitGuideItem(symbol: "p", sign: "Q3 (stool)", description: "Standard p sound"),
        TranslitGuideItem(symbol: "f", sign: "I9 (viper)", description: "Standard f sound"),
        TranslitGuideItem(symbol: "m", sign: "G17 (owl)", description: "Standard m sound"),
        TranslitGuideItem(symbol: "n", sign: "N35 (water)", description: "Standard n sound"),
        TranslitGuideItem(symbol: "r", sign: "D21 (mouth)", description: "Standard r sound"),
        TranslitGuideItem(symbol: "h", sign: "O4 (shelter)", description: "Standard English h"),
        TranslitGuideItem(symbol: "ḥ", sign: "V28 (wick)", description: "Emphatic pharyngeal h"),
        TranslitGuideItem(symbol: "ḫ", sign: "Aa1 (placenta)", description: "Velar fricative, German 'ch' in Bach"),
        TranslitGuideItem(symbol: "ẖ", sign: "F32 (belly)", description: "Palatal fricative, German 'ch' in Ich"),
        TranslitGuideItem(symbol: "s / z", sign: "S29 / O34", description: "s or z sound"),
        TranslitGuideItem(symbol: "š", sign: "N37 (pool)", description: "Sh sound as in 'ship'"),
        TranslitGuideItem(symbol: "ḳ", sign: "N29 (hill)", description: "Uvular voiceless plosive, 'q'"),
        TranslitGuideItem(symbol: "k", sign: "V31 (basket)", description: "Standard k sound"),
        TranslitGuideItem(symbol: "g", sign: "W11 (stand)", description: "Standard g sound"),
        TranslitGuideItem(symbol: "t", sign: "X1 (loaf)", description: "Standard t sound"),
        TranslitGuideItem(symbol: "ṯ", sign: "V13 (tether)", description: "Tch sound as in 'church'"),
        TranslitGuideItem(symbol: "d", sign: "D46 (hand)", description: "Standard d sound"),
        TranslitGuideItem(symbol: "ḏ", sign: "I10 (cobra)", description: "Dj sound as in 'judge'")
    ]
}

enum SignShapeFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case person = "Person"
    case animal = "Animal"
    case bird = "Bird"
    case tall = "Tall"
    case wide = "Wide"
    case square = "Square"
    case ligatures = "Ligatures"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .person: return "person.fill"
        case .animal: return "hare.fill"
        case .bird: return "bird.fill"
        case .tall: return "rectangle.portrait"
        case .wide: return "rectangle"
        case .square: return "circle"
        case .ligatures: return "square.stack.3d.up"
        }
    }
}

struct EgyptianPeriodItem: Identifiable {
    let name: String
    let dynasties: String

    var id: String { name }

    static let allPeriods: [EgyptianPeriodItem] = [
        EgyptianPeriodItem(name: "Pre-dynastic", dynasties: "Predynastic Cultures"),
        EgyptianPeriodItem(name: "Early Dynastic", dynasties: "Dynasties I – II"),
        EgyptianPeriodItem(name: "Old Kingdom", dynasties: "Dynasties III – VI"),
        EgyptianPeriodItem(name: "First Intermediate Period", dynasties: "Dynasties VII – XI"),
        EgyptianPeriodItem(name: "Middle Kingdom", dynasties: "Dynasties XI – XII"),
        EgyptianPeriodItem(name: "Second Intermediate Period", dynasties: "Dynasties XIII – XVII"),
        EgyptianPeriodItem(name: "New Kingdom", dynasties: "Dynasties XVIII – XX"),
        EgyptianPeriodItem(name: "Third Intermediate Period", dynasties: "Dynasties XXI – XXV"),
        EgyptianPeriodItem(name: "Late Period", dynasties: "Dynasties XXVI – XXXI"),
        EgyptianPeriodItem(name: "Ptolemaic Period", dynasties: "Macedonian · Greek (Ptolemaic)"),
        EgyptianPeriodItem(name: "Roman Period", dynasties: "Roman Imperial")
    ]
}

enum LiteralCategory: String, CaseIterable, Identifiable, Hashable {
    case uniliteral = "uniliteral"
    case biliteral = "biliteral"
    case triliteral = "triliteral"
    case multiliteral = "multiliteral"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .uniliteral: return "Uniliterals"
        case .biliteral: return "Biliterals"
        case .triliteral: return "Triliterals"
        case .multiliteral: return "Multiliterals"
        }
    }

    var shortTitle: String {
        switch self {
        case .uniliteral: return "1-Lit"
        case .biliteral: return "2-Lit"
        case .triliteral: return "3-Lit"
        case .multiliteral: return "Multi"
        }
    }

    var subtitle: String {
        switch self {
        case .uniliteral: return "Single-consonant alphabet signs"
        case .biliteral: return "Two-consonant phonetic signs"
        case .triliteral: return "Three-consonant phonetic signs"
        case .multiliteral: return "Complex multi-consonant signs"
        }
    }
}

enum FlashLevel: String, CaseIterable, Identifiable, Hashable {
    case all = "All"
    case beginner = "Beginner"
    case intermediate = "Intermediate"
    case advanced = "Advanced"

    var id: String { rawValue }
}

enum FlashQuizDirection: String, CaseIterable, Identifiable, Hashable {
    case hieroToTranslit = "Hieroglyph → Translit"
    case translitToHiero = "Translit → Hieroglyph"

    var id: String { rawValue }
}

enum FlashStudyMode: String, CaseIterable, Identifiable, Hashable {
    case quiz = "Flash Cards"
    case slideShow = "Slide Show"
    case studyList = "Study List"
    case statistics = "Statistics"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .quiz: return "square.stack.3d.up"
        case .slideShow: return "play.rectangle"
        case .studyList: return "list.bullet.rectangle"
        case .statistics: return "chart.bar"
        }
    }
}

struct FlashLiteral: Identifiable, Hashable {
    let id: Int
    let category: LiteralCategory
    let gardinerCode: String
    let glyph: String
    let translitRaw: String
    let translit: String
    let description: String
    let inBeginner: Bool
    let inIntermediate: Bool
    let inAdvanced: Bool
    let sortOrder: Int
    var correctCount: Int
    var wrongCount: Int
    var lastPracticedAt: Double

    var totalAttempts: Int {
        correctCount + wrongCount
    }

    var accuracy: Double? {
        guard totalAttempts > 0 else { return nil }
        return Double(correctCount) / Double(totalAttempts)
    }

    func matchesLevel(_ level: FlashLevel) -> Bool {
        switch level {
        case .all: return true
        case .beginner: return inBeginner
        case .intermediate: return inIntermediate
        case .advanced: return inAdvanced
        }
    }

    func formattedTranslit(for model: TransliterationModel) -> String {
        let base = translit.isEmpty ? translitRaw : translit
        switch model {
        case .british:
            return base
        case .european:
            return base
                .replacingOccurrences(of: "ỉ", with: "j")
                .replacingOccurrences(of: "ḳ", with: "q")
        case .computer:
            if !translitRaw.isEmpty {
                return translitRaw
            }
            let asciiMap: [Character: Character] = [
                "ꜣ": "A", "ỉ": "i", "ꜥ": "a", "ḥ": "H", "ḫ": "x",
                "ẖ": "X", "š": "S", "ḳ": "q", "ṯ": "T", "ḏ": "D"
            ]
            return String(base.map { asciiMap[$0] ?? $0 })
        }
    }

    var levelBadges: [String] {
        var badges: [String] = []
        if inBeginner { badges.append("Beginner") }
        if inIntermediate { badges.append("Intermediate") }
        if inAdvanced { badges.append("Advanced") }
        return badges
    }
}

enum FlashDeckScope: Hashable, Identifiable, CaseIterable {
    case allMixed
    case uniliteral
    case biliteral
    case triliteral
    case multiliteral

    var id: String {
        switch self {
        case .allMixed: return "all_mixed"
        case .uniliteral: return LiteralCategory.uniliteral.rawValue
        case .biliteral: return LiteralCategory.biliteral.rawValue
        case .triliteral: return LiteralCategory.triliteral.rawValue
        case .multiliteral: return LiteralCategory.multiliteral.rawValue
        }
    }

    var title: String {
        switch self {
        case .allMixed: return "All Mixed"
        case .uniliteral: return LiteralCategory.uniliteral.title
        case .biliteral: return LiteralCategory.biliteral.title
        case .triliteral: return LiteralCategory.triliteral.title
        case .multiliteral: return LiteralCategory.multiliteral.title
        }
    }

    var category: LiteralCategory? {
        switch self {
        case .allMixed: return nil
        case .uniliteral: return .uniliteral
        case .biliteral: return .biliteral
        case .triliteral: return .triliteral
        case .multiliteral: return .multiliteral
        }
    }

    func matches(_ literal: FlashLiteral) -> Bool {
        guard let category else { return true }
        return literal.category == category
    }
}

enum FlashMixedDeckLimit: Int, CaseIterable, Identifiable, Hashable {
    case limit20 = 20
    case limit30 = 30
    case limit50 = 50
    case limit100 = 100
    case all = 0

    var id: Int { rawValue }

    var maxCards: Int? {
        self == .all ? nil : rawValue
    }

    var shortLabel: String {
        self == .all ? "All" : "\(rawValue) cards"
    }

    var menuLabel: String {
        self == .all ? "All signs" : "\(rawValue) cards"
    }
}

struct FlashDayActivity: Identifiable, Hashable, Sendable {
    let dayKey: String
    let weekdayLabel: String
    let attempts: Int
    let correctCount: Int
    let xpEarned: Int
    let goalTarget: Int
    let goalMet: Bool
    let isToday: Bool

    var id: String { dayKey }
    var isCompleted: Bool { goalMet }
    var hasPractice: Bool { attempts > 0 }
}

struct FlashCalendarDay: Identifiable, Hashable, Sendable {
    let id: String
    let dayKey: String
    let dayNumber: Int
    let isInMonth: Bool
    let isToday: Bool
    let isFuture: Bool
    let attempts: Int
    let correctCount: Int
    let xpEarned: Int
    let goalTarget: Int
    let goalMet: Bool

    var hasPractice: Bool { attempts > 0 }
}

struct FlashMonthCalendar: Hashable, Sendable {
    let year: Int
    let month: Int
    let title: String
    let days: [FlashCalendarDay]
    let goalMetDays: Int
    let practicedDays: Int
    let totalAttempts: Int
    let totalXp: Int
    let canNavigateForward: Bool

    static let empty = FlashMonthCalendar(
        year: 2026,
        month: 1,
        title: "",
        days: [],
        goalMetDays: 0,
        practicedDays: 0,
        totalAttempts: 0,
        totalXp: 0,
        canNavigateForward: false
    )
}

struct FlashStreakSummary: Hashable, Sendable {
    static let goalOptions: [Int] = [10, 20, 30, 50]
    static let defaultDailyGoal: Int = 20

    let currentDayStreak: Int
    let bestDayStreak: Int
    let dailyGoal: Int
    let goalCompletedToday: Bool
    let practicedToday: Bool
    let todayAttempts: Int
    let todayCorrect: Int
    let todayXp: Int
    let totalXp: Int
    let currentAnswerStreak: Int
    let bestAnswerStreak: Int
    let totalGoalDays: Int
    let totalActiveDays: Int
    let lastBrokenStreak: Int
    let recentDays: [FlashDayActivity]

    var isStreakBroken: Bool {
        currentDayStreak == 0 && !goalCompletedToday && lastBrokenStreak > 0
    }

    var isStreakAtRisk: Bool {
        currentDayStreak > 0 && !goalCompletedToday
    }

    var todayProgress: Double {
        guard dailyGoal > 0 else { return 0 }
        return min(1.0, Double(todayAttempts) / Double(dailyGoal))
    }

    var remainingForDailyGoal: Int {
        max(0, dailyGoal - todayAttempts)
    }

    static let empty = FlashStreakSummary(
        currentDayStreak: 0,
        bestDayStreak: 0,
        dailyGoal: defaultDailyGoal,
        goalCompletedToday: false,
        practicedToday: false,
        todayAttempts: 0,
        todayCorrect: 0,
        todayXp: 0,
        totalXp: 0,
        currentAnswerStreak: 0,
        bestAnswerStreak: 0,
        totalGoalDays: 0,
        totalActiveDays: 0,
        lastBrokenStreak: 0,
        recentDays: []
    )
}

struct FlashAttemptOutcome: Hashable, Sendable {
    let summary: FlashStreakSummary
    let xpGained: Int
    let comboBonusXp: Int
    let dailyGoalBonusXp: Int
    let justCompletedDailyGoal: Bool

    static let empty = FlashAttemptOutcome(
        summary: .empty,
        xpGained: 0,
        comboBonusXp: 0,
        dailyGoalBonusXp: 0,
        justCompletedDailyGoal: false
    )
}

struct FlashProgressPoint: Identifiable, Hashable, Sendable {
    let date: Date
    let dayKey: String
    let attempts: Int
    let correctCount: Int
    let xpEarned: Int
    let cumulativeXp: Int
    let goalTarget: Int
    let goalMet: Bool

    var id: String { dayKey }

    var accuracyPercent: Double? {
        guard attempts > 0 else { return nil }
        return (Double(correctCount) / Double(attempts)) * 100.0
    }
}

enum FlashProgressMetric: String, CaseIterable, Identifiable, Hashable {
    case cumulativeXp = "XP Growth"
    case accuracy = "Accuracy"
    case dailyCards = "Daily Cards"

    var id: String { rawValue }
}

enum FlashProgressRange: String, CaseIterable, Identifiable, Hashable {
    case days7 = "7D"
    case days30 = "30D"
    case days90 = "90D"
    case all = "All"

    var id: String { rawValue }

    var dayCount: Int? {
        switch self {
        case .days7: return 7
        case .days30: return 30
        case .days90: return 90
        case .all: return nil
        }
    }
}

enum FlashSoundStyle: String, CaseIterable, Identifiable, Hashable {
    case warm = "Warm Marimba"
    case bright = "Bright Chime"
    case minimal = "Minimal"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .warm: return "Soft wooden marimba and bell harmonies"
        case .bright: return "Lively melodic chimes inspired by language apps"
        case .minimal: return "Quiet, understated single-tone cues"
        }
    }
}

