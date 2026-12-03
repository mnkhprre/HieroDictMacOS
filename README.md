<div align="center">

<img src="macos/Packaging/AppIcon.png" alt="HieroDict App Icon" width="108" height="108" />

# HieroDict

**Middle Egyptian Hieroglyphic Dictionary, Epigraphic Quadrat Composer, Royal Cartouche Explorer & Phonetic Flash Cards for macOS**

[![Platform](https://img.shields.io/badge/platform-macOS%2014.0%2B%20%28Universal%29-0D47A1?style=flat-square&logo=apple)](https://github.com/mnkhprre/HieroDictMacOS)
[![Architecture](https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-1B4965?style=flat-square)](macos/Package.swift)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white)](macos/Package.swift)
[![License](https://img.shields.io/badge/license-MIT%20%2F%20CC%20BY--SA%202.0-2E7D32?style=flat-square)](LICENSE)

[Screenshots](#screenshots) • [Features](#features) • [Typography & MdC Engine](#manuel-de-codage-mdc-quadrat-engine) • [Build & Package](#build--package-from-source) • [Project Structure](#project-structure) • [Sources & License](#sources--acknowledgements)

<br />

<img src="docs/screenshots/search.jpg" alt="HieroDict searching for ꜥnḫ, with the word inspector showing the quadrat layout, Gardiner signs and imaginary squares" width="900" />

</div>

---

## Overview

**HieroDict** is a native SwiftUI desktop application for macOS (Apple Silicon `arm64` & Intel `x86_64`) designed for studying Ancient Egyptian hieroglyphs, Middle Egyptian vocabulary, royal titulary cartouches, and phonetic sign drills.

Powered by a bundled offline SQLite database (`hierodict.db`), HieroDict combines **43,532 dictionary entries**, **1,071 Gardiner signs**, **314 historical pharaohs** with **2,081 royal cartouches & serekhs**, and **460 phonetic flash cards**, rendered with both **polychrome painted hieroglyph sprites** and **vector TrueType Egyptian fonts**.

---

## Screenshots

| Dictionary & Word Inspector | Gardiner's Sign List |
| :---: | :---: |
| <img src="docs/screenshots/dictionary.jpg" alt="Dictionary with the word inspector open on ꜣwi ỉb, happy" width="440" /> | <img src="docs/screenshots/sign-list.jpg" alt="Gardiner sign list, category A: Man and his occupations" width="440" /> |
| **Pharaohs & Royal Cartouches** | **Hieroglyph Flash Cards** |
| <img src="docs/screenshots/pharaohs.jpg" alt="Tutankhamun's titulary with the Horus name inside a serekh" width="440" /> | <img src="docs/screenshots/flash-cards.jpg" alt="All Mixed flash card quiz with streak, XP, timer and sound controls in the toolbar" width="440" /> |
| **Daily Streak & Calendar** | **Progress & Growth** |
| <img src="docs/screenshots/flash-streak.jpg" alt="Three-day streak with daily goal complete and the December streak calendar" width="440" /> | <img src="docs/screenshots/flash-progress.jpg" alt="30-day XP growth chart with practice totals and overall accuracy" width="440" /> |

---

## Key Numbers

| Dataset / Module | Count |
| :--- | :--- |
| Dictionary Entries | **43,532** Middle Egyptian words & phrases |
| Gardiner Signs | **1,071** signs across **28** categories (`A–Z`, `Aa`) |
| Polychrome Color Sprites | **1,022** painted hieroglyphs (`hieroglyphs.png`) |
| MdC Ligature Rules | **214** epigraphic ligature layouts (`ligatures.txt`) |
| Historical Pharaohs | **314** rulers across **8** periods & **32** dynasties |
| from Royal Inscriptions | **2,081** normalized cartouches, serekhs & open protocols |
| Phonetic Flash Cards | **460** uniliteral, biliteral, triliteral & multiliteral cards |

---

## Features

### 1. Search & Multi-Mode Lookup (`⌘1`, `⌘F`)
- **Unified Instant Search:** Query simultaneously across **English definitions**, **Egyptological transliteration** (with or without diacritics), **Manuel de Codage (MdC)** codes, **Gardiner sign codes** (`G43`, `N35`, `X1`), or direct **Unicode Egyptian hieroglyphs** (`𓋹`).
- **Interactive Virtual Keyboards:**
  - Built-in **Middle Egyptian transliteration keyboard** (`ꜣ`, `ỉ`, `ꜥ`, `ḥ`, `ḫ`, `ẖ`, `š`, `ḳ`, `ṯ`, `ḏ`).
  - Collapsible visual **Hieroglyph Palette** organized by Gardiner category to compose hieroglyph queries directly.
- **Menu Bar Quick Search:** Always-accessible macOS Menu Bar popover (`MenuBarExtra`) for fast word and sign lookup from any app.

### 2. Dictionary & Word Inspector (`⌘2`)
- **Part-of-Speech & Bookmark Filters:** Browse all words, **Favorites**, **Nouns**, **Verbs**, or **Adjectives**, or filter all entries containing any selected Gardiner sign.
- **Right-Side Inspector:** Displays epigraphic quadrat stacking vs. linear layout, transliteration in your chosen scholarly convention, schematic pronunciation, full definitions, and clickable constituent Gardiner sign cards.
- **Transliteration & Pronunciation Models:**
  - **British (Allen)** — e.g. `ỉ`, `ḳ`
  - **European (Continental)** — e.g. `j`, `q`
  - **Computer (MdC ASCII)** — e.g. `i`, `q`, `A`, `a`, `H`, `x`, `X`, `S`, `T`, `D`
  - Optional **Schematic Pronunciation** helper beside entries.

### 3. Gardiner's Sign List & Ligature Explorer (`⌘3`)
- Complete classification across **28 Gardiner categories** (`A` through `Z` and `Aa`) with quick category jump and expand/collapse sections.
- Filter by sign shape (**Person**, **Animal**, **Bird**, **Tall**, **Wide**, **Square**) or inspect all **214 supported MdC ligatures**.
- Inspect sign meanings, copy Gardiner codes or Unicode characters, and jump straight to dictionary words containing that sign.

### 4. Pharaohs & Royal Cartouche Finder (`⌘4`)
- **Periods & Dynasties Browser:** Explore **314 pharaohs** across **8 kingdoms/periods** and **32 dynasties** (Predynastic through Roman/Ptolemaic periods), complete with **Horus**, **Nebty**, **Golden Horus**, **Prenomen (Throne)**, and **Nomen (Birth)** titulary records.
- **Cartouche Finder (Sign-by-Sign Identification):** Pick visible hieroglyphs on a damaged monument or artifact (filtered by frequency, Gardiner code, shape, or titulary type) to narrow down matching royal cartouches.
- **Epigraphic Enclosure & Layout Modes:**
  - **Epigraphic:** Canonical **Serekh** with Horus falcon perched atop the palace facade + horizontal **Shenu** cartouches.
  - **Vertical:** Traditional vertical monumental column layout.
  - **RTL:** Right-to-left inscription flow with directional glyph mirroring.
  - **Linear:** Left-to-right inline sequence.
- One-click copy for resolved **Unicode Glyphs** or **Normalized / Raw MdC**.

### 5. Hieroglyph Flash Cards (`⌘5`)
- **Phonetic Decks:** Uniliteral, Biliteral, Triliteral and Multiliteral signs (**460 unique cards**), plus an **All Mixed** deck that can be capped at **20, 30, 50 or 100 cards** per session. Every deck can be narrowed to **Beginner**, **Intermediate** or **Advanced** tiers.
- **Four Study Modes:**
  - **Flash Cards (Quiz):** Multiple-choice drills in either direction (`Hieroglyph → Translit` or `Translit → Hieroglyph`), answered with keys **1–4** and advanced with **Enter / Space**. Missed cards return in a **Mistake Review** round before the **Session Complete** summary.
  - **Slide Show:** Hands-free card playback with an adjustable reveal delay.
  - **Study List:** Searchable phonetic reference table; click any sign for a detail sheet with its practice accuracy.
  - **Statistics:** Category breakdown, **Signs Needing Review**, and per-deck or full reset (each behind a confirmation).
- **Daily Streaks & Goals:** Pick a daily goal of **10, 20, 30 or 50 cards**. HieroDict tracks your current and best day streak, warns when today's streak is at risk, and shows every practiced and goal-met day on a monthly **streak calendar**.
- **XP & Combos:** Each correct answer earns **10 XP**; answer streaks add a combo bonus (**+5** at 3 in a row, **+10** at 5, **+15** at 10), and completing the daily goal adds **+25 XP**.
- **Progress & Growth Chart:** Plot **XP growth**, **accuracy** or **daily cards** over the last **7, 30 or 90 days** or your whole history.
- **Countdown Timer (optional):** A per-card timer from **3 to 30 seconds**; unanswered cards count as incorrect when time runs out.
- **Sound Feedback (optional):** Chimes for answers, combo streaks, daily goals and finished sessions, in three styles (**Warm Marimba**, **Bright Chime**, **Minimal**) with adjustable volume and a preview button.
- All progress (accuracy, XP, streaks and daily activity) is stored locally in SQLite and carried over when the bundled database is upgraded.

### 6. Display & Themes
- **Toolbar:** Toggle **Quadrat vs. Linear** stacking and **Square Guides**, and switch glyph size (`Small`, `Medium`, `Large`).
- **Settings (`⌘,`):**
  - **Rendering:** **Colored Hieroglyphs** and the fallback font (**UniHieroglyphica**, **Noto Sans Egyptian Hieroglyphs**, **Abydos**).
  - **Transliteration:** British (Allen), European or MdC ASCII model, with optional schematic pronunciation.
  - **Appearance:** **System / Light / Dark** theme and optional **window blur / translucency**, applied to both the main window and the menu bar search (off by default for maximum glyph clarity).
  - **Flash Cards:** countdown timer, sound style and volume.
  - **Database:** entry and sign counts, plus a one-click reset for saved bookmarks.

---

## Manuel de Codage (MdC) Quadrat Engine

HieroDict includes a dedicated Swift MdC parser and CoreText/AppKit layout solver (`QuadratEngine` + `QuadratCanvasView`):
- **Grouping & Nesting:** Horizontal juxtaposition (`-`), vertical stacking (`:`), ligature composition (`*`, `&`, `^`), corner tucking, and line breaks (`!`).
- **Epigraphic Modifiers:** Quarter-turn rotations (`\R90`, `\R180`, `\R270`), horizontal mirroring (`\H`), scaling percentages, rubricated/red ink (`\red`), damage hatching/lacuna overlays (`#`, `//`), and royal enclosures (`<- ... ->`, `<-S ... ->`).
- **True Atlas Proportions:** Polychrome sprites normalize to the native `236px = 1.0em` epigraphic baseline (`ColorHieroglyphStore`) so compact signs such as `X1` (`t`), `Z1`, and `N5` retain authentic proportions alongside tall signs like `M17`, `A1`, and `G5`.

<p align="center">
  <img src="docs/screenshots/quadrats/imnt.jpg" alt="ỉmnt, West — MdC imnt-t:N25" width="250" />
  <img src="docs/screenshots/quadrats/irt.jpg" alt="ỉrt, eye — MdC D4:t*Z1" width="250" />
  <img src="docs/screenshots/quadrats/ist.jpg" alt="ỉst, place, seat — MdC st-t:pr" width="250" />
  <br />
  <img src="docs/screenshots/quadrats/isst.jpg" alt="ỉšst, what? — MdC M17-S:V6-s-t:Y1" width="250" />
  <img src="docs/screenshots/quadrats/iti.jpg" alt="ỉti, father — MdC M17-t:f-A1" width="250" />
  <img src="docs/screenshots/quadrats/nt-a.jpg" alt="nt-ꜥ, custom, practice — MdC N35:t-a:Z1-Y1:Z2" width="250" />
</p>
<p align="center"><sub>Word inspector quadrats rendered from MdC: vertical stacking (<code>:</code>), ligatures (<code>*</code>) and plural strokes, with polychrome sprites at true atlas proportions.</sub></p>

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘ 1` | Search |
| `⌘ 2` | Dictionary |
| `⌘ 3` | Sign List |
| `⌘ 4` | Pharaohs |
| `⌘ 5` | Flash Cards |
| `⌘ 6` | About HieroDict |
| `⌘ F` | Jump to Search & Focus Input |
| `⇧ ⌘ ⌫` | Clear Search Query |
| `⌘ ,` | Open Settings |

---

## Installation & Build

### Prebuilt Release (macOS 14.0+)
Download the latest `HieroDict-macOS-Universal.dmg` from [GitHub Releases](https://github.com/mnkhprre/HieroDictMacOS/releases), open the `.dmg`, and drag **HieroDict.app** into `/Applications`.

Releases are built by the **Build & Release macOS DMG** GitHub Actions workflow. Pushing a `v*` tag publishes that version; running the workflow manually bumps the previous release by **patch**, **minor** or **major** (or uses an explicit tag) and generates the release notes automatically.

### Build & Package from Source

**Requirements:**
- **macOS 14.0 (Sonoma)** or later (Apple Silicon or Intel `x86_64`)
- **Xcode 15+** or Swift Command Line Tools (`xcode-select --install`)

```bash
git clone https://github.com/mnkhprre/HieroDictMacOS.git
cd HieroDictMacOS/macos
bash build_macos.sh
open dist/HieroDict-macOS-Universal.dmg
```

**Available build script flags:**

| Flag | Description |
| :--- | :--- |
| `--universal` | Build Universal (`arm64` + `x86_64`) binary *(default)* |
| `--arm64` | Build Apple Silicon (`arm64`) slice only |
| `--x86-64` | Build Intel (`x86_64`) slice only |
| `--no-dmg` | Build `dist/HieroDict.app` without creating a `.dmg` |
| `--zip` | Also output `dist/HieroDict-macOS-*.zip` archive |
| `--version X.Y.Z` | Override `CFBundleShortVersionString` in `Info.plist` |
| `--build N` | Override `CFBundleVersion` in `Info.plist` |

For rapid iteration during development, run directly with SwiftPM or open `macos/Package.swift` in Xcode:

```bash
cd macos && swift run
```

---

## Project Structure

```text
HieroDict/
├── database/
│   ├── hierodict.db               # Master SQLite database (v5)
│   └── hierodict.sql              # Core dictionary SQL dump
├── docs/screenshots/              # README screenshots & quadrat samples
├── macos/
│   ├── Package.swift              # Swift Package Manager manifest (macOS 14+)
│   ├── build_macos.sh             # Universal app bundle + DMG/ZIP packager
│   ├── Packaging/                 # Info.plist, AppIcon.icns, AppIcon.png
│   └── Sources/HieroDict/
│       ├── HieroDictApp.swift     # App entry point, commands & MenuBarExtra
│       ├── Models/                # Domain models, transliteration & enums
│       ├── ViewModels/            # HieroDictStore state coordinator
│       ├── Audio/                 # FlashSoundPlayer (synthesized feedback chimes)
│       ├── Data/                  # SQLite store, QuadratEngine, ColorHieroglyphStore,
│       │                          # LigatureCatalog, FontRegistrar
│       ├── Views/                 # Search, Dictionary, SignList, Pharaohs,
│       │                          # FlashCards (+ streak calendar & progress chart),
│       │                          # QuadratCanvas, Inspector, Settings, About
│       └── Resources/             # Bundled fonts (.ttf), hieroglyphs.png atlas,
│                                  # ligatures.txt, hierodict.db (bundled copy), AppIcon.icns
├── LICENSE
└── README.md
```

---

## Sources & Acknowledgements

- **James P. Allen** — *Middle Egyptian: An Introduction to the Language and Culture of Hieroglyphs*
- **Hanno Rein** — *HieroDict* open-source dataset & *JSesh* MdC conventions ([Google Play Source](https://play.google.com/store/apps/details?id=net.ultramagic.hierodict&hl=en))
- **Mark Vygus** — *Middle Egyptian Dictionary*
- **Find a Pharaoh** — Royal titulary & cartouche dataset ([APKPure Reference](https://apkpure.com/find-a-pharaoh/es.doneill.android.hieroglyph.pharaohs))
- **Hieroglyph Flash Cards** — Phonetic literal & quiz dataset ([APKPure Reference](https://apkpure.com/hieroglyph-flash-cards/es.doneill.android.hieroglyph.flashcards/download))
- **English Hieroglyph Dictionary** — Extended polychrome sprite atlas & MdC ligatures ([APKPure Reference](https://apkpure.com/english-hieroglyph-dictionary/es.doneill.android.hieroglyph.dictionary))
- **Typography:** *UniHieroglyphica*, *Google Noto Sans Egyptian Hieroglyphs*, and George Douros's *Abydos* TrueType fonts.

---

## License

- Application source code is licensed under the [MIT License](LICENSE).
- Lexical and hieroglyphic data attributions follow **Creative Commons Attribution-ShareAlike 2.0 Generic (CC BY-SA 2.0)** in accordance with upstream open datasets.
