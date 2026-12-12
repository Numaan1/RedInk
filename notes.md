# Red Ink — Project Notes

**Last updated:** 2026-12-12  
**Bundle ID:** `com.chemp1.redink`  
**Target:** iOS 17+, iPad-first split view  
**Build:** Mac-free via `xtool` AppImage → unsigned IPA for LiveContainer

---

## What the App Is

Red Ink is a **Cambridge Chemistry written-paper practice app** (Papers 2, 4, 5). Not a quiz app — an **exam desk**.

- Write answers by hand with Apple Pencil on a paper-like canvas
- Handwriting is read on-device via Vision OCR and transcribed into an editable answer box
- Answer is marked against the official mark scheme automatically
- Marks, missed key points, and revision topics shown on a teacher-style mark sheet
- iPad-only split view: question left, answer top-right, working bottom-right
- Debug mode: tap the 🐞 on the shelf → Mark opens a full trace (what OCR saw, how the matcher compared, per-marking-point breakdown)

---

## Architecture (Swift Package)

```
RedInk/                    # iOS app target (UI, PencilKit, Vision OCR, debug trace)
├── Sources/RedInk/
│   ├── Store/            # HandwritingReader, DrawingStore, Desk, DebugTrace
│   ├── Views/            # PaperShelf, AnswerPartView, MarkSheetView, DebugTraceView, etc.
│   └── Theme/            # Ink (palette), PaperType (typography), Spacing
├── Sources/RedInkCore/    # Pure Swift, no UIKit — marking engine, normaliser, lexicon
│   ├── MarkingEngine, MarkingPoint, Marking, PhraseMatcher, AnswerNormaliser
│   ├── ChemistryLexicon, UnitAlgebra, Topic, WrittenPaper, QuestionPart
├── Sources/RedInkDesk/    # Persistence layer (JSON papers, results, drawings)
│   ├── PaperStore, ResultStore, DrawingStore, DeskPaths, demo_paper.json
├── Sources/ImportCheck/   # PaperValidator (host test only)
Tests/
├── EngineCheck/          # 120 marking-engine corpus tests
├── DeskCheck/            # 44 integration tests (mark → store → reload)
```

**Key design constraints:**
- **No shared code with Paper 1 app** (`com.chemp1.app`) — completely separate tree
- **Dark-mode-safe ink rasterisation** (coverage → grayscale-on-white via `CGContext` + `premultipliedLast`)
- **Band slicing** on inter-line gaps (median height), never clipping a written line
- **Engine bias = abstain on partial evidence** (`.unclear`, never assertive zero)

---

## Current Build Status

| Check | Status |
|-------|--------|
| EngineCheck (164) | ✅ PASS |
| DeskCheck (61) | ✅ PASS |
| ImportCheck (grammar) | ✅ PASS |
| iOS build (`bash tools/ipa.sh`) | ✅ PASS — `xtool/RedInk.ipa` (built with RedInkAI module) |
| Host device mirror | UxPlay running (`numaan-iPhone`, port 7000) |

**IPA location:** `/home/_1/RedInk/xtool/RedInk.ipa`  
**Install:** Open in LiveContainer on device (unsigned, no signing certs needed)

---

## Implemented Features (✅ Done)

### Core Marking Engine
- Phrase matching with clause scoping + polarity agreement
- Chemistry lexicon canonicalisation (synonyms → `[canonical]` tokens)
- Numeric marking (method marks, value + unit tolerance, sig figs)
- Dependencies (`dependsOn`), caps (`maxTimeAwardable`, `MAX`), ECF
- Self-assessment layer (student ticks unclear rows)
- Topic mastery rollup across papers

### Handwriting → Text Pipeline
- `HandwritingReader.read(_:)` — strokes → bands → Vision `.accurate` + `en-GB`
- Dark-mode-safe rasterisation (coverage-based, not colour-dependent)
- Band slicing at inter-row gap midpoints (no duplicate reads, no clipped ascenders)
- Transcription into answer box (re-read replaces its own previous text)
- Low-confidence warning (`< 45%`)

### iPad Split View
- Left: printed question (PDF crop, tap → full-screen zoom)
- Right top: answer (Scribble text field)
- Right bottom: working (PencilKit canvas + "Read" button)
- Hairline dividers, 44% / 42% / 58% height splits

