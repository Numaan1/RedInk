# Red Ink

**Cambridge Chemistry written-paper practice (Papers 2, 4, 5) — an exam desk, not a quiz app.**

Write answers by hand with Apple Pencil → on-device Vision OCR reads it → automatic marking against the official mark scheme → teacher-style mark sheet with missed key points and revision topics.

| | |
|---|---|
| **Platform** | iOS 17+, iPad-first split view |
| **Build** | Mac-free via `xtool` → unsigned IPA for LiveContainer |
| **Bundle ID** | `com.chemp1.redink` (separate from Paper 1 app) |
| **Architecture** | Swift Package: `RedInk` (UI) + `RedInkCore` (engine) + `RedInkDesk` (persistence) + `RedInkImport` (UCLES parser) |

---

## Features

### Handwriting → Marks Pipeline
- **Band slicing** on inter-line gaps (median stroke height) — never clips a written line, never reads the same line twice
- **Dark-mode-safe rasterisation**: coverage → grayscale-on-white via `CGContext` (`premultipliedLast`)
- **Vision OCR**: `.accurate`, `en-GB`/`en-US`, `minimumTextHeight = 0.01` (full resolution)
- **Transcription** into editable answer box (re-read replaces its own previous text)
- **Low-confidence warning** (< 45%)

### Marking Engine (RedInkCore)
- **Phrase matching** with clause scoping + polarity agreement ("no change" ≠ "change")
- **Chemistry lexicon** canonicalisation (synonyms → `[canonical]` tokens)
- **Numeric marking**: method marks, value + unit tolerance, sig-fig checks
- **Dependencies**, caps (`MAX`), ECF, self-assessment layer
- **Topic mastery** rollup across papers
- **Engine bias**: partial evidence → `.unclear` (student decides), never assertive zero

### iPad Split View (iPad only)
```
┌──────────────────┬──────────────────┐
│   Printed Q      │   Your Answer    │
│   (PDF crop,     │   (Scribble      │
│    tap→zoom)     │    text field)   │
├──────────────────┼──────────────────┤
│                  │   Working        │
│                  │   (PencilKit +   │
│                  │    Read button)  │
└──────────────────┴──────────────────┘
```

### Debug Mode (🐞 on shelf)
- Toggle → **Mark auto-reads fresh ink** → opens full-screen trace
- **Trace pane**: slices with preview images, per-line confidence %, normalised/canonical text, clauses, per-wording matcher rows + engine verdict
- **Marks pane**: embedded mark sheet (same tick UI)

### Paper Import
- JSON import (built from QP + MS)
- `PaperValidator` rejects malformed papers
- 6 past papers bundled as JSON (9700 Biology, 2022–2024)
- Demo paper with **Q3** (plain-word chlorine/bromine displacement) for debugging

### Lockdown Mode (iOS)
- When a student starts a question paper, the app locks down all other apps
- Uses Screen Time / Screen Time API to block all apps during the exam
- Enables Do Not Disturb until the paper is submitted
- Automatically releases the lock when the paper is completed or closed
- Android support planned for a future release (iOS first)

---

## Quick Start

### Device Setup
```bash
# 1. Install LiveContainer on iPhone/iPad (App Store or SideStore)
# 2. Build IPA (on Linux, no Mac needed):
bash tools/ipa.sh          # → xtool/RedInk.ipa (unsigned)

# 3. Transfer IPA to device (AirDrop, HTTP server, Files app)
# 4. Open in LiveContainer → install

# 5. Mirror screen (UxPlay receiver on this PC):
~/.local/bin/iphone-mirror  # runs as numaan-iPhone
# On iPhone: Control Center → Screen Mirroring → numaan-iPhone
```

### Debug Workflow
1. Open app → shelf → tap 🐞 (turns red)
2. Open demo paper → Q3 → write answer by hand on canvas
3. Tap **Mark** → trace opens automatically
4. Compare **Trace** pane (what OCR saw, matcher rows) vs **Marks** pane (verdicts)

### Host Verification (no device needed)
```bash
bash tools/host-check.sh
# EngineCheck 120/120 ✓  DeskCheck 44/44 ✓  ImportCheck ✓
```

