# Regression Test Cases Added (P8 Expansion)

## Summary
Expanded test coverage across all three host test suites to cover chemistry-specific notation, integration scenarios, and regression tests for bugs fixed this session.

---

## EngineCheck — Chemistry Notation Tests (44 new checks)

### Subscripts (6 tests)
| Test | Input | Expected Normalised |
|------|-------|---------------------|
| H₂O subscript normalises | `H₂O` | `h2o` |
| CO₂ subscript normalises | `CO₂` | `co2` |
| SO₄²⁻ subscript + charge normalises | `SO₄²⁻` | `so42-` |
| H₂SO₄ multiple subscripts | `H₂SO₄` | `h2so4` |
| Na₂CO₃ subscript normalises | `Na₂CO₃` | `na2co3` |
| CH₃COOH organic subscripts | `CH₃COOH` | `ch3cooh` |

### Superscripts (6 tests)
| Test | Input | Expected Normalised |
|------|-------|---------------------|
| Cu²⁺ charge superscript | `Cu²⁺` | `cu2+` |
| e⁻ electron superscript | `e⁻` | `e-` |
| ΔH⁰ standard state superscript | `ΔH⁰` | contains `delta` |
| Fe³⁺ multiple charge | `Fe³⁺` | `fe3+` |
| OH⁻ hydroxide charge | `OH⁻` | `oh-` |
| NO₃⁻ nitrate charge | `NO₃⁻` | `no3-` |

### State Symbols (5 tests)
| Test | Input | Expected |
|------|-------|----------|
| (aq) state symbol normalises | `NaCl(aq)` | contains `nacl` |
| (s) state symbol normalises | `Cu(s)` | contains `cu` |
| (l) state symbol normalises | `H₂O(l)` | contains `h2o` |
| (g) state symbol normalises | `H₂(g)` | contains `h2` |
| multiple state symbols | `2H₂(g) + O₂(g) → 2H₂O(l)` | contains `h2o` |

### Equilibrium Arrows (3 tests)
| Test | Input | Expected |
|------|-------|----------|
| ⇌ double harpoon normalises | `N₂ + 3H₂ ⇌ 2NH₃` | contains `n2` |
| ⇄ equilibrium arrow normalises | `H₂ + I₂ ⇄ 2HI` | contains `h2` |
| equivalence with `<->` | `A ⇌ B` == `A <-> B` | equal after normalisation |

### Reaction Arrows (4 tests)
| Test | Input | Expected |
|------|-------|----------|
| → right arrow normalises | `A → B` | contains `a` |
| ➝ long arrow normalises | `A ➝ B` | contains `a` |
| ⟶ heavy arrow normalises | `A ⟶ B` | contains `a` |
| multiple arrow types equivalent | `A → B` == `A ⟶ B` | equal after normalisation |

### Units (6 tests)
| Test | Input | Expected |
|------|-------|----------|
| mol dm⁻³ unicode superscript | `mol dm⁻³` | contains `mol dm` |
| cm³ volume unit | `25 cm³` | contains `25` |
| kJ mol⁻¹ energy unit | `-286 kJ mol⁻¹` | contains `-286` |
| g dm⁻³ mass concentration | `10 g dm⁻³` | contains `10` |
| mol dm⁻³ s⁻¹ rate unit | `0.02 mol dm⁻³ s⁻¹` | contains `0.02` |
| dm³ volume unit parses | `dm³` vs `dm3` | `.equal` |

### Significant Figures (7 tests)
| Test | Input | Expected Sig Figs |
|------|-------|-------------------|
| 25.0 has 3 sig figs | `25.0` | 3 |
| 25 has 2 sig figs | `25` | 2 |
| 0.0500 has 3 sig figs | `0.0500` | 3 |
| 1.00 has 3 sig figs | `1.00` | 3 |
| 6.02e23 has 3 sig figs | `6.02e23` | 3 |
| 1200 has 2 sig figs (ambiguous) | `1200` | 2 |
| 0.00100 has 3 sig figs | `0.00100` | 3 |

### Chemistry Lexicon Expansion (5 tests)
| Test | Input | Expected Token |
|------|-------|----------------|
| bromine canonicalises | `bromine is formed` | `[bromine]` |
| chlorine canonicalises | `chlorine displaces bromine` | `[chlorine]` |
| oxidation vocabulary (loss of electrons) | `loss of electrons` | `[oxidation]` |
| reduction vocabulary (gain of electrons) | `gain of electrons` | `[reduction]` |
| oxidation number increase | `increase in oxidation number` | `[oxidation]` |
| reduction number decrease | `decrease in oxidation number` | `[reduction]` |
| state symbols not in lexicon | `aqueous` | no `[...]` token |