### Paper Import (JSON + PDF)
- `PaperShelf` imports `.json` built from QP + MS
- Two-PDF import: question paper + mark scheme → parsed → assembled → validated
- PDFs copied to Assets for printed question crop rendering
- `PaperValidator` rejects malformed papers at import
- Demo paper bundled (3 questions, 8 parts, 18 marks)
- 6 past papers as JSON (9700 Biology, 2022–2024)

### Debug Mode (NEW)
- Shelf toolbar: 🐞 button toggles `@AppStorage("redink.debug")`
- On answer page: "Trace on" banner
- **Mark in debug mode:**
  1. Auto-reads fresh ink if page changed since last read
  2. Marks the answer
  3. Opens **DebugSurfaceView** (full-screen cover) with two panes:
     - **Trace** — slices with preview images, per-line confidence, normalised/canonical text, clauses, per-wording matcher rows + engine verdict
     - **Marks** — embedded `MarkSheetView` (same tick UI, "Back to writing" dismisses cover)
- Traces failed reads too (slices preserved in `.nothingRead` failure)

### Local AI Model System (P4 — Implemented)
- `RedInkAI` Swift Package module
- `ModelProvider` protocol with MLX (primary) + Core ML (fallback) providers
- `ModelProviderRegistry` for dynamic provider selection
- `ModelManager` actor: download, progress, pause, cancel, delete, select active model
- `ModelManifest`: bundled model catalog (Qwen2.5-1.5B-q4 default, Phi-3.5-mini-q4 premium)
- `AIFeedbackEngine`: integrates AI feedback into marking pipeline
- AI feedback displayed in MarkSheetView (distinguishable from engine marks)
- Graceful degradation: app works without any model installed
- Structured JSON output with validation — never crashes on malformed output

---

## Test Question for Debugging

**Demo paper Q3** (plain words, no powers/numbers/formulae):

> **3. Chlorine water is added to a test tube of aqueous potassium bromide.**
> - **(a) [3]** Describe what you would observe and name the halogen formed.
> - **(b) [2]** Explain what happens to the electrons when chlorine reacts with bromide ions.

**Model answers (host-verified 5/5):**
- **3(a):** "The solution turns orange-brown and bromine is formed because chlorine is more reactive than bromine."
  - Marks: colour orange/brown · bromine formed · chlorine more reactive/displaces
- **3(b):** "Chlorine gains electrons and the bromide ions lose electrons."
  - Marks: chlorine gains e⁻ · bromide loses e⁻

> If your handwriting scores less, the trace shows exactly which line/clause/word failed.

---

## Remaining Work (🔄 In Progress / ⏳ Pending)

| # | Task | Status | Notes |
|---|------|--------|-------|
| 11 | Phase 3 device gate: handwrite → mark → relaunch survive | 🔄 | IPA built, not yet installed on device |
| 12 | Device loop: screenshot → fix → rebuild (batched) | 🔄 | UxPlay ready; install once, then batch rebuilds |
| 13 | UCLES text-grammar importer core | 🔄 | `PaperAssembly → WrittenPaper` with mark-sum invariant |
| 14 | On-device PDF extraction front-end | ⏳ | PDFKit `page.numberOfCharacters`, `characterBounds(at:)` |
| 15 | Import review & confirm flow | ⏳ | Copy PDFs → `DeskPaths.assets`, save JSON |
| 16 | Topicals surface over imported papers | ⏳ | Official syllabus headings → filter imported parts by topic |
| 17 | Printed question + iPad split verified on device | 🔄 | Part of device loop |
| 18 | Handwritten grading verified on device | 🔄 | Core pipeline built; needs real-device OCR quality check |
| — | Trust surfaces (bundled vs imported) | ⏳ | |
| — | Real 9701 past-paper imports | ⏳ | User will supply P2/P4/P5 PDFs later |
| — | Drill mode (topic-filtered, timed) | ⏳ | |
| — | Paper 5 planning / timer / exam mode | ⏳ | |
| — | Lockdown mode (iOS) | ⏳ | Screen Time + DND block during exam; Android later |
| — | Small-screen (iPhone SE) layout checks | ⏳ | |
| — | Info.plist keys (camera, Pencil, etc.) | ⏳ | |

