# Audit — `SCHEDULE-MODEL.md`

> Read after the model, before any code. Every finding names the file it was checked against.
> **Method:** read the model claim by claim, then read the code the claim assumes — the ledger, the
> rate, the ask, the overrides, the backup, the plan position — and look for the claim that is
> *true enough to ship* and false enough to hurt. Nothing here was run on a device; everything here
> was read in the source. What could not be checked is listed at the end.

## Verdict

The model's shape survives. Three claims did not: one was **too strong** (`§1`), one was
**unimplementable as written** (`R2`), and one **invented a state the code already has under
another name** (`R4`). Six findings change the plan; the rest are costs the plan must own in
writing rather than discover in month two.

## Findings

### F1 — `§1` overstates the disagreement (High)

**Claim:** the doors "do not agree", so the same daf counts differently depending on the door.

**Checked:** `lib/domain/usecases/day_ledger.dart` contains **no `planId` at all**. Its
`doneElsewhere` is explicitly "satisfied by *another day's* work, against `occurrence` — the rule
Daf Yomi has always relied on, generalised". So the ledger already ignores provenance and already
counts a unit done on a different day.

**Reality:** the disagreement is not in what a tick *means* — it is in what a tick *records*. The
day sheet writes `planId` (`day_sheet.dart:371`); Today, the grid and cycles write none
(`today_screen.dart:90`, `cycles_screen.dart:316`). Same ledger, inconsistent provenance.

**Resolution:** rewrite `§1` around *recording*, not membership. The defect is a missing label, and
the fix is one inference function, not a semantics change.

### F2 — `R2`'s "provenance feeds the rate" cannot ship (High)

**Claim:** provenance feeds the plan's rate.

**Checked:** `plan_rate.dart:_unitDays` walks `fold.doneCountByNode[node]?[unit]` — a fold over the
whole log, keyed by node and unit. It never sees a plan id. To make it provenance-based, **every**
mark would need a correct `planId`, which is impossible without asking the user — which `R9`
forbids — whenever two plans cover the same unit on the same day.

