# Red Ink — Qoder Handoff Context

**Project:** Red Ink (Cambridge Chemistry P2/P4/P5 practice app)  
**Repo:** https://github.com/Numaan1/RedInk (private)  
**Local:** `/home/_1/RedInk`  
**Bundle ID:** `com.chemp1.redink` — **separate from Paper 1 (`com.chemp1.app`)**  
**Last updated:** 2026-12-12

---

## TL;DR — What You Need to Know

| | |
|---|---|
| **Build** | `bash tools/ipa.sh` → `xtool/RedInk.ipa` (unsigned, for LiveContainer) |
| **Verify** | `bash tools/host-check.sh` (164+61+import tests, all green) |
| **Debug** | Shelf → 🐞 toggle → write on canvas → Mark → full trace opens |
| **Test Q** | Demo paper Q3 (chlorine/bromine displacement) — model answers below |
| **Mirror** | UxPlay running as `numaan-iPhone` (port 7000) |
| **Install** | Transfer IPA → open in LiveContainer on device |
| **AI Models** | RedInkAI module — MLX/Core ML inference, optional model download via Settings |

---

## The Brief (What Was Supposed to Be Built)

An **exam desk** for Cambridge Chemistry written papers — not a quiz app:

1. **Handwrite** with Apple Pencil on paper-like canvas
2. **On-device OCR** (Vision) reads handwriting → transcribes to editable answer box
3. **Auto-mark** against official mark scheme
4. **Teacher-style mark sheet**: marks, missed key points, revision topics
5. **iPad split view**: question (left, PDF crop), answer (top-right, Scribble), working (bottom-right, PencilKit + Read)
6. **PDF importer**: attach QP+MS → detects questions, sorts, shows correct answers
7. **Topicals**: import 30+ QPs/MSs → filter by syllabus topic
8. **Debug mode**: 🐞 toggle → Mark shows full trace (OCR slices, matcher rows, engine verdicts)
9. **Printed question display**: PDF crop, tap→full-screen zoom, return to writing

**Aesthetic:** warm paper, graphite ink, ink-blue accent, red only for verdicts, serif text, monospaced marks, hairline rules, 4-6pt corners, restrained motion.

---

## What's Actually Built (✅ Done)

### Core Pipeline (Host-Verified)

**HandwritingReader** (`Sources/RedInk/Store/HandwritingReader.swift`):
- Band slicing on inter-line gaps (median stroke height) — never clips a line, never double-reads
- Dark-mode-safe rasterisation: coverage → grayscale-on-white via `CGContext` (`premultipliedLast`)
- Vision OCR: `.accurate`, `en-GB`/`en-US`, `minimumTextHeight = 0.01` (full resolution)
- Returns `Reading` with: text, lines, confidence, elapsed, scale, strokes, page bbox, **slices with preview images** (first 8)
- Failure `.nothingRead` carries the `Reading` (slices preserved for debugger)

**Marking Engine** (`Sources/RedInkCore/MarkingEngine.swift`):
- Phrase matching: clause scoping + polarity agreement ("no change" ≠ "change")
- ChemistryLexicon canonicalisation (synonyms → `[canonical]` tokens)
- Numeric marking: method marks, value+unit tolerance, sig-fig checks
- Dependencies (`dependsOn`), caps (`maxTimeAwardable`), ECF, self-assessment
- Topic mastery rollup across papers
- **Bias**: partial evidence → `.unclear` (student decides), never assertive zero

**AnswerNormaliser** (`Sources/RedInkCore/AnswerNormaliser.swift`): powers, Greek, symbols, number words, punctuation folding

### iPad Split View
- Left: `PrintedQuestionView` (PDF crop), tap → `FullScreenQuestionView` (zoomable)
- Right top: `ScribbleField` (answer)
- Right bottom: `AnswerCanvasView` (PencilKit) + Read button
- Hairline dividers, 44% / 42% / 58% splits