---

## DeskCheck — Integration Tests (17 new checks)

### Drawing + Text Combined Answers (2 tests)
| Test | Description |
|------|-------------|
| drawing + text combined answer is stored | Drawing part with text annotation survives record/load cycle |
| drawing + text combined answer survives reload | Combined answer verdicts preserved after store reload |

### Self-Assess Tick Persistence (2 tests)
| Test | Description |
|------|-------------|
| self-assess tick persists after reload | Student's tick on unclear row survives store reload |
| self-assess tick is not auto-earned after reload | Tick remains `.selfAssessed`, not converted to `.earned` |

### Sitting Save/Load with Thumbnails (5 tests)
| Test | Description |
|------|-------------|
| sitting can be saved with thumbnail | `sealAttempt` accepts base64 thumbnail string |
| sittings folder exists and has files after seal | Sittings directory populated after save |
| sitting with thumbnail is recorded | Attempt appears in `attempts(for:)` |
| sitting thumbnail is non-nil when provided | Thumbnail field populated on latest attempt |
| thumbnail persists in JSON file | Thumbnail string survives JSON encode/decode |

### Quarantine Paper Handling (4 tests)
| Test | Description |
|------|-------------|
| corrupt paper goes to quarantine | Invalid JSON paper routed to `quarantined` array |
| quarantine entry reports parse error (reason field) | `QuarantinedPaper.reason` contains parse error |
| quarantine does not affect valid papers | Valid paper count unchanged |
| deleted quarantine paper is removed from disk | Manual file removal clears quarantine entry |
| quarantine list no longer contains deleted paper | Refresh shows cleaned quarantine |

### Regression: PaperStore NSURL Bridging Fix (2 tests)
| Test | Description |
|------|-------------|
| PaperStore initialises without NSURL bridging crash on Linux | No crash on `PaperStore()` init |
| PaperStore refresh works after NSURL fix | `refresh()` loads bundled papers correctly |

### Regression: PDFWordReader PDFKit Conditional Import (1 test)
| Test | Description |
|------|-------------|
| PDFKit import correctly conditional on Linux | `#if canImport(PDFKit)` guards compile on Linux |

---

## Bug Fixes Covered by Regression Tests

### 1. PaperStore NSURL Bridging (Linux Host Builds)
**File:** `Sources/RedInkDesk/PaperStore.swift:67-81`
**Issue:** `resourceBundle.urls(forResourcesWithExtension:subdirectory:)` returns `[Any]` containing `NSURL` on Linux, but code cast as `[URL]` causing crash.
**Fix:** Added `guard let sourceURL = source as? URL else { continue }` before using the URL.
**Tests:** DeskCheck "PaperStore initialises without NSURL bridging crash on Linux" + "PaperStore refresh works after NSURL fix"

### 2. PDFWordReader PDFKit Conditional Import
**File:** `Sources/RedInkImport/PDFWordReader.swift`
**Issue:** `import PDFKit` at top level fails on Linux (no PDFKit framework).
**Fix:** Wrapped PDFKit-dependent code in `#if canImport(PDFKit) && canImport(CoreText)` blocks.
**Tests:** DeskCheck "PDFKit import correctly conditional on Linux" + ImportCheck passes on Linux host

---

## Test Execution

```bash
# Run all host test suites
bash tools/host-check.sh

# Run individual suites
TC=/home/_1/.local/share/swiftly/toolchains/6.4.2/usr
export PATH="$TC/bin:$PATH"
export LD_LIBRARY_PATH="$TC/lib:/home/_1/.local/lib:/usr/lib"
export TMPDIR=/home/_1/tmp/xtool-build
mkdir -p "$TMPDIR"

# EngineCheck
swift run --scratch-path .build-host EngineCheck

# DeskCheck (requires REDINK_DESK_ROOT)
DESK_ROOT=$(mktemp -d /tmp/redink-desk-XXXXXX)
export REDINK_DESK_ROOT="$DESK_ROOT"
swift run --scratch-path .build-host DeskCheck

# ImportCheck
swift run --scratch-path .build-host ImportCheck
```

---

## Current Test Counts

| Suite | Original | Added | Total |
|-------|----------|-------|-------|
| EngineCheck | 120 | 44 | **164** |
| DeskCheck | 44 | 17 | **61** |
| ImportCheck | ~40 | 0 | **~40** |
| **Total** | **~204** | **61** | **~265** |

All tests pass on Linux host (no iOS SDK required).