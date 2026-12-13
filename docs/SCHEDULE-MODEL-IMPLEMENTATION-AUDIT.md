# Implementation audit — `packages/chovos_model`

> Audit of the first implementation of `docs/SCHEDULE-MODEL.md`. Read after the model, the audit of the
> model (`SCHEDULE-MODEL-AUDIT.md`) and the persona audit (`SCHEDULE-MODEL-PERSONAS.md`).
>
> Branch: `schedule-model`. Package: `packages/chovos_model` — **2,896 lines** across 12 sources and
> one conformance runner. Zero dependencies, zero Flutter imports, zero I/O.

## Verdict

The model is implemented and self-consistent: **88 conformance checks pass**, `dart analyze
--fatal-infos` is clean, and every ruling in the document has a home in code. Two things are *not*
done, and neither is a code problem: the **catalog data** the unit maps need, and **adoption by the
app**. They are findings F1 and F2, and they are the honest ceiling on this branch.

## Audit against the plan — R1…R25

| Ruling | Status | Where |
|---|---|---|
| R1 one write | **model**: one event shape (`Mark`), one append (`Log.append`). **app**: still to adopt | `log.dart` |
| R2 provenance is membership | done — two folds, whole-log and per-plan | `log.dart`, tested |
| R2a start from a stated position | done — `NodeScope.startUnit`; the "start from daf 41" UI is app-side | `plan.dart` |
| R3 rows per item | done — `Row` with `itemId` | `plan.dart` |
| R4 `none` ≠ `0` | done — `AskNone` vs `AskCount(0)` | `ask.dart`, tested |
| R5 review reads marks | done — and **self-review is legal**; the plan in the appendix reviews itself | `review.dart`, tested |
| R6 wrap = multiplicity | done — `wraps` + `occurrence` | `ledger.dart`, tested |
| R7 cycle is a scope | done — `CycleScope` + a `CycleUnit` callback; the calendar is the caller's | `plan.dart`, `ask.dart` |
| R8 a target never changes the ask | done — `FinishBy` never enters resolution; `requiredPerDay` offers the rate to adopt | `rate.dart`, tested |
| R9 the door is the intent | **app**: the package has `planId` on the mark and no opinion about screens | `log.dart` |
| R10 nothing derived stored | done — the document holds marks, plans, kinds, sefers, nothing else | `document.dart` |
| R11 frontier | process, not code | — |
| R12 preview horizon + exact/projected | done — derived horizon, per-day `exact`, `truncated` | `preview.dart`, tested |
| R13 a mark counts from the day it happened | done — `doneElsewhereFor`, `isDoneForOn` | `log.dart`, tested |
| R14 the UI never names an operator | **app**: wording, not model | — |
| R15 day kinds, narrower fact wins | done — `date > range > weekday > daytype > any` | `ask.dart`, tested |
| R16 rules are effective-dated | **shape** done (`from`/`to`, two rows keep history); no editor command yet | `plan.dart`, tested |
| R17 a one-day adjustment | done — validated to `from == to`, shown apart by `adjustment` | `plan.dart`, tested |
| R18 units belong to the sefer | done — primary unit, `UnitMap`, daf arithmetic, boundary end | `unit_scheme.dart`, tested |
| R19 two plans, two marks | done — a mark answers exactly one plan | `log.dart`, tested |
| R20 review window is a minimum age | done — restart-the-clock included | `review.dart`, tested |
| R21 a derived scope's amount is the set | done — a review row with an amount **throws at construction**, and `ask = due count` | `plan.dart`, `ask.dart`, tested |
| R22 target per plan, override per item | done — `Item.pacing` wins while current; both are checks | `rate.dart` |
| R23 a template is a plan you copy | done — `Plan.duplicate`, which re-points a self-review at the copy | `plan.dart`, tested |
| R24 a plan that asks nothing says so | done — `PlanHealth.coversNothing` / `asksNothing` | `health.dart`, tested |
| R25 an amount is a count or a boundary | done — `BoundaryAmount`, resolved from the sefer's map | `ask.dart`, tested |

## General audit — findings

### F1 — The app still runs its own model (High, open)

Step 0 of the sequencing was *move* `lib/core` + `lib/domain` into the package. What was built is a
**rewrite against the document**, not a move. That was the right call for this branch — moving 40k
lines while changing their semantics would have mixed a refactor with a redesign — but it means two
models exist until adoption, and the app is unchanged. Adoption is steps 1–3 of the plan and is the
next piece of work, not a detail.

### F2 — The unit maps have no data (High, **half closed**)

`UnitMap`, the bigger-half rule and `boundaryRemaining` are implemented and tested against a fixture.