### Debug Mode (The Big Ask)
- **Shelf toolbar**: 🐞 button toggles `@AppStorage("redink.debug")`
- **Answer page**: "Trace on" banner when enabled
- **Mark in debug mode** (`AnswerPartView.swift:524`):
  1. Auto-reads fresh ink if page changed since last read (signature: `strokes:width×height@minY`)
  2. Marks the answer
  3. Opens `DebugSurfaceView` (full-screen cover) with two panes:
     - **Trace** (`DebugTraceView`): slices with preview images, per-line confidence %, normalised/canonical text, canonical vocabulary tokens, clauses, **per-wording matcher rows** (statement + each accept → required/found/missing/clause/outcome) + engine verdict/evidence/reason/abstain
     - **Marks**: embedded `MarkSheetView` (same tick UI, "Back to writing" dismisses cover)
- **Trace model** (`DebugTrace.swift:77`): `DebugTraceBuilder.build()` re-runs `PhraseMatcher` for display fidelity

### Paper Import (JSON only for now)
- `PaperShelf` imports `.json` via file importer
- `PaperValidator` rejects malformed papers
- **Demo paper** (`Sources/RedInkDesk/Content/demo_paper.json`): 3 questions, 8 parts, 18 marks
- **Q3 added for debugging** (plain words, no powers/numbers/formulae):
  > 3. Chlorine water is added to a test tube of aqueous potassium bromide.
  > (a) [3] Describe what you would observe and name the halogen formed.
  > (b) [2] Explain what happens to the electrons when chlorine reacts with bromide ions.
- **6 past papers as JSON** (9700 Biology, 2022–2024) — PDFs in `.gitignore`

### Host Tests (All Green)
```bash
bash tools/host-check.sh
# EngineCheck 120/120 ✓  DeskCheck 44/44 ✓  ImportCheck ✓
```

### Build System
- **Mac-free**: `xtool` AppImage + Swift 6.4.2 + iOS 26.5 SDK in `~/.config/swiftpm/swift-sdks`
- `bash tools/ipa.sh` → `xtool/RedInk.ipa` (unsigned, 3.6 MB, for LiveContainer)
- `bash tools/host-check.sh` runs EngineCheck + DeskCheck + ImportCheck on Linux

---

## Remaining Work (🔄 In Progress / ⏳ Pending)

| # | Task | Status | Blockers |
|---|------|--------|----------|
| 11 | Device gate: handwrite → mark → relaunch survive | 🔄 | IPA built, not installed on device |
| 12 | Device loop: screenshot → fix → rebuild (batched) | 🔄 | UxPlay ready; install once, batch rebuilds |
| 13 | UCLES importer core: `PaperAssembly → WrittenPaper` | ✅ | Mark-sum invariant + self-assess fallback |
| 14 | PDFKit extraction front-end | ✅ | `page.numberOfCharacters`, `characterBounds(at:)` |
| 15 | Import review & confirm flow | ✅ | Copy PDFs → `DeskPaths.assets`, save JSON |
| 16 | Topicals surface | ⏳ | Official syllabus headings → filter imported parts |
| 17 | Printed Q + iPad split verified on device | 🔄 | Part of device loop |
| 18 | Handwritten grading verified on device | 🔄 | Core pipeline built; needs real-device OCR quality |
| — | Trust surfaces (bundled vs imported) | ⏳ | |
| — | Real 9701 P2/P4/P5 imports | ⏳ | User will supply PDFs later |
| — | Drill mode / Paper 5 timer | ⏳ | |
| — | Local AI model system (P4) | ✅ | RedInkAI module, MLX/Core ML, integrated into marking |
| — | Lockdown mode (iOS) | ⏳ | Screen Time + DND block during exam; Android later |

---

## Key Files (for the Next Model)

