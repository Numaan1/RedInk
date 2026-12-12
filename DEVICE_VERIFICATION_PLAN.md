# Device Verification Plan

## Objective
Verify the complete handwriting→marking pipeline on a real iOS device using the Demo Paper Q3 (chlorine/bromine displacement reaction).

---

## Prerequisites

### Hardware Status (from Researcher check)
- ✅ UxPlay receiver running (`~/.local/bin/iphone-mirror` → `numaan-iPhone` on port 7000)
- ✅ IPA exists at `/home/_1/RedInk/xtool/RedInk.ipa` (3.6 MB, built Nov 4)
- ❓ LiveContainer method: **User must confirm** (App Store vs SideStore)
- ❌ iOS device: **Not connected** — connect iPhone/iPad via USB, unlock, tap "Trust"

### Required Tools
- `tools/screen.sh` (uses `uvx --from pymobiledevice3` for screenshots)
- LiveContainer installed on device
- USB cable + trusted computer pairing

---

## Test Case: Demo Paper Q3 — Chlorine/Bromine Displacement

### Question 3(a) [3 marks]
> **Describe what you would observe and name the halogen formed.**

**Model Answer:**
> "The solution turns orange-brown and bromine is formed because chlorine is more reactive than bromine."

**Expected Marks (3/3):**
| Mark | Code | Statement | Accepts |
|------|------|-----------|---------|
| 1 | B1 | solution turns orange | orange, brown, orange-brown, yellow-brown, colour changes |
| 1 | B2 | bromine is formed | bromine, bromine produced, bromine made, bromine given off |
| 1 | B3 | chlorine more reactive than bromine | more reactive, chlorine displaces bromine, displaces the bromine, greater reactivity |

### Question 3(b) [2 marks]
> **Explain what happens to the electrons when chlorine reacts with bromide ions.**

**Model Answer:**
> "Chlorine gains electrons and the bromide ions lose electrons."

**Expected Marks (2/2):**
| Mark | Code | Statement | Accepts |
|------|------|-----------|---------|
| 1 | M1 | chlorine gains electrons | gains electrons, takes electrons, accepts electrons, gain of electrons |
| 1 | M2 | bromide ions lose electrons | lose electrons, loses electrons, loss of electrons, give electrons |

---

## Verification Checklist (Per Device Session)

| Step | Action | Verification |
|------|--------|--------------|
| 1 | Install IPA via LiveContainer | App appears on device home screen |
| 2 | Open app → Shelf → Tap 🐞 (debug on, turns red) | Debug banner "Trace on" appears on answer pages |
| 3 | Open demo paper → Q3 → Write answer by hand on canvas | Handwriting captured on full-page canvas |
| 4 | Tap "Mark" | Trace opens automatically (DebugSurfaceView full-screen cover) |
| 5 | Compare Trace pane vs Marks pane | OCR slices, matcher rows visible; verdicts match expected |
| 6 | Verify: handwriting captured, OCR reads, transcription editable, marking accurate | All 5 marks earned; no `.notAttempted` or unexpected `.unclear` |
| 7 | Screenshot: `bash tools/screen.sh /tmp/shot.png` | PNG saved with device screen content |
| 8 | Document OCR geometry/matcher vocabulary gaps | Note any misread words, missed clauses, normalisation issues |
| 9 | Rebuild once with fixes: `bash tools/ipa.sh` → reinstall | Single rebuild cycle; retest to confirm fixes |

---

## Expected Trace Output (Debug Mode)

### Trace Pane (OCR + Matcher)
- **Slices**: Band-sliced lines with preview thumbnails
- **Per-line confidence**: Vision confidence scores (≥45% acceptable)
- **Normalised text**: `AnswerNormaliser` output (subscripts folded, Unicode normalised)
- **Canonical text**: `ChemistryLexicon` tokens (e.g., `[bromine]`, `[chlorine]`)
- **Matcher rows**: Per-marking-point clause matches + engine verdict

### Marks Pane (MarkSheetView)
- Same tick UI for self-assessment
- "Back to the page" dismisses cover
- Verdicts: `.earned` (green), `.notEarned` (red), `.unclear` (amber), `.selfAssessed` (blue)

---

## Blockers & Gotchas

| Blocker | Impact | Mitigation |
|---------|--------|------------|
| **UxPlay window must be raised** before `tools/screen.sh` capture works | Screenshots fail (black/empty) | Click UxPlay window to focus before running screenshot |
| **No auto-signing** — `xtool --sign` revokes certs | Must stay unsigned for LiveContainer | Never add `--sign` to `tools/ipa.sh` |
| **Certificate revocation is user's decision** | 3 live "[REDACTED_APPLE_CERT_OWNER]" certs in developer.apple.com | Do not auto-accept revocation prompts |
| **LiveContainer method unknown** | Install path differs (App Store vs SideStore) | User must confirm which variant is on device |
| **Device must be trusted** | `pymobiledevice3` fails without trust | Unlock device, tap "Trust" on first USB connect |

---

## Commands Reference

```bash
# Host tests (all should pass)
bash tools/host-check.sh

# Build IPA (unsigned, for LiveContainer)
bash tools/ipa.sh

# Start UxPlay mirror (already running as numaan-iPhone)
~/.local/bin/iphone-mirror

# Screenshot (when device connected via USB)
bash tools/screen.sh /tmp/shot.png

# Full rebuild + reinstall cycle
bash tools/ipa.sh
# → Transfer IPA to device → Open in LiveContainer → Reinstall
```

---

## Success Criteria

| Criterion | Pass Condition |
|-----------|----------------|
| Q3(a) marks | 3/3 (all B1, B2, B3 `.earned`) |
| Q3(b) marks | 2/2 (both M1, M2 `.earned`) |
| OCR quality | ≥3 lines read, confidence ≥45% each |
| Trace completeness | All 5 marking points show matcher rows + verdicts |
| No regressions | Handwriting capture, OCR, marking, persistence all functional |
| Screenshot captured | Non-zero PNG saved to `/tmp/shot.png` |

---

## Failure Modes to Document

| Symptom | Likely Cause | Fix Category |
|---------|--------------|--------------|
| Q3(a) scores 0/3 | Handwriting not captured / OCR failed | OCR geometry / band slicing |
| Q3(a) scores 1-2/3 | Vocabulary gap in matcher accepts | ChemistryLexicon / PhraseMatcher |
| Q3(b) scores 0/2 | "gains/loses electrons" not matched | AnswerNormaliser / PhraseMatcher |
| Trace shows `.unclear` for expected marks | Partial clause match / scoping issue | PhraseMatcher clause scoping |
| Screenshot fails | UxPlay not focused / no developer disk image | Environment / device setup |
| App crashes on mark | SwiftUI / PencilKit / Vision error | Runtime crash (check device logs) |

---

## Post-Session Actions

1. **Log all gaps** in `notes.md` under "Device Verification Findings"
2. **Batch fixes** — do not rebuild after every single fix
3. **Single rebuild cycle** → reinstall → reverify
4. **Update AUTONOMOUS_PROGRESS.md** with results
5. **If all pass**: Mark P1 complete, advance to P0 pipeline verification