**Resolution:** the rate stays **coverage-based**, as it is. Provenance is for reports only ("this
plan moved 40 units"), and it is allowed to be null. The consequence is `L1` in the losses.

### F3 — `none` is not a new state; it is `PlanOverride` without an amount (Medium)

**Claim (`R4`):** the model needs `none` distinct from `0`, mainly for the rate denominator.

**Checked:** `plan_rate.dart` divides by `activeDays`, documented as "the days the plan actually
asked for something on … a deliberate day off counts in neither side". `recompute.dart:117` skips
day-off days when spreading. So the denominator **already** handles `0` correctly. Meanwhile
`PlanOverride {assignmentId, from, to}` has **no amount field** — it is a range of days the plan is
*not scheduled*, i.e. `none` already exists, unnamed.

**Resolution:** keep `none`, but say what it is for: **spillover arithmetic, not the denominator**.
And name the shape it replaces instead of pretending to invent it.

### F4 — a flat `day → amount` table loses two shipped behaviours (High)

**Checked:** `learning_plan.dart` states "overlapping assignments all fire"; `DayAmount.of` reads
`plan.dateAmounts ?? plan.weekdayAmounts ?? plan.unitsPerDay` — **per plan**, not per item; and
`PlanAssignment` carries its own `unitsPerFiring`.

**Consequence of the first draft:** one plan-wide table cannot express "10 on Yoma, 3 on Sukkah the
same day" (per item) and cannot express "10 a day **plus** 5 on Shabbos" (additive). Both are
shipped today.

**Resolution (already in `R3`):** rules are **per item**, and rows carry `set` or `add`. The table is
not a replacement for assignments — it is their generalisation.

### F5 — precedence has no `range` kind today (Medium)

**Checked:** `DayAmount`'s documented order is `date override > weekday override > base`. There is no
range-with-amount row.

**Resolution:** `range` is new but has a defined position (`date > range > weekday > any`) and a
property test (`§8.3`). Say "new" in `§4` rather than implying it exists.

### F6 — review-as-scope makes the ask depend on the log (Medium)

**Checked:** `PlanReviewFold.dueOn` already answers from the log; `plan_review.dart` is a scope plus a
`ReviewWhen`. Making a review an **item** is sound, but the item's `what` is then a function of
another plan's history *and of today*.

**Consequence:** the 30-day preview is no longer a pure function of the plan — it needs a projection
of what was covered. And two plans reviewing each other is a cycle.

**Resolution:** `R5`'s depth-1 guard stands; add that the preview evaluates review items **as of
today** and never into the future, and that a review item may not name itself.

*Later:* the scope-plus-`ReviewWhen` this was checked against has been **replaced**, not extended —
`plan_review.dart` is gone and a review is a review step with windows (implementation audit F18). The
finding itself stands, and its consequence was the reason `R21` says a review step's amount is *the
set* and is read from marks rather than asked for.

### F7 — `ByCycle` breaks the "next unit owed" assumption (High)

**Checked:** `plan_position.dart` returns "the next one owed". Daf Yomi's unit is `f(day)` from a
calendar, not the first unit not done — a late starter's first Daf Yomi tick is *today's* daf, not
Bava Kamma 1.

**Resolution:** a `ByCycle` item's position function is the cycle's, not the plan's; `PlanPosition`
needs a scope-kind branch, and the ledger must be allowed to show a unit the plan is *not* holding.

### F8 — `R9`'s "only door" contradicts its own next sentence (Low)

The first draft said Today is the only write door, then that the tree keeps marking. It is one
widget, many doors. Corrected in `R9`; recorded because it is the exact kind of sentence that
becomes an argument in a code review.

### F9 — "one write" is a semantic claim, not a call count (Medium)

`logging_service.dart` has six public mutators: `log`, `markDone`, `markUndone`, `logBatch`,
`editDetails`, `markReview`. A guard that counts functions is a guard that will be broken by the
next legitimate one.

**Resolution:** `§8.1` holds the **semantics** — one path into the repository, one event shape, one
undo — and names the batch-shaped writers as a closed list rather than forbidding the sixth.

### F10 — the keypad cannot edit a rule table (High, cost not defect)

240×324, a D-pad and a numeric keypad. A 20-row table with a weekday picker, a date picker and an
operator is not editable there — and the Sonim is the app's proudest claim ("not a scaled-down
mode").

**Resolution:** plan *creation* is phone/desktop; on the Sonim plans are **read-only** and every
existing tick and Today row still work. This goes in the losses as a real narrowing.

### F11 — cycles and goals do not live where the plan assumes (Medium)

**Checked:** plans are stored in `SharedPreferences` under `PrefKeys.scoped(profileId, plans)`
(`application/plans.dart`), so they travel inside the backup's `settings` map. Goals are a
`Map<String, DateTime>` in the backup itself (v4). Neither is a table with rows.

**Consequence:** this is a *good* finding — there is no data migration. But deleting two object
families changes what old backup files contain.

**Resolution:** on import, map losslessly: cycle segments → items, `unitsPerDay` → `AmountPerDay`,
`startDate`, `repeats` → `wraps`; goal → plan with `FinishBy`. Keep the old keys readable for one
release, then drop them. "Silently ignore" is not an option.

### F12 — the plan does not shrink the app (Low, but it is the claim most likely to be believed)

Deleted: ~1,100 lines of cycles + ~380 calculator + ~220 goals. Added: rule table, preview, editor
work, three guards, conformance vectors. **Net line count is roughly flat.** The win is doors and
nouns, not size. A plan that promises smaller and delivers "same size, fewer paths" is honest only
if it says so first.

### F13 — `plan_rate`'s `askedPerDay` must account for `add` rows (Medium)

`askedPerDay` averages the ask over active days ("a plan that asks 7 and 3 on Fridays is asked 5.9").
With `add` rows, the average must be computed after composition — `set` then `add` — or a Shabbos
boost will be averaged as if it were an alternative rather than an addition. A test, not a design
change, but it belongs in `§8.3`.

### F14 — the day-sheet layouts are not in scope (Low)

An earlier draft implied they fall out of the model. They do not: `DaySheetLayout` is how a day
*reads*, and every layout keeps the same rows and buttons (`PLAN.md` #48 says so explicitly). Left
untouched, and removed from the rationale rather than quietly deleted.

### F15 — "infinitely flexible" meets its real boundary in the *editor*, not the engine (Medium)

The engine can express anything the table can. The user cannot: every added row costs a decision,
and a plan whose behaviour depends on three interacting rules is a plan nobody can predict from the
editor. That is why `R12` makes the preview non-optional rather than a nicety — and why the honest
name for the goal is *flexible enough to need no new field*, not *infinitely flexible*.

**Progress (`F15`'s remainder, `schedule-model` branch).** The frontier is the row *type*, not the
row: each kind of `WhenKind` the app can author is one fewer thing the engine can say and the user
cannot. Weekdays, named dates and kinds of day were authorable; a **run of days** — the very example
`R3` opens with ("just this week, while I'm away, do 1") — was not, though the row type existed. It
is authorable now (`edit_plan_advanced_screen.dart`, three prompts: first day, last day, amount;
`WhenTable.byRange` / `ofParts(ranges:)`). What is still not authorable is the *boundary* amount of
`R25` ("finish the perek"), which is the app's next step rather than this audit's.

## What the audit changed

| Finding | Change in `SCHEDULE-MODEL.md` |
|---|---|
| F1, F2 | `§1` rewritten around recording; `R2` gives up the rate; `L1` added |
| F3 | `R4` re-argued (spillover, not denominator); `none` described as `PlanOverride`'s existing meaning |
| F4, F5 | `R3` already per-item + `set`/`add`; `§4` marks `range` as new |
| F6, F7 | `R5` gains the as-of-today preview rule; `R7` says scope kind and `PlanPosition` branch |
| F9 | `§8.1` is semantic, with a closed list |
| F10, F12 | both go into `§12 Losses` as written costs |
| F11 | import mapping named |
| F13 | `§8.3` covers composition before averaging |
| F14 | layouts explicitly untouched |
| F15 | `R11`/`R12` wording tightened; "infinitely flexible" replaced |

## Not adopted (kept as they were)

- **A schedule DSL.** One table plus an evaluator is one language; a DSL is a second one to parse,
  document and version, and buys no capability.
- **Rewriting the engine in Rust now.** The binding constraints are UI constraints; see `§6`.
- **Deleting the day-sheet layouts.** Cosmetic, independent, reversible; not this model's business.

## What could not be checked

- No run on the Sonim: F10 is a UI-ergonomics judgement from the 240×324 numbers and the existing
  keypad code, not from a device.
- The import mapping in F11 is designed, not exercised: no old backup file was round-tripped.
- `askedPerDay`'s behaviour with `add` rows (F13) is reasoned from the code, not measured.
- Precedence totality (F5) is a property to be tested, not a result.

## Addendum — the membership ruling supersedes F1 and F2

After the audit, the owner ruled: **a plan is satisfied only by a mark made for it** (a tick on the
plan's own door), not by any mark on a covered unit. No users exist yet, so nothing has to stay
compatible.

That reverses `F2`'s resolution and changes `F1`'s fix:

- **F2 is superseded.** The rate *can* be provenance-based after all — not by inferring a plan id on
  every mark (which is what the audit rejected as impossible without asking), but by the door
  deciding: Today and the day sheet write the plan, the tree and the grid write nothing. The cost is
  a by-plan index on `LogFold`, not a schema change, and it is now the plan's `§7` and `§11.1`.
- **F1 survives, and gets cheaper.** The recording inconsistency stops being a defect to repair by
  inference and becomes a stated meaning: the door *is* the intent. The remaining code defect is
  narrow and real — `today_screen.dart:90` and `cycles_screen.dart:316` serve plans but record no
  plan id. Two lines, not a function.
- **`counts: any | scheduled-only` is deleted** rather than hedged; there is one meaning now.
- **`R13` (runs ahead / day-strict) closes** on the same ruling: a mark is a fact about the unit, so
  it clears the plan's row wherever it falls in the plan's window.

The one thing the audit got wrong in the other direction: it treated the extra tap as disqualifying.
It is not — a visible gap with a one-tap close is better than an invisible assumption.