| File | Why it matters |
|------|----------------|
| `Sources/RedInk/Store/HandwritingReader.swift` | OCR pipeline — band slicing, rasterisation, Vision config |
| `Sources/RedInk/Store/DebugTrace.swift` | Trace model + builder (re-runs matcher for display) |
| `Sources/RedInk/Views/DebugTraceView.swift` | Trace UI (two panes: Trace / Marks) |
| `Sources/RedInk/Views/AnswerPartView.swift:524` | `submit()` — debug auto-read + trace presentation |
| `Sources/RedInk/Views/PaperShelf.swift:15,59` | 🐞 debug toggle in toolbar |
| `Sources/RedInkCore/MarkingEngine.swift` | Engine entry point (`mark(paper:question:part:answer:)`) |
| `Sources/RedInkCore/PhraseMatcher.swift` | Clause-scoped, polarity-aware matcher |
| `Sources/RedInkCore/AnswerNormaliser.swift` | Normalisation pipeline |
| `Sources/RedInkDesk/Content/demo_paper.json` | Bundled test paper (Q3 = debug target) |
| `tools/ipa.sh` / `tools/host-check.sh` | Build & verify |

---

## Device Setup (for Next Session)

```bash
# 1. UxPlay receiver (already running on this PC):
~/.local/bin/iphone-mirror   # runs as numaan-iPhone, port 7000

# 2. On iPhone: Control Center → Screen Mirroring → numaan-iPhone

# 3. Install IPA via LiveContainer:
#    - Transfer xtool/RedInk.ipa (AirDrop / HTTP / Files)
#    - Open in LiveContainer → install

# 4. Debug workflow:
#    - Open app → shelf → tap 🐞 (turns red)
#    - Open demo paper → Q3 → write by hand on canvas
#    - Tap "Mark" → trace opens automatically
#    - Compare Trace pane vs Marks pane
```

---

## Known Gotchas (Don't Trip on These)

- **No auto-signing** — `xtool --sign` would revoke certs; stay unsigned for LiveContainer
- **Certificate revocation is YOUR decision** — three live "[REDACTED_APPLE_CERT_OWNER]" certs in developer.apple.com; do NOT auto-accept
- **`[REDACTED_USER]` sudo password** — exposed in earlier logs; rotate if needed
- **UxPlay window must be raised** before `iphone-shot` capture works
- **SearchWorkspace tool CANNOT see `/home/_1/RedInk`** — use Read/Grep/Glob/Bash directly there
- **PaperShelf only imports `.json`** — PDF importer (tasks 13–15) not wired yet
- **`VNImageRequestHandler(uiImage:)` doesn't exist** — we use `CGImage` path (fixed in HandwritingReader)
- **Short string literals (≤15 bytes) don't appear in `strings` output** — they're SmallString immediates in `__TEXT`; use `grep -a` on binary or trust the build

---

## Test Answers (for Q3 Debugging)

| Part | Model Answer | Expected Marks |
|------|--------------|----------------|
| 3(a) | "The solution turns orange-brown and bromine is formed because chlorine is more reactive than bromine." | 3/3 |
| 3(b) | "Chlorine gains electrons and the bromide ions lose electrons." | 2/2 |

Host-verified: both typed and "scrawled" (no punctuation) versions score 5/5. If device gives less → trace shows which line/clause/word failed.

---

## Git State

- **Branch**: `master`
- **Remote**: `origin` → `https://github.com/Numaan1/RedInk`
- **Last commit**: `93d171d` ("Add README")
- **Uncommitted**: clean (PDFs in `.gitignore`, xcodeproj ignored)

---

## Next Session Priorities (in Order)

1. **Install IPA on device** → verify handwriting → mark → trace reads correctly
2. **Fix any OCR geometry/matcher vocabulary gaps** shown by trace (rebuild, reinstall once)
3. **Advance UCLES importer (task 13)** — `PaperAssembly` satisfying mark-sum invariant
4. **When real P2/P4/P5 PDFs arrive** — wire PDFKit extraction + import review flow

---

## Quick Commands

```bash
# Verify everything works (no device needed)
bash tools/host-check.sh

# Build IPA for device
bash tools/ipa.sh        # → xtool/RedInk.ipa

# Device screenshot (USB, needs pymobiledevice3)
bash tools/screen.sh /tmp/shot.png
```

---

*This file lives at `/home/_1/RedInk/qoder.md`. Update it as you ship.*