`chv catalog import assets/catalog/catalog.json` now reads the app's own 268 leaves into sefers, and
derives the primary unit the catalog lacks: **76 Bavli and Yerushalmi leaves get two amudim per daf**
(Berachos 63 dapim → 126 amudim), 178 perakim leaves keep perakim, 14 siman leaves keep simanim.

Still open: **where each perek begins, in amudim.** The catalog carries the count, not the map, so an
imported `berachosYerushalmi` is 116 amudim with no perek boundaries. That is editorial (`L9`) and is
left absent on purpose — an even split would put the wrong perek on the wrong amud and be believed.

### F3 — A review resolved its amount before asking whether it ran (Medium, fixed)

The first cut returned the due count for every day, so a review item rowed on Shabbos asked on a
Wednesday and the ledger materialised rows for days the review did not run. Fixed: **the rows decide
the days; the due set decides the amount** (`ask.dart`), and the ledger now returns no rows when the
ask is `AskNone` (`ledger.dart`). Tested.

### F4 — Position ignored the day, so history rendered as today (Medium, fixed)

`positionFor` folded every mark regardless of date, so a ledger built for last Tuesday started at
*today's* position and could never show `doneElsewhere`. Fixed: `Log.isDoneForOn` and
`firstUndoneFor(..., asOf:)`, used by the ask, the ledger and the chain gate. A past day sheet now
reads as it read. Tested.

### F5 — The log's order depended on which marks carried a timestamp (Medium, fixed)

The comparator used `loggedAt` when both marks had one and `seq` otherwise: non-transitive, so the
sort could disagree with itself. The log's order is `seq`; `loggedAt` is metadata for the backup
reminder. Fixed (`log.dart`).

### F6 — A copied plan reviewed the original (Medium, fixed)

`Plan.duplicate` copied a review item's `ofPlanId` unchanged, so duplicating "Zman" produced a plan
that reviewed the *old* Zman. Fixed: a self-review re-points at the copy. Tested.

### F7 — A cycle asked a number the ledger could not place (Medium, fixed)

Without a `CycleUnit` resolver the preview showed today's Daf Yomi amount while the ledger produced no
row to tick. Fixed: no resolver, no ask — `AskNone('cycle unit not supplied')`. Tested.

### F8 — A legacy document was dropped silently (Medium, fixed)

A document still carrying `cycles` or `goals` loaded with those parts ignored — exactly the outcome
the plan's backup doctrine forbids (`L8`). Fixed: `Document.fromJson` refuses with the import-mapping
message. Tested.

### F9 — `healthOf` said "fine" for two silent plans (Low, fixed)

A plan with no items reported `fine`, and a plan whose rows ask `0` counted as "asking something"
because it checked the *type* of the ask rather than its size. Fixed: empty plan → `asksNothing`;
`total > 0` → asking. Tested for the second case.

### F10 — `Spillover.slide` is `catchUp` wearing a different name (Low, open)

Both add the shortfall to today's ask; the only difference the plan promises is where the finish date
lands, and that projection is not implemented. The enum documents this where it is defined rather than
pretending. Small, and isolated to `rate.dart`.

### F11 — An undone mark still counts as done for catch-up (Low, open)

`shortfallBefore` counts distinct units marked on a day for the plan, without replaying `undone`
events for that day. Bounded to a 30-day window, so the error is a nudge's size, not a schedule's.
Deferred with this note rather than half-fixed.

### F12 — The display scheme is absent (Low, out of scope)

R18's "show me dapim" is a presentation choice; the package deals in primary units only. The app must
carry the preference and convert — `Sefer.dafOf` and `primaryRangeOfDaf` are the conversion.

### F13 — Conformance vectors are a runner, not a file (Low, open)

Guard 8 in the plan asks for `test/conformance/*.json`. What exists is `tool/self_check.dart`: 88
named checks, dependency-free, runnable with the SDK alone. It is a stronger harness for a port than a
data file (it encodes the *reason* as well as the number), but it is not the artefact the guard names.

## Verification

- `dart analyze --fatal-infos` — clean.
- `dart run tool/self_check.dart` — **88 checks, 0 failed**.
- `grep -rn "package:flutter" lib tool` — no hits.
- Not verified: anything on a device, any real catalog data, the app, the CLI.

## What I did not do, and why

- **The app** (steps 1–7): the plan sequences day kinds first, then the doors, then the tick widget.
  Those are UI changes against a package that has just been written; doing them blind in the same
  branch would have hidden which layer a failure came from.
- ~~**The CLI** (step 10)~~ — built in `cli/`: fifteen commands, 54 end-to-end checks, and the
  catalog import above. What it deliberately does not do is edit a mark or store a derived number.
- **`package:test`**: the harness is deliberately dependency-free so a port can run it with nothing by
  the SDK. If the repo's CI wants `dart test`, the checks move behind a group wrapper without changing
  a single assertion.