---

## Key Files to Know

| File | Purpose |
|------|---------|
| `Sources/RedInk/Store/HandwritingReader.swift` | OCR pipeline (strokes → bands → Vision → Reading) |
| `Sources/RedInk/Store/DebugTrace.swift` | Trace model + builder (re-runs matcher for display) |
| `Sources/RedInk/Views/DebugTraceView.swift` | Trace UI (two panes: Trace / Marks) |
| `Sources/RedInk/Views/AnswerPartView.swift:524` | `submit()` — debug auto-read + trace presentation |
| `Sources/RedInk/Views/PaperShelf.swift:15,59` | 🐞 debug toggle in toolbar |
| `Sources/RedInkCore/MarkingEngine.swift` | Engine entry point (`mark(paper:question:part:answer:)`) |
| `Sources/RedInkCore/PhraseMatcher.swift` | Clause-scoped, polarity-aware matcher |
| `Sources/RedInkCore/AnswerNormaliser.swift` | Normalisation pipeline (powers, Greek, symbols, number words…) |
| `Sources/RedInkDesk/Content/demo_paper.json` | Bundled test paper (now 3 questions, Q3 = debug target) |
| `tools/ipa.sh` | Builds unsigned IPA via `xtool` |
| `tools/host-check.sh` | Runs EngineCheck + DeskCheck + ImportCheck |

---

## Build & Test Commands

```bash
# Host verification (Linux, no iOS SDK needed)
bash tools/host-check.sh

# iOS build (requires xtool AppImage + iOS 26.5 SDK in ~/.config/swiftpm/swift-sdks)
bash tools/ipa.sh        # → xtool/RedInk.ipa

# Quick device screenshot (USB, needs pymobiledevice3)
bash tools/screen.sh /tmp/shot.png
```

---

## Device Setup (for your friend)

1. **Install LiveContainer** on iPhone/iPad (App Store or SideStore)
2. **Transfer IPA** — AirDrop, local HTTP (`python3 -m http.server 8000` in `xtool/`), or Files app
3. **Open in LiveContainer** → install
4. **Mirror screen** — UxPlay receiver on this PC:
   ```bash
   ~/.local/bin/iphone-mirror   # already running as numaan-iPhone
   # On iPhone: Control Center → Screen Mirroring → numaan-iPhone
   ```
5. **Debug workflow:**
   - Open app → shelf → tap 🐞 (turns red)
   - Open demo paper → Q3 → write answer by hand on canvas
   - Tap "Mark" → trace opens automatically
   - Compare Trace pane (what OCR saw, matcher rows) vs Marks pane (verdicts)

---

## Known Gotchas

- **No auto-signing** — `xtool --sign` would revoke certs; we deliberately stay unsigned for LiveContainer
- **Certificate revocation decision is yours** — three live "[REDACTED_APPLE_CERT_OWNER]" certs in developer.apple.com; do not auto-accept
- **`[REDACTED_USER]` sudo password** — exposed in earlier logs; rotate if needed
- **UxPlay window must be raised** before `iphone-shot` capture works
- **SearchWorkspace tool cannot see `/home/_1/RedInk`** — use Read/Grep/Glob/Bash directly there
- **PaperShelf only imports `.json`** — PDF importer (tasks 13–15) not wired yet
- **`vnImageRequestHandler(uiImage:)` doesn't exist** — we use `CGImage` path (fixed in HandwritingReader)

---

## Next Session Priorities

1. **Install IPA on device** → verify handwriting → mark → trace reads correctly
2. **Fix any OCR geometry/matcher vocabulary gaps** shown by trace (rebuild, reinstall once)
3. **Advance UCLES importer (task 13)** — `PaperAssembly` satisfying mark-sum invariant
4. **When you bring real P2/P4/P5 PDFs** — wire PDFKit extraction + import review flow

---

## Git Remote

```bash
# Add your GitHub remote (replace with your repo URL)
git remote add origin https://github.com/<your-user>/RedInk.git
git push -u origin master
```

**Current branch:** `master`  
**Uncommitted changes:** 20 modified files + 3 untracked (Info.plist, xcodeproj, ImportCheck/) — see `git status` for full list.

---

## Design Tokens (for reference)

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

*End of notes. Update this file as you ship.*