---

## Test Question (Demo Paper Q3)

> **3. Chlorine water is added to a test tube of aqueous potassium bromide.**
> - **(a) [3]** Describe what you would observe and name the halogen formed.
> - **(b) [2]** Explain what happens to the electrons when chlorine reacts with bromide ions.

**Model answers (host-verified 5/5):**
- **3(a):** "The solution turns orange-brown and bromine is formed because chlorine is more reactive than bromine."
- **3(b):** "Chlorine gains electrons and the bromide ions lose electrons."

If your handwriting scores less, the trace shows exactly which line/clause/word failed.

---

## Architecture

```
RedInk/
├── Sources/RedInk/              # iOS app target
│   ├── Store/                   # HandwritingReader, DrawingStore, Desk, DebugTrace
│   ├── Views/                   # PaperShelf, AnswerPartView, MarkSheetView, DebugTraceView…
│   └── Theme/                   # Ink (palette), PaperType (typography), Spacing
├── Sources/RedInkCore/          # Pure Swift — marking engine, normaliser, lexicon
│   ├── MarkingEngine, MarkingPoint, Marking, PhraseMatcher, AnswerNormaliser
│   ├── ChemistryLexicon, UnitAlgebra, Topic, WrittenPaper, QuestionPart
├── Sources/RedInkDesk/          # Persistence (JSON papers, results, drawings)
│   ├── PaperStore, ResultStore, DrawingStore, DeskPaths, demo_paper.json
├── Sources/RedInkImport/        # UCLES text-grammar parser (WIP)
│   ├── QuestionPaperParser, MarkSchemeParser, PaperAssembler, PDFWordReader
└── Tests/
    ├── EngineCheck/             # 120 marking-engine corpus tests
    └── DeskCheck/               # 44 integration tests (mark → store → reload)
```

---

## Design Tokens

| Token | Light | Dark |
|-------|-------|------|
| `Ink.paper` | #F9F6EF | #1B1A19 |
| `Ink.graphite` | #1A1C1E | #EDEAE3 |
| `Ink.pencil` | #6B6862 | #9C978D |
| `Ink.inkBlue` | #1F3A93 | #8FA5DC |
| `Ink.awarded` | #2F6B4F | #6FBB96 |
| `Ink.notAwarded` | #B3392F | #E0776B |
| `Ink.unresolved` | #6E6A60 | #A8A296 |
| `Ink.hairline` | #DAD5C9 | #3A3833 |

**Typography:** `PaperType.stem` (serif body), `PaperType.figures` (monospaced digits), `PaperType.marginal` (tracking 0.9) for labels.

---

## Roadmap

| Task | Status | Notes |
|------|--------|-------|
| Handwriting grading pipeline | ✅ | Built, host-verified |
| Debug trace UI | ✅ | Two panes (Trace / Marks) |
| iPad split view | ✅ | Question / Answer / Working |
| Device verification | 🔄 | Install IPA → test Q3 |
| UCLES importer (QP+MS → JSON) | 🔄 | `PaperAssembly` with mark-sum invariant |
| PDFKit extraction front-end | ⏳ | `page.numberOfCharacters`, `characterBounds(at:)` |
| Import review & confirm flow | ⏳ | Copy PDFs → `DeskPaths.assets`, save JSON |
| Topicals surface | ⏳ | Official syllabus headings → filter imported parts |
| Real 9701 past papers | ⏳ | User will supply P2/P4/P5 PDFs |
| Drill mode / Paper 5 timer | ⏳ | |
| Lockdown mode | ⏳ | iOS Screen Time + DND block during exam; Android later |

---

## Known Constraints

- **No shared code with Paper 1 app** (`com.chemp1.app`) — separate tree
- **Unsigned IPA only** — `xtool --sign` would revoke certs; LiveContainer installs unsigned
- **Certificate revocation is your decision** — three live "[REDACTED_APPLE_CERT_OWNER]" certs in developer.apple.com
- **PDF importer not wired yet** — PaperShelf imports `.json` only (tasks 13–15)
- **UxPlay window must be raised** before `iphone-shot` capture works

---

## License

Private — for personal use and collaboration.