# Implementation audit — `packages/chovos_model`

> Audit of the first implementation of `docs/SCHEDULE-MODEL.md`. Read after the model, the audit of the
> model (`SCHEDULE-MODEL-AUDIT.md`) and the persona audit (`SCHEDULE-MODEL-PERSONAS.md`).
>
> Branch: `schedule-model`. Package: `packages/chovos_model` — **2,300 lines** across 12 sources, a
> 1,300-line check runner, and 18 vectors. Zero dependencies, zero Flutter imports, zero I/O.

## Verdict

The model is implemented and self-consistent: **120 conformance checks pass** (102 named checks and 18
replayed vectors), `dart analyze --fatal-infos` is clean, and every ruling in the document has a home
in code. Two things are *not* done, and neither is a code problem: the **catalog data** the unit maps
need, and **adoption by the app** — F1 and F2, the honest ceiling on this branch.

The findings that are left are all one of those two: the **`F15` remainder** in the editor and
whatever the app has yet to adopt. Everything else — `F2` (both Talmuds), `F3`–`F14`,
`F16`–`F27` — is closed, and four of those (`F21`–`F24`) are closed *because* the conformance vectors
were written: the artefact found the defects that the runner alone had never asked about. `F27` is
closed for a plainer reason — `R25`'s boundary amount could not be honest until the day's ledger
started from where the learner is.

**`R25` is the last ruling the app could not express, and it can now.** A plan says `until: 'perek'`,
the day's ask is resolved with the log in hand, and the editor offers the switch only where a map
exists. Both halves are done: the day sheet's rows and **every screen that displays an amount** now ask one
object (`PlanAsks`), so the calendar and the sheet cannot disagree; and the solvers that walk days
(`PlanRate`, `Recompute.shortfallAsOf`, `PlanTargets`) take the same answer as an `AskAmount`, so
"asked per day", "still owed" and the target's slide are counted in the amounts the plan really
asked.

**The two models are now compared, not merely described.** `test/domain/model_parity_test.dart` puts
the same scenario through the app's resolver and the package's `askFor` and fails when they disagree —
the artefact a port is judged by (`F13`'s precedent), and the thing that makes adoption checkable
rather than hopeful. The app already depends on the package — `lib/application/day_kinds.dart` was
written on the model's own `Kind` — so the direction of travel exists; what these checks do is say
where along it the rest of `lib/` still is.

Two differences it names, because both are *mappings* rather than bugs and both are silent if a port
copies the wrong one:

* **Unit numbering.** The app's units are the sefer's printed numbers — Berachos' first daf is unit 2,
  via `unitOffset` — while the package's are 1-based internal indices starting at 1. So for Berachos
  `package unit = daf - 1`, and a perek map's starts move with it. Parities agree only when the map and
  the marks are shifted *together*.
* **Weekday numbering.** Both make Sunday the day after Shabbos, but the app's is `DateTime.weekday`
  (**Sunday 7**) and the package's is `date.weekday` (**Sunday 0**). Monday to Saturday agree, which is
  exactly what makes a copied constant invisible: a port that carried the app's seven would move every
  Sunday row to Monday and the plan would simply ask on the wrong day.

**What is still only in the package, and is the whole of the remaining work here:** the app has its
own domain model — `lib/domain/usecases/` is 40k lines of it — and the 2,300-line package beside it is
a second implementation that the app does not use. Everything in the table below marked *app* is a
consequence of that (`R1`'s one write door, `R2a`'s "start from daf 41", `R9`, `R14`, `R16`'s
editor command). The one gap that was *narrower* than the package rather than merely unadopted —
`R25` as a plan-level flag only, so "this one sefer in the chain finishes its perek" was expressible
in the package and not in the app — is now closed: `PlanItem.until` is the step's own boundary, the
step in hand speaks before the plan (`R3`), and the editor offers the switch per sefer where that
sefer's perakim are known. What remains is adoption itself, `comtai` #3.

## Adoption: what it takes, in order (and the three decisions it needs first)

`comtai` #3 is "`lib/` adopts the model package's own types". It is not blocked on effort, it is
blocked on **three decisions**, each of which changes either stored data or the meaning of a number the
user already typed. Written down here so the next session starts from a map rather than a survey.

| # | Shape | Where the two differ | What adoption requires |
|---|---|---|---|
| 1 | **Weekday numbering** | **decided and done.** The app's stored rows are `DateTime.weekday`, Sunday **7**; the package read `date.weekday % 7`, Sunday **0**. With no data in the world to migrate, the package took `DateTime`'s numbering — Sunday 7 — so a stored row means one thing everywhere and no backup needs rewriting. `model_parity_test.dart` now pins the *agreement* rather than the difference |
| 2 | **Layers** | **decided and done on the package side.** `LogFold` carries per-layer completion (`completedByNode`: unit → *set of layer ids*) and eleven call sites read it; the package had no layer concept at all | `Mark.layers` (default `[mainLayerId]`) and `Log.completedLayers`/`completedLayersIn` — the last word on a layer wins, per layer (`F11`), so un-marking Rashi leaves the text learned. The app's `mainLayerId` is now the package's, re-exported, not a copy |
| 3 | **The event shape** | the app stores events in a drift table (`LearningEvents`: `layers`, `batchId`, `note`, `durationMin`, `planId`) and its `LearningEvent.action` is an enum over done/undone/reviewed; the package's `Mark` had `seq`, `seferId`, `unit`, `day`, `kind`, `planId`, `durationMin`, `haara` | **decided and done on the package side**: `Mark` now carries `layers` and `batchId`, so the shapes agree field for field (`note` is `haara`, which is what the app's own field is called after the merge). What remains for step 4 is the copy — reading the drift table into `Mark`s — which needs no migration because the columns already exist |

**The order that keeps the tree green at every step**, each with the check that says it worked:

1. **`Day`** — **done.** `lib/core/day.dart` is now an export of the package's `Day` plus a date
   picker's floor, and the app's class is gone rather than wrapped. Adopting it settled two API
   questions the same way: arithmetic is `operator +`/`operator -` on an `int` (a schedule says
   "the day before" far more often than it subtracts two days), and the difference is the named
   `daysBetween`, exactly where the app's `difference` was. `midnight` is the app's name for *local*
   midnight and the package keeps `date` for the timezone-free one, so the two conversions are no
   longer one ambiguous method.
2. **The steps** — `PlanItem` and `WhenTable` onto the package's `Item`/`Row`. **The semantic half is
   done** (`58f110c`, `4bf772d`, `63625b7`): the step in hand answers before the plan everywhere a
   number is read; a correction (`+`, `−`, the amount prompt) is written on the table that answered
   rather than on a plan-level row behind it; and **the editor now refuses to create the state that
   made the whole question possible** — a rate with no sefer. `Create` asks for the sefer first, so a
   new plan always has its one step, and a plan whose steps exist is never rewritten from the
   one-field form.

   What is left is smaller and is *legacy only*: `unitsPerDay` and a plan-level `when` are still read
   as the fallback for a plan whose file was written before the editor asked (and by the advanced
   editor's shared "days" section, which is the plan's default rather than a step's). They can be
   deleted once no file in the world has them, which is a decision about old backups rather than about
   the model. **This is where
   `R3` has to be finished rather than ported**: the package has no plan-level table, because the ruling
   says a row belongs to a step, while the app still writes a plan-wide weekday row from its simple
   editor (`DayAmount.of` reads `plan.when`, and `PlanItem.when`'s own doc says those fields are the
   ones "to delete … once every reader has moved"). So the migration is: the editor writes rows on
   the plan's step, `unitsPerDay` becomes that step's `any` row, and a plan with no step asks nothing
   — which is what `S19` already says out loud. *Check:* `model_parity_test` cases for a table and a
   boundary, `item_when_test`, `plans_advanced_screen_test`, and `day_ledger_screen_test`'s
   twenty-one.
3. **The plan** — `LearningPlan` onto `Plan`, with `PlanCopy` collapsing into `Plan.duplicate`.
   **The conversion is written and proved before it is adopted** (`test/domain/plan_conversion.dart`
   + `plan_conversion_test.dart`): the app keeps a plan's *firing* in `assignments` and its *amount*
   in `when` rows while the package keeps both in one row table, so the mapping is a real statement —
   a daily rule is one `AnyDay` row per day it fires, a weekday or month-day set is one row each, a
   Hebrew day is `OnHebrewDay` with the calendar supplied (`R15`), an override window is a row with a
   null amount, and the app's printed unit numbers shift to the package's indices. Seven cases agree
   with the app's own answer; a boolean tree of rules is refused rather than approximated.

   **A chain and a review step are converted too, and the two rules they exposed are now written
   down.** `flowsToNextItem` *on* **is** the package's own chain rule ("an item does not ask until the
   one before it is finished"), so a chain needs no new concept; with it *off* the app stops at its
   first step, so the steps after it are **given no rows** and ask nothing rather than asking on a day
   the plan never reaches. A review step becomes a `ReviewScope` with null-amount rows — it says *when
   it runs*, and its amount is the set the log says is due (`R21`). A review step keeps those rows
   with `flowsToNextItem` off, because it is not a link in the chain: the app's own day sheet shows
   review rows on a plan that never flows.

   What remains refused is only a **boolean tree of rules** (`OrRule`/`AndRule`/`NotRule`), which no
   editor can produce and which no row table can express without changing which days fire.

   **The conversion earned its keep before adoption:** its chain case found a real gap in the package
   — a finished scope kept asking its rate, because the position falls back to the scope's start when
   there is nothing left — now `AskNone('scope finished')` (`a7cd8a4`).
4. **The fold** — `FoldLog` onto `Log`, after decision 2. *Check:* `fold_log_test` (the largest suite
   here), and every screen that reads it.

   **The fold stays, and that is the finding.** `LogFold` is an *index* built once so a tap answers
   in constant time over years of history — with per-day pass counts, plan-scoped maps, review counts
   and annotations that the package's `Log` does not index at all. Replacing it with `Log` would be a
   performance regression, not a unification. What adoption replaces is the fold's **interpretation**
   of the log, which is the part with rules in it.

   So step 4's first half is a *conversion at the boundary* (`test/domain/log_conversion.dart`) plus
   `log_parity_test`: one event sequence, both models, the same questions asked of both. It found
   four real errors on the package side in one sitting (`95cd0b0`) — `isDone` ignoring layers,
   `lastLearnedDay` dating withdrawn work, `passes` counting reviews, `reviewDue` keeping un-learned
   units due forever. Each was a rule the app already had right and the package had written twice.
5. **The solvers** — `DayAmount`/`PlanRate`/`Recompute`/`Spillover`/`PlanTargets` onto `ask.dart`,
   `rate.dart`, `review.dart`, `ledger.dart`. *Check:* `ask_reaches_solvers_test`, and the day sheet's
   nineteen.

   **The first reader has crossed (`1f58305`).** `PlanAsks.amountFor` — the one door every display
   reader already used for "how much does this plan ask today" — now converts the plan, the log and
   the catalog to the package's types and returns `askFor`'s answer. The app's `PlanAsk` still
   serves the day sheet, which reads the *rows* rather than the number.

   What the crossing found, all of it from suites rather than from reading:

   * **A target on a category answered `0`.** "Finish Kol HaTorah Kula by 2027" is a rate with no
     page to put it on; a scope built from a node with no units is *empty*, which the package reads
     as finished. `PlanToModel.hasScope` now refuses that up front — an invisible sefer, a sefer
     with no units, or no sefer named — and such a plan keeps the app's own table.
   * **The package's mark log is a pass over the log, and it is lazy.** `log_pass_screen_test` went
     from three passes to four on the grid (which asks an amount) and stayed at three on the
     journal and the undo list (which do not), and `log_pass_count_test` went from `0` to `1` for
     ten target rows. Both numbers are now written with the reason: one pass per emission, shared
     by every reader, never one per reader.
   * **`PlanAsks` takes the model log and the sefer index as required arguments.** A test that
     built it without them would have exercised a fallback and passed while testing the wrong
     path.

   **The second reader has crossed, and the app's own arithmetic has left `lib/`.** The day sheet's
   ledger takes an `AskAmount` instead of composing its own number, so the sheet and the calendar
   cell cannot answer differently about one plan on one day. `PlanAsk`, `DayAmount.forItem` and
   `DayAmount.forPlan` are **no longer in `lib/`**: the first moved to
   `test/domain/plan_ask_reference.dart` — not as dead code but as the **specification**
   `plan_ask_test` (48 cases) and `amount_parity_test` are written against — and the other two went
   with it.

   **The review due set crossed too (`ee71998`).** `ReviewDue.of` is `reviewDue`'s answer translated
   back into the app's words — a *printed* unit number and the date the age counts from — because a
   review row has to say "which daf" and "how long", and the package speaks indices and days. The
   `LogFold` left its signature: nothing in it read the fold any more, and a parameter that does
   nothing is a quiet lie about where the answer comes from. `review_due_test`, `plan_review_test`,
   `day_ledger_test` (the add-back for a review ticked today) and `plan_ask_test` 48/48 all stayed
   green with no expectation changed.

   **The rate crossed after it, and the crossing was earned twice over.** `PlanRate.of` is now a
   translation of `standingFor`'s answer: `plan_rate_test`'s whole body (60 cases with
   `plan_targets_test` and `ask_reaches_solvers_test`) runs through the package with **one**
   expectation rewritten — the one that handed the standing a hand-made `AskAmount`, now a real
   boundary plan through the production door.

   The package had to grow two things first, and both are bugs it would have shipped:

   * **A denominator with a beginning.** The window started at the first mark, so a plan begun three
     weeks ago and worked on once read as a brilliant streak — the precise opposite of the question
     the plan screen is opened to answer. `Plan.startsOn` now carries the start day; a start in the
     future is a plan that has not begun, not a slow one.
   * **A recent window** (`recentPerDay` / `recentDays`), because the screen shows both rates and the
     span each covers. A young plan has a seven-day window three days wide, so the span travels with
     the rate instead of being assumed from the window size.
   * **"Done as of" the day asked about, not as of now** — a plan must not report itself finished on
     the day it finishes — and **a correction withdraws the work**: five dapim ticked and one
     un-ticked later is four dapim of work, so the rate agrees with the count beside it.
   * **What counts as learned is supplied, not assumed** (`requires`), the same shape as the calendar
     `askFor` is not allowed to know (`R15`): a daf with only a mefaresh ticked is not a daf learned.
   * **A boundary's ask was shrinking during the day.** `askFor` read the position *on* the day, so
     the same day answered 12 at breakfast and 9 at lunch. It now reads the position before the day
     (`R9`, `R26`), and two `self_check` checks pin it.

   **"Still owed" crossed with it.** `Recompute.shortfallAsOf` is `owedBy`'s answer: everything the
   plan asked for on the days it has run, less everything learned by the end of that day. It is a
   *different question* from the package's `shortfallBefore` — the per-day catch-up add, bounded to
   thirty days on purpose — and the two are now stated as such in both places, because reading one
   as the other gives a debt that resets itself every month. `recompute_test`'s body runs through the
   package with its expectations unchanged; the two tests that handed the shortfall a hand-made
   `AskAmount` are boundary plans through the production door now, and `_flat` is deleted.

   **Pacing walked to the package too.** `PacingSolver.forFinish` and `finishFor` are `paceFor` and
   `finishFrom` — one forward walk over the days the plan asks for something on, in each direction.
   `PacingSolver.horizon` is now the package's `paceHorizon` rather than a second copy of the same
   number, because two horizons are two answers to "how far ahead is too far".

   **The step's own standing crossed too.** `PlanTargets.current`/`forItem` asked where *one step*
   stands: its scope, its own marks, and its rate over the days *it* asks for something on. The plan
   and the step answer different questions — a chain of four sefarim moving thirty a day says nothing
   about whether *this* sefer lands by its date — so the package grew `itemStandingFor` (an
   `ItemStanding`: done, size, recent rate, asking days) and `askedForItem`, the per-item twin of
   `_askedOn`. Thus `day_amount.dart` and `plan_run.dart` left `plan_targets.dart` altogether: the
   scope, the as-of count and the asking days are all the package's now.

   **Two shapes the crossing had to write down, both found by suites:**

   * **A plan with no rule asks its stated amount every day.** `DayAmount.of` falls back to
     `unitsPerDay` on any day — a plan's rule decides which days a *step* speaks on, not whether the
     plan asks at all — so the conversion now emits one `AnyDay` row for a plan with no assignments.
     Converting it to no rows made a plan with a target read as asking nothing, which is the one
     answer a rate may not give.
   * **A category scope keeps the app's arithmetic, out loud.** A plan may name a *category* (the
     calculator's "all of Shas"); the package's scope names one sefer, and expanding a category into
     one item per leaf would change what a step is. So for that one shape `PlanTargets` counts with
     the app's `PlanRange`/`PlanRunProgress` and the stated table, in a branch whose comment says
     why. Every other shape is the package's.

   What is left of the app's own arithmetic is `DayAmount.of`, which answers "a rate with
   no page to put it on" (a plan with no scope, a category, or one whose units the catalog cannot
   see).

### Step 9a — the way back, and the three bugs it found on the way out

Adoption's last move is the app *holding* a `model.Plan` instead of a `LearningPlan`. That needs the
pair to be reversible, so `lib/domain/usecases/model_to_plan.dart` is `PlanFromModel.of(model.Plan,
Catalog) -> LearningPlan` — the exact inverse of `PlanToModel.of`, proved by
`test/domain/plan_round_trip_test.dart`: sixteen shapes (a rate, a weekday, a date, a range, a kind of
day, an adjustment row, a day of the month, a Hebrew day, a boundary, an override window, a sub-range,
an open end, a step deadline, a chain, a later start, a review step) go out and come back and are
asked on 32 days, and must answer identically.

**The asymmetry is the finding, not a defect.** The package keeps *when* and *how much* in one row;
the app keeps firing in `assignments` and amount in `when`. So the way back recovers the rate from the
`any` rows, the table from the holdable conditions, and the firing rule from the conditions the app's
table cannot hold (a day of the month, a Hebrew day) — which is the one shape where "a rate plus a
firing rule" is the only home an amount has. A condition the table cannot hold whose amount is *not*
the rate is refused by name rather than written as the rate, and so is a `CycleScope` (a cycle's unit
comes from the calendar, and `PlanItem` has no field for it).

**The way out had three real gaps, all found by asking it to come back:**

1. **`plan.overrides` were converted to nothing at all.** A `PlanOverride` is a run of days an
   assignment does not fire on — which the package already says, as a row that asks for no unit
   (`AskNone`), and which is *not* a row of `0` (`R4`). An old plan kept asking on days its owner had
   moved it off. Now one `OnRange` row with a null amount per window, for the assignment the
   conversion actually reads.
2. **`Plan.pacing` was never passed**, so every converted plan read as having no target — "no target"
   being a different plan from "finishes by a date". `Item.pacing` was filled with the *plan's*
   pacing, which made a step's own `finishBy` (`R22`) invisible in the package and made "this step
   has no deadline" indistinguishable from "this step shares the plan's". A step now carries its own
   deadline or nothing, which is the package's own `_targetOf` fallback.
3. **`unitsPerFiring` cannot come back separately**, because it *is* a row's amount. The round trip
   writes the rate there and the file comparison normalises it — with the reason in the test, since a
   "same file" assertion that quietly drops a field would be a snapshot, not a proof.

### Step 5b — the day's rows are the package's

`DayLedger` was the last place in `lib/` that decided *which units a day offers*: the position, the
wrap, the per-pass occurrences, and the three states (`R2`: done here, done elsewhere, recorded but
not counted). `model.DayLedger.build` already did all of it, and `unitsFor` is now a translation —
rows out of the package, back into the app's `LedgerUnit` — with the walk kept for the one shape the
package cannot scope (a **category**: "all of Shas", the calculator's goal), in `_unscoped`, named.

Four rules had to move into the package for the crossing to be honest, and each was found by a
suite rather than by reading:

1. **`doneHere` is per occurrence** (`R6`, the app's `#50`). A plan asking for a unit three times has
   three rows, and the second is satisfied by a second tick *today* — the package's `doneOnFor` said
   "done once, all three satisfied". `LedgerRow` now carries `passes`/`passesOnDay` and the state is
   read from them.
2. **`Log.passesOn` / `passesOnFor`** — the per-day twin of `passes` — and **`passesBeforeFor`**,
   because "already done on an earlier day" must not count a tick dated after the day being read.
3. **A review row is on the list for the whole day** (`R9`). The due set is this morning's, so a
   review ticked today has already left it; the ledger adds back the day's own `done` marks — and
   *only* those, because a chazara recorded from the unit screen restarts the clock and must not be
   offered again. The package's review branch also stopped guarding on the ask, which is what made
   the ticked row vanish.
4. **A step's own rows say when it runs** (`R3`), including a rest: a review step with a table of
   its own is converted as *those* rows (positive ones), so "the chazara rests on Shabbos while the
   learning carries on" survives the conversion. Before this, the step's table was dropped and it
   inherited the plan's days.

And **the position a day's list starts from** — the one thing here that is not a port but a
decision: the package read yesterday's position, which is right for keeping the list still, but it
dropped a unit that was ticked years ago *and* again today. The day sheet lost the row for the tick
the user had just made. The rule is now "where the plan stood, or the first unit whose newest mark
is today, whichever is earlier".

### Step 9 — what is left, and the one thing that gates it

`comtai` #3 said "`lib/` adopts the model package's own types". After step 5b the *numbers* are the
package's everywhere; what remains is the **row table's resolution** and the app's plan-shaped
plumbing. The first is now done, the second is gated, and the gate is worth writing down because it
decides the shape of everything after it.

**Done: `WhenTable.amountFor` is `rowsAmount`.** The precedence `date > range > weekday > dayType >
any`, the later row winning among equals, `add` rows summed whatever their specificity, `0` as a
deliberate day off, and the base as what the table says nothing about are one statement about a table
of dates. It lives in the package now (`rowsAmount`), the app keeps the *table* (that is how a plan is
stored and edited) and asks the package what it says. Eight `self_check` checks pin it, including the
two the crossing had to settle: **a `set` row of `0` is a day off and the base must not leak through
it**, and **a malformed row is not a rule that never fires, it is not a rule** — a `WhenRow` with no
date is dropped rather than mapped to a condition that matches nothing.

The crossing also fixed a real disagreement: `askFor` broke ties between equally specific rows by
keeping the **first**, while the ruling and `rowsAmount` both say the **later** one wins — the row
added yesterday is the correction. A plan with two Friday rows of 2 and 6 asked 2 in the day sheet
and 6 in the editor.

**Gated: `LearningPlan` → `model.Plan` as the stored type, and with it `PlanItem`, `PlanCopy`,
`PlanRange`, `PlanProgress` and `DayAmount`.** The gate is the **unit space**, and it is not a
detail:

* the package counts a sefer's units from **1** (`NodeScope.startUnit`); the app counts the
  **printed** numbers a masechta carries (Shabbos starts at daf ב, so `unitOffset: 2`);
* the app's log stores printed numbers in a drift column, the fold indexes them, the catalog defines
  them, and every screen prints them;
* so a stored `model.Plan` would be in index space while the log beside it is in printed space — two
  spaces in one file, which is worse than the one conversion we have.

Crossing it means migrating **the log's durable unit numbers** — every event, in the drift table and
in every backup — into index space. That is a data migration whose correctness depends on
`CatalogNode.unitOffset` never changing, and it is *backwards*: printed numbers are stable when the
catalog's offset is corrected, indices are not. A catalog fix that moves a sefer's first daf would
silently re-date every historical tick.

**So the boundary conversion is the destination, not a staging post.** What step 9 was really asking
for is that nothing in `lib/` *computes* a model rule beside the package — and after this step that
is true: what is left in `lib/` is storage and translation, which the plan's own audit table calls
`R1`'s "one door, not yet the package's". `PlanCopy` stays for the same reason (it copies the app's
own fields, which the package has no counterparts for: `displayCalendar`, and the legacy
`unitsPerDay`/`when`/`assignments` that old files still read).

**Sequencing rule**: a step is only "adopted" when nothing in `lib/` computes the same thing beside it.
The parity test is the gate for the first three; from step 4 on the gate is the suite, because there is
nothing left on the other side to compare with.

## Audit against the plan — R1…R25

| Ruling | Status | Where |
|---|---|---|
| R1 one write | **model**: one event shape (`Mark`), one append (`Log.append`). **app**: every surface marks through `LoggingService.markDone`/`markUndone`, which is the one writer — so the app has one door too, just not yet the package's | `log.dart`, `logging_service.dart` |
| R2 provenance is membership | done — two folds, whole-log and per-plan | `log.dart`, tested |
| R2a start from a stated position | done — `NodeScope.startUnit`; the app's is the advanced editor's *from* field (`range-from-<itemId>`), which writes `PlanItem.startUnit` | `plan.dart` |
| R3 rows per item | done — `Row` with `itemId` | `plan.dart` |
| R4 `none` ≠ `0` | done — `AskNone` vs `AskCount(0)` | `ask.dart`, tested |
| R5 review reads marks | done — and **self-review is legal**; the plan in the appendix reviews itself | `review.dart`, tested |
| R6 wrap = multiplicity | done — `wraps` + `occurrence` | `ledger.dart`, tested |
| R7 cycle is a scope | done — `CycleScope` + a `CycleUnit` callback; the calendar is the caller's | `plan.dart`, `ask.dart` |
| R8 a target never changes the ask | done — `FinishBy` never enters resolution; `requiredPerDay` offers the rate to adopt | `rate.dart`, tested |
| R9 the door is the intent | the package carries `planId` on the mark and has no opinion about screens; the app's surfaces pass the plan id of the row that was touched, and a grid mark passes none (that is `R2`'s null-plan cliff, accepted) | `log.dart`, `logging_service.dart` |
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

### F1 — The app still runs its own model (High, **step 1 landed**)

Step 0 of the sequencing was *move* `lib/core` + `lib/domain` into the package. What was built is a
**rewrite against the document**, not a move. That was the right call for this branch — moving 40k
lines while changing their semantics would have mixed a refactor with a redesign — but it means two
models exist until adoption, and the app is unchanged. Adoption is steps 1–3 of the plan and is the
next piece of work, not a detail.

**Step 1 (day kinds) is now in the app**, and it is the first place the two models meet:

| Piece | Where |
| --- | --- |
| the package as a dependency | `pubspec.yaml` — `chovos_model` by path; still zero pub deps, zero Flutter |
| the kind table and the days | `lib/application/day_kinds.dart` — `Kind`/`DayKindAssignment` are the *package's* types, so the app and the CLI mean the same thing by a kind id |
| what a day asks for | `Plan.dayTypeAmounts` and `DayAmount.of(..., dayTypes:)`, precedence **date > weekday > kind of day > base** (`R3`) |
| one lookup, every fold | `DayLedger`, `Reflow`, `Spillover`, `PlanRate` all take an optional `DayTypesOf`, so the calendar, the day sheet, the reflow and the projection cannot disagree |
| marking | the day sheet's *Day type* line: name a kind (it marks that day), toggle it, or mark a range |
| a plan's amount on a kind of day | the advanced plan editor, beside weekday and date overrides |
| surviving a backup | `PrefKeys.dayKinds` is per-profile, exported in `toBackup`, cleared with the rest |

Two boundaries are deliberate. The app keeps its own `Day`; both are an ordinal since 1970-01-01, so
the crossing is `Day(ordinal)` and back — one line each way and no calendar in between. And the app's
old folds (rate, reflow, ledger) keep their signatures, gaining an **optional** lookup that defaults
to "no kinds": the behaviour of a profile with no kinds marked is bit-for-bit what it was, which is
what lets this ship without touching the engine underneath.

Still open from these steps: the write doors (`today_screen`, `cycles_screen`) do not yet stamp the
plan id (`F14`), the grid and the tree still write `null`, and the pickers have not adopted the
package's units (`R18`).

### F2 — The unit maps have no data (High, **closed**)

`UnitMap`, the bigger-half rule and `boundaryRemaining` are implemented and tested against a fixture.

`chv catalog import assets/catalog/catalog.json` reads the app's own 268 leaves into sefers, and
derives the primary unit the catalog lacks: **76 Bavli and Yerushalmi leaves get two amudim per daf**
(Berachos 63 dapim → 126 amudim), 178 perakim leaves keep perakim, 14 siman leaves keep simanim.

**The map now exists for 74 sefers and 579 perakim**, in `assets/catalog/perakim.json`. It is not
recalled or derived: `tool/extract_perakim.py` reads it out of a local Otzaria library
(`seforim.db`), whose per-book table of contents is the Sefaria structure and whose lines are
addressable — `Chapters` for the Bavli (`ברכות, יג., טז`), and for the Yerushalmi a `Vilna` toc with
the perakim above and each `דף א.` / `דף א:` beneath them. `chv catalog import` picks the file up from
beside the catalog.

**The refs are `daf + amud`, not daf numbers, and that is the whole subtlety**: 253 of the 579 perakim
begin on the *second* amud of a daf, and the bundled catalog counts dapim — a daf-space map would move
those boundaries an amud early and be believed. The extractor's own first run had exactly that bug (it
read the amud marker off the line-number field and produced `17a` everywhere); what caught it was
writing Berachos' nine starts out by hand from a printed Gemara as a test, which is the one assertion
in `test/data/perakim_test.dart` that does not depend on the extractor agreeing with itself.

**Five sefers are absent, each for a stated reason**, because an absent map is a sefer that cannot be
asked for "a perek a day" and a guessed one is a wrong answer:

* `Shekalim`, `Kinnim`, `Middos` — no Bavli base book in the library; the cycle takes Shekalim from
  Yerushalmi and the other two from Mishnayos, so their pagination is the cycle's, not the Bavli's.
* `Tamid` — the library's book starts at daf 25, the catalog starts the sefer at 26 (the shared
  Kodashim run, `F19`), so its perakim do not land in the catalog's own units.
* Yerushalmi `Shabbos` — the toc repeats `92a` for its last four perakim, so there is no boundary to
  read. A map claiming four perakim begin on one amud would be a wrong answer in the shape of a right
  one, and `UnitMap` requires strictly ascending starts — which is the type doing its job.

**The Yerushalmi half paid for itself before it shipped** (`F25`, below): reading its daf counts out of
the same source showed that every one of the 39 was wrong in the bundled catalog.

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

### F10 — `Spillover.slide` is `catchUp` wearing a different name (Low, **closed**)

**Update:** `Spillover.slidFinish` computes where a slid plan ends, over the days the plan actually
asks for something (`PacingSolver.finishFor`), and five tests pin it: a deficit pushes the finish
out, a rest day does not absorb it, the other two modes never move it, and no rate means no lag.

**Display is landed too.** `PlanTargets.chain` now carries `TargetCheck.slidTo` — the date a slid
plan really ends, or null — and the plan screen's *By when* panel prints it under the chain's
target ("Missed days so far move the finish to 2026-03-21."). The five domain checks and two screen
checks say the same thing from both sides: a slide moves the end, the other two modes never do, and
a step's target has no `slidTo` at all because a step does not move the plan's own end.

Two decisions worth naming, because both were silent before the tests forced them out:

* **The debt is `Recompute.shortfallAsOf`, not a fresh subtraction.** It is the number the plan
  screen already calls "still owed", and it counts today's work — the day you are looking at is the
  one whose work you most want counted.
* **The debt is absorbed at the plan's own amount (`DayAmount.of`), not at `DayAmount.forPlan`'s
  sum.** The two differ by the number of items, so mixing them would slide a two-sefer chain at
  double its rate. `chain`'s openness test now uses the same reading, so one function feeds both the
  check and the slide.


Both add the shortfall to today's ask; the only difference the plan promises is where the finish date
lands, and that projection is not implemented. The enum documents this where it is defined rather than
pretending. Small, and isolated to `rate.dart`.

**Deliberately not fixed in this pass, and the reason is a decision rather than a lack of time:**
"slide" is not "catch up more slowly". Sliding a plan moves every *future* ask later by the shortfall,
which means the finish date moves — and a finish date read from a projection is exactly what `R8`
forbids being a source of amounts. Getting this right needs the projection computed from rows and
compared against the plan's own target, which is step 5's pacing solver. Doing it before step 4 (rows
per item) would mean sliding dates that step 4 then re-derives, i.e. the work would be thrown away.
Pinned here so the equivalence is a recorded state, not an oversight.

### F11 — An undone mark still counted as done for catch-up (Low, **fixed**)

`shortfallBefore` counted distinct units *marked* on a day for the plan, without replaying that day's
`undone` events — so a tick taken back still paid the debt down, which is the direction that must
never be wrong: it hands back a smaller catch-up on the day the catch-up is the whole point. Bounded
to a 30-day window, so the error was a nudge's size rather than a schedule's, which is why it sat
open this long.

**It lived in the model package, not in the app.** `lib/`'s answer to the same question goes through
`PlanRunProgress.doneUnits` → `LogFold.doneAtFor`, and the fold has always replayed `undone` and
taken the unit out of every plan's index. That is the app having no second answer left to get wrong,
and it is what folding once was for.

The fix is the same rule the day sheet reads: the marks name *which* units were touched that day and
`Log.doneOnFor` decides what each ended up as, so `done, undone` is not done, `done, undone, done` is
done, and a tick outside the item's range pays for nothing. Read per unit rather than by scanning the
scope, so the cost stays with the marks rather than with the sefer.

Pinned by four model conformance checks and two app checks (`test/domain/recompute_test.dart`, "a tick
taken back").

### F12 — The display scheme is absent (Low, **closed as a decision**)

R18's "show me dapim" is a presentation choice; the package deals in primary units only, and `Sefer`
carries no *preference* — `dafOf` and `primaryRangeOfDaf` widen a unit for display, which is the whole
conversion a scheme needs.

**The trap is one line away, and it is worth the paragraph.** A sefer's `unitName` is not a label over
its units: it is **the scheme the stored units are in**. The bundled Shas counts **dapim** today
(`Berachos`, 63; `unitOffset: 2`), so `unitIndex == daf`. Making those sefers amud-primary — which is
what R18 calls the finest unit for Bavli — would not be a display change at all: it would re-interpret
every mark ever written against them (`amud 24` is not `daf 24`), and the log is never re-tagged. So:

* **The scheme lives on the sefer, and old marks keep their meaning.** A sefer authored as amudim is
  amud-primary from its first mark; changing an existing one is a data decision the product has not
  taken, and `Sefer.fromJson` reads the scheme it is given.
* **`dafOf`/`primaryRangeOfDaf` only widen.** They convert a *finer* primary to a coarser word (amud →
  daf, exactly `2d-1`/`2d`), and **refuse** on a sefer whose primary is already coarser (a perek-only
  sefer has no daf), which is the difference between a display word and an invented one.
* **The preference has nothing to act on yet**, so it is not built: no screen shows a scheme the
  catalog cannot produce, and a switch that changes no pixel is the "invisible mass" `§2` warns about.

Pinned by three checks in `self_check` (`a daf-primary sefer is its own daf`, `one daf is one unit of
it`, `a perek-only sefer has no daf to show`), so the rule is not an assumption about the bundled
data.

### F13 — Conformance vectors are a runner, not a file (Low, **fixed**)

Guard 8 in the plan asked for `test/conformance/*.json`. What existed was `tool/self_check.dart`: a
dependency-free runner, and a stronger harness for a port than a data file because it encodes the
*reason* beside the number — but not the artefact the guard names, and `test/conformance/` was an empty
directory with nothing in it to judge a port by.

**Both now, and neither alone.** Two vector files (`core.json`, `spillover.json`, 18 cases) are a
document plus questions with hand-derived answers, replayed by `tool/conformance.dart`.
`tool/self_check.dart` calls the same replay and folds it into its totals, so a vector that stops being
run fails `self_check` — the failure mode every vector file eventually has. `self_check` is now **120
checks** (102 + 18), and the format is in `test/conformance/README.md` with the six ops a port must
implement.

**The vectors paid for themselves in the same change**: writing them found four defects
(`F21`–`F24`) that no existing check had asked about, three of which made a number the package hands
out wrong. That is the argument for the artefact, made by the artefact.

### F14 — The non-day-sheet write doors still write no plan id (High, **fixed**)

`R2` makes provenance membership: a plan's ledger counts a unit only on a mark carrying *that plan's
id*. The day sheet stamped it; three other doors did not, so a user who ticked on the Today screen or
inside a cycle got a mark that counted everywhere except toward the plan — and the day sheet afterwards
said *"recorded, not counted for this plan"* about work they had done for that plan.

**The index.** `LogFold.doneAtByPlan` with `isDoneFor(planId, node, unit)` and `doneAtFor(...)`, folded
from `event.planId` and cleared on a full un-mark — including an un-mark that carries no plan id,
because a grid un-tick still takes the work back and no plan may keep claiming it. `doneCountByPlan`
came with it: a plan that asks for a unit three times is still owed the second pass after the first is
ticked, so the per-pass arithmetic stayed and only its **scope** changed. Swapping in "does the plan
have this unit at all" would make every repeat plan read as done after one tick, and a test caught it.

**The switch, six readers at once** — so the app answers one way:

| Reader | Now asks | Where |
| --- | --- | --- |
| `PlanRunProgress.doneUnits` / `_isDone` | learned **for this plan** | `plan_run.dart` |
| plan position (`nextUnitUnder`, `_doneUnder`) | learned **for this plan** | `plan_position.dart:113,346` |
| has begun (`hasProgress`) | the plan's own marks | `plan_completion.dart:56` |
| chazara scope | the plan's own marks | `review_due.dart` |
| day ledger | done / done elsewhere / **recorded, not counted** | `day_ledger.dart` |
| cycle display | learned by anyone | `cycles_screen.dart` — **deliberate** |

**The cycle door stays open on purpose, and the reason is not laziness.** `R2` says a mark made on a
grid is a claim about the learner and belongs to no plan; the legacy cycle card is that kind of
surface — it shows what *anyone* learned, and a cycle is not a plan in this app. Step 8 made a cycle a
plan **when the user asks for one** (`cycle-as-plan`), and from that moment the day sheet is where its
provenance lives. Stamping a made-up id on the legacy card would invent provenance that the user never
expressed, which is the one thing `R2` forbids.

**The third state is shown, not hidden.** A learned-but-uncounted row reads *"Recorded in your log, not
counted for this plan — tick to count it here"*, and that tick writes the plan's own mark. Two widget
tests hold it: the row appears and the day does **not** read done; the tap adopts it.

**The cliff is accepted, not discovered.** Every mark written before the doors stamped an id carries
`null`, so on the day this lands every existing plan reports zero progress until the user adopts the
work — `L1`'s mitigation is what makes that survivable, and there are no users yet.

### F16 — "How much does the plan want today" has two answers (Medium, **narrowed**)

`DayAmount.of(plan, …)` returns the plan's own table (a chain of four sefarim at "ten a day" is ten);
`DayAmount.forPlan(plan, …)` sums the items (that same chain is forty). Both are documented as
answers to the same question, and until this step both had callers — `PlanTargets.chain` used the
sum for its openness test while `Recompute.shortfallAsOf` and `DayLedger.unitsFor` used the plan's
own table. On a two-sefer chain that is a factor of two between the debt and the rate it was being
drawn down at.

The sum has no caller now (`plan_targets.dart` reads `of`, matching the ledger and the debt), and
`forPlan`'s doc says so. **The real question is the ledger's, not this audit's:** `unitsFor` fills a
day's amount by walking `PlanRange.rangesOf` in order, so a multi-item plan works through the first
sefer until its amount is met and never reaches the second. Splitting a day across items is what
`forPlan` describes, and it is step 9's subject. Until then: one reading, `of`, everywhere a day's
amount is counted.

**Step 7 narrowed it, and showed which half is real.** A review step is the first item whose amount
*is not the plan's rate*, so the ledger now has exactly one place where an item speaks for itself:
`unitsFor` appends each review step's due set **after** the sefer work and outside the `amount`
gate. That is composition by exception, and it is the right shape for a derived scope — a review is
work over units the plan already covered, so it cannot be part of the plan's count of them. What it
does **not** do is divide a day between two *sefer* items, which stays step 9's question and stays
`of`'s answer today. `DayAmount.forItem` now returns 0 for a review step so no file can state an
amount a derived scope does not have.

### F17 — A review is a mark with no plan (Low, **fixed**)

`markReview` took a date, a duration, notes and layers, but no `planId`, so every review pass was
written unowned. That was invisible while nothing read reviews per plan and became the whole of the
problem the moment `R20` needed *"a review restarts the clock"*: there was no clock to restart, and a
unit reviewed from the step that asked for it stayed due forever.

Fixed in two halves: `markReview` takes a `planId`, and `LogFold.touchedAtByPlan` keeps the plan's own
last touch — learning *or* reviewing — beside `doneAtByPlan`, which keeps "when did this plan learn
it" and must not move for a review. A pass recorded from the chazara screen belongs to no plan in the
same way a grid tick does (`R2`), so it restarts nobody's clock.

### F18 — Two review mechanisms, and two types called `ReviewDue` (Medium, **fixed**)

Step 7 added a review mechanism without noticing the app already had one, so the app now answers
"what should I review today" twice:

| | shipped before step 7 | added in step 7 |
| --- | --- | --- |
| where it lives | `LearningPlan.review` → `PlanReview{windowDays, when}` (`plan_review.dart`, 339 lines) | a review `PlanItem` (`reviewOf`, `windows`) |
| when it asks | `ReviewWhen`: a date, a weekday, or every *n* days | the item's own `when` rows (`R3`) |
| what it asks | one window, `[day - windowDays, day)` — a **band** | `windows` — **minimum ages**, unioned (`R20`) |
| repeat | once: a unit with `chazaraCount > 1` is never due again | a pass restarts the clock (`R20`) |
| whose marks | the plan's own (`doneAtFor`) over the plan's ranges | the plan's own (`touchedAtByPlan`) |
| type returned | `ReviewDue` (`plan_review.dart:13`) | `ReviewDue` (`review_due.dart:9`) |

Two classes with one name is the smaller half of this. The larger half is that both are wired into
screens: the advanced editor has a review section for the old one and an *Add a review step* button
for the new one, `plan_screen.dart` and `plan_rate.dart` read the old, and the day ledger shows the
new. A user can set both and neither knows about the other.

**`R20` is the target shape** — a review is a scope on an item, with windows and no stored schedule —
so the old one goes. What it costs is one thing, and it is worth stating plainly: **`ReviewEveryDays`
is not expressible as a window.** "Review every seventh day" is a schedule; "review anything at least
seven days old" is a scope, and the scope asks every day. That is the change `R20` chose on purpose
("a review you skipped is still owed tomorrow"), and it means the mapped item asks for the same work
on more days rather than different work.

Work order, in one commit per line:

1. `LearningPlan._whenFrom`-style boundary: an old `review` block becomes a review `PlanItem` whose
   windows are `[windowDays]` and whose `when` rows are `ReviewOnWeekday → weekday 1`,
   `ReviewOnDate → date 1`, `ReviewEveryDays → no rows` (all days). The old field stays readable and
   is **not** written back once the item exists, so importing twice cannot duplicate the step.
2. `PlanReviewFold`, `PlanReview`, `ReviewWhen` and the old `ReviewDue` are deleted; `plan_screen`,
   `plan_rate`, `application/plans.dart` and the editor's review section move to the item.
3. The editor's review section and its ARB keys go with them; "Add a review step" is the one door.

**Fixed, in one commit.** `plan_review.dart` is deleted; `LearningPlan.review`,
`PlanStanding.review`, `PlanReviewFold` and the old `ReviewDue` are gone; there is one `ReviewDue`
(`review_due.dart`) and one review step. The app's three readers moved:

* `LearningPlan.fromJson` maps an old `review` block to a review step (`_reviewItem`), with a
  **deterministic id** so importing twice cannot produce two steps, and nothing is written back —
  `toJson` has no `review` key any more, so a second import of the same file finds nothing.
* `planReviewDueProvider` asks `ReviewDue.forPlan`, which unions every review step's due set once.
  `ReviewDue.asksOn` was the ledger's private `_reviewAsksOn` moved out, so the plan screen and the
  day ledger ask *one* function whether a step runs today rather than two.
* The advanced editor's review section (kind radio, window field, weekday buttons, date picker,
  "every n days" prompt — `_ReviewKind` and 12 ARB keys) is deleted. *Add a review step* is the one
  door, and it already carries windows and its own rows.

Two copy changes follow from the model rather than a mood: "Not a review day." became "Nothing is due
a review today." (there is no schedule to be off any more, only a scope that says nothing is old
enough), and "Learned {date}" became "Last learned or reviewed {date}" (the clock a window counts from
is the *touched* clock, so a review moves it).

### F19 — Daf Yomi cannot be derived from the catalog as it stands (Medium, **fixed in the data**)

Step 8's first half is "cycles become built-in plans, Daf Yomi first". The plan shape is ready: one item
over the whole Bavli, `wrapsRange`, `any -> 2`, and a start unit taken from the cycle's position on the
day the plan is created. **The catalog underneath it is not the cycle**, in three measurable ways.

1. **A masechta is missing.** `assets/catalog/catalog.json` has 37 Bavli leaves under `shas`; the cycle
   has 38. `Shekalim` — 22 dapim in the cycle's edition — is nowhere in the file.
2. **The order is not the cycle's order.** The catalog runs `... Shabbos, Eruvin, Pesachim, Rosh
   Hashana, Yoma, Sukkah, Beitza ...`; the cycle runs `... Pesachim, Shekalim, Yoma, Sukkah, Beitza,
   Rosh Hashana ...`. A wrapping range walks the catalog's order, so a plan built on it would jump
   backwards and forwards between masechtos every few days.
3. **The total is short.** The catalog's leaves sum to **2684**; the cycle is **2711** dapim (this
   number is the one thing here that is certain). The 27-daf gap is not spread evenly, and I cannot
   say from the file which masechtos carry it — `Tamid`, `Meilah`'s shared pagination and `Middos` are
   the candidates, and guessing which is how a plan puts the wrong daf on the wrong day and is
   believed for a year.

What is therefore needed is **a verified table** — masechta, position, daf count — from a printed
edition, not from my recollection and not from an even split. Until it exists, a built-in Daf Yomi plan
is a plan that is wrong by a known amount on a known day, which is the one failure mode this whole
redesign is against.

**Fixed in the data, from the published cycle.** `assets/catalog/catalog.json` now carries 40 Shas
leaves in the cycle's order summing to 2,711: `Shekalim` (21) added between `Pesachim` and `Yoma`,
`Kinnim` (3) and `Middos` (4) added after `Meilah`, `Tamid` corrected from 9 to 8, and `Rosh Hashana`
moved after `Beitza`. The three small masechtos of Kodashim share one printed pagination run with
`Meilah`, so their `unitOffset`s continue it — `2, 23, 26, 34` rather than four restarts at 2 — which
is the difference between a daf number and a page number no edition has.

**Two caveats worth keeping.** `Shekalim` is 21 dapim in the edition the current cycles use; a catalog
edited against an older printing would say 22 and should be argued with rather than changed quietly.
And the counts are the *printed* ones, which is what this catalog means by a unit — daf, not amud,
matching `unitOffset: 2` and `name`-level labels everywhere else under `shas`.

`test/data/daf_yomi_catalog_test.dart` pins the whole table (order, per-masechta counts, the 2,711 sum
and the shared offsets), so the next catalog edit that moves a daf fails a test instead of surfacing a
year later as a wrong page on a real day.

**The plan itself.** `lib/domain/usecases/daf_yomi_plan.dart` is one item over `shas`, `wrapsRange`,
`any → 1`, `ignore` (the cycle moves for everybody; a missed daf is not a debt), starting at today's daf.
`core/daf_yomi.dart` gained `dafYomiBavliOn` — and, with it, two traps worth naming:

* `getMasechtaNumber()` counts **from zero**, because it indexes the library's masechta list. The shift
  happens once, in that function; a caller doing it again would read every position one masechta early,
  which is the quiet version of the bug.
* The mapping is keyed by **number, not name**. `kosher_dart` spells nine masechtos differently from the
  catalog (`Beitzah`/`Beitza`, `Megillah`/`Megilla`, `Chagigah`/`Chagiga`, `Kesubos`/`Kesuvos`,
  `Gitin`/`Gittin`, `Bava Kamma`/`Bava Kama`, `Horiyos`/`Horayos`, `Arachin`/`Erchin`, `Midos`/`Middos`),
  so a name-keyed map would have been a table of misspellings waiting for the next one.

The proof is `test/domain/daf_yomi_plan_test.dart`: 2,711 consecutive days of the 14th cycle must yield
units `1 … 2711` exactly. That one assertion covers the order of forty masechtos, every daf count, and
the four that share `Meilah`'s pagination — because a mapping that is right masechta by masechta can
still be off by one at a boundary, and a boundary is where a wrong page lives. Positions the catalog
cannot hold (daf 65 of Berachos, masechta 41) are refused rather than clamped.

The door is one button on the cycles card, shown only for Bavli (the Yerushalmi cycle has no catalog
subtree) and only while the plan does not exist — an offer that outlived its plan would be an
invitation to overwrite one the user had since personalised.

**The second half of step 8 is done too: goals are a query.** `GoalEvaluator`,
`GoalsController`, `goalStatusProvider`, `lib/features/reports/goals_section.dart`,
`lib/features/common/goal_status.dart` and the `goals:<profile>` preference are deleted. What
replaces them:

* **`TargetSetting`** (`lib/domain/usecases/target_setting.dart`) — the one writer. A date set from a
  sefer's flag or carried out of the calculator goes on the step that already covers the sefer
  (`PlanItem.finishBy`), or into a plan made for it, which also gets the base rate the date implies.
  The date is **always on a step, never on the plan's pacing**, so the banner that reads it and the
  button that removes it look at one field.
* **`plansWithTargetsProvider` / `nodeTargetProvider`** (`lib/application/targets.dart`) — the report's
  list and a sefer's banner, both read through `PlanTargets`, which is what the plan screen reads.
  `PlanTargets.forItem` was extracted from `current` so "the step in hand" and "the step over this
  sefer" are one body.
* **`TargetLine`** (`lib/features/common/target_line.dart`) — one rendering of a target, and
  `report_guard_test` now bans `planTargetsNeeds(` outside it, because that is exactly the drift
  `goal_status.dart` used to exist to prevent.

Three things the migration changed in the app's own words, each because the model changed:

* **The calculator's "By date" answer moved onto the model** — `PacingSolver.perDayFlat` instead of
  `Predictor.requiredPerDay`. Whole units, because a plan asks for whole units: "learn 1.69 a day"
  was a rate no day could ever ask for, and following it exactly still finishes late.
* **`planTargetsNeeds` said the wrong noun** (`F20`, below).
* **"Clear settings" no longer claims to remove goals**, and a restore-everything no longer counts
  them: a plan travels in the settings map, which that mode already replaces wholesale. A warning
  that names the wrong object invites the press.

**A v7 file's `goals` map is still read.** `BackupService` stopped writing the key (v8) and keeps
parsing it; the import turns each entry into a plan step through the same writer, against the
**merged** catalog and the log as it stands *after* the file's own custom sefarim and events have
landed (`mergeCatalog` was extracted from `mergedCatalogProvider` for exactly this). A sefer the
catalog does not know is skipped rather than given a plan over nothing.

**Two bugs the tests found, both worth the paragraph.** The banner's undo reached through the
`ConsumerWidget` that *owned the banner* — and removing the last target removes the banner, so Undo
ran against a disposed `ref` and silently did nothing; the notifier is now captured before the write
(the same thing the goal code did, for the same reason). And `target_setting.dart` computed its day
count from a `Duration`, which `day_math_guard_test` caught: a calendar day is 23 or 25 hours twice a
year and `inDays` truncates the 23 to zero.

**And the table was re-verified against the calculator, not only against the published cycle.** The
danger `F19` left behind is subtler than a wrong count: a plan reads kosher_dart's **position** and
maps it into the catalog's own order, so if the package's list were ever reordered, every count here
would still be right and a day would land on the wrong masechta. `test/data/daf_yomi_catalog_test.dart`
now walks one real cycle — 2,711 days from Berachos 2 on 2020-01-05 — through `dafYomiBavliOn`, the
call the app makes, and compares the cycle's own name for each position with the catalog's leaf. It
passes, and it fails on a swapped name (checked by swapping `Yoma` and `Sukkah` in the spelling map and
watching position 5 go red): the two lists are the same list, in the same order. Nine spellings differ
between the sources, which is why the plan maps by number; the mapping lives in the test, where a tenth
spelling would be a visible change rather than a quiet one.

### F20 — A target line said "days" and meant "units" (Low, **fixed**)

`planTargetsNeeds` was `"Needs {perDay} a day over the {days} days it asks"`, and the value passed for
`{days}` was `TargetCheck.remaining` — **units still owed**, not days. A plan with 24 dapim left and
six open days read "Needs 4 a day over the 24 days it asks": two numbers, one of them labelled as a
thing it is not, on a line whose whole job is to be checkable.

Nothing caught it because the message is only *rendered*, and the test that read it asserted the
sentence as a whole — `find.text('Needs 4 a day over the 24 days it asks')` — so the label and the
number were confirmed together, in the same breath, by a test written from the same reading.

Step 8's second half put this sentence on a **third** surface (a sefer's banner, the report's list,
and the plan screen), which is when a wrong noun becomes three wrong sentences. So the message is now
`"Needs {perDay} a day · {units} left"`, the placeholder is named for what it holds, and the ARB
declares it as `int` — `arb_guard_test` checks the declaration and now fails if a message interpolates
an undeclared placeholder, which is how the missing `@targetSetFor` block was caught in this same
change.

### F21 — `Standing` credited work the user had taken back (Medium, **fixed**)

`standingFor`'s numerator is *unit-days* — distinct `(unit, day)` pairs marked for the plan. It added
every learning mark, so a unit ticked and un-ticked on the same day still counted a unit-day of work.
Ticking five and un-ticking four read as a five-a-day pace, and the rate is what the projection
divides by: a forgiving numerator makes a plan finish sooner on paper than it will.

This is `F11`'s rule in the other number that could break it — *"the last word on a unit that day is
what counts, not the presence of a tick"* — and it survived `F11` because `F11` fixed the catch-up
shortfall and this is the rate. The fix collects the last word per `(unit, day)` and counts the pair
only when it is not `undone`; marks are already sorted by `seq`, so one pass overwrites the right way.
A mark on the same unit on a *later* day still counts again, which is deliberate: re-learning is the
whole progress of an endless plan.

### F22 — A rest day absorbed the shortfall (Medium, **fixed**)

`askFor` added the catch-up shortfall to whatever the day already asked for, including zero. So a plan
with spillover and any debt at all could never have a day off: its declared rest day was handed the
debt, which is the one day the user had explicitly said they did not want to work. `R4` says a zero is
a scheduled day that asks nothing, and `recompute.dart:117` already skips rest days when spreading —
the day sheet was the surface that did not.

The fix is `total > 0` on the spillover branch: a day that asks nothing absorbs nothing. A row that
*adds* to a zero (`any → 0`, `weekday → 2 (add)`) is not a rest day and still catches up, which is why
the condition reads the composed total and not the winning row's amount.

### F23 — A scope with no stated end had no total (Low, **fixed**)

`Plan.coveredUnits` returns `null` for `endUnit == null`, so `Standing.totalUnits` was `null` too, and
the plan screen showed a bare count with no fraction for a plan over a whole sefer — while `askFor`
bounds exactly the same scope by `sefers.require(seferId).unitCount` (`R6`) and asks to the sefer's
end. One scope, two answers about its size.

`standingFor` now resolves a missing end from the sefer it names, for the total *and* for the set the
done-units are counted in. A wrapping scope stays endless on purpose (`#41`), and a cycle scope is not
a set of units at all, so both keep `null`.

### F24 — An ask could exceed the units the scope had left (Medium, **fixed**)

`shortfallBefore` caps the shortfall at the work remaining in the scope, and then `askFor` added the
day's own base ask *on top of the cap*. A scope with four units left and a catch-up debt asked for six,
and `DayLedger` then offered four rows: "six asked" above four ticks, and no way to answer it.

`askFor` now clamps the composed total to the scope's remaining span. **The remaining count is read
from the day *before* the one being asked about** (`R9`): counting today's own marks would shrink the
ask under the user's finger, the first tick cutting six to five. The clamp applies to a non-wrapping
scope only — a wrapping scope is endless on purpose, and clamping it would silently shorten every
Daf Yomi pass.

### F25 — Every Yerushalmi daf count in the catalog was wrong (High, **fixed**)

The bundled catalog's 39 Yerushalmi leaves disagreed with the Vilna edition on **all 39**
masechtos, and not by a daf: Shabbos claimed 141 where the edition has 92, Nedarim 94 against 40,
Yoma 51 against 42, Yevamos 143 against 85. The catalog's own `source` line says it was "ported from
legacy `TasksSetup.java`", and these numbers came across with the rest.

Nothing caught it because nothing had ever compared them to anything. The Bavli had `F19`'s published
cycle to check against; the Yerushalmi had no such table, and a daf count is the kind of number that
looks like data rather than a claim.

**Two independent sources, and they agree.** The Vilna toc in a local Otzaria library gives the last
labelled daf of each book; kosher_dart's Yerushalmi cycle gives the same 39 lengths, position for
position. The catalog agreed with neither, which is what made this a fix rather than a preference. All
39 are corrected (`catalogVersion` 2) and pinned in `test/data/yerushalmi_catalog_test.dart`, whose
table carries both sources' names and the one place they differ. Both checks are one command each:
`python3 tool/extract_perakim.py --yerushalmi-counts` and
`dart run tool/yerushalmi_cycle_lengths.dart` (which prints the lengths and says plainly that its
*names* are out of step with them). The difference:

**Berachos is 68 in the edition and 69 in the cycle.** The toc's last labelled daf is 68a; the cycle
counts 69 days for that masechta. The sefer's extent follows the edition, and there is no built-in
Yerushalmi plan yet, so nothing is off by one today — but a plan built from the cycle would need a
sefer authored with 69, and the test says so where the number is.

What this does *not* do is re-interpret marks: no unit index changed meaning, because a count only
grows or shrinks the **end** of a sefer. A profile that had marks past a corrected count — Shabbos 93
to 141, which no edition has — would now hold marks outside the sefer, and there are no such profiles.

### F26 — The advanced editor dropped the plan's own base row on save (Low, **fixed**)

`WhenTable.ofParts` is the inverse of the editors' view: three maps in, one table out. It carried
across `add` rows — a correction the editor cannot draw — and dropped every other row it does not
show. `WhenKind.any` is one of those. A plan states its base rate as `unitsPerDay` in this app, so no
screen writes an `any` row; but the **model** says the base rate *is* a row (`R3`), a file written
against the model may state it that way, and saving an unrelated change would then have silently
dropped the plan back to `unitsPerDay`.

The rule is now the general one and the comment says so: **a row the editor does not show is carried
across, not deleted.** Only rows the editor *does* show are rebuilt from what it holds.

### F15's remainder — a run of days is authorable (Medium, **partly closed**)

`F15` in the model audit is the observation that the engine can express more than the editor can
ask for. Three of the five `WhenKind`s were authorable; `range` was not, though `R3` opens with it
("just this week, while I'm away, do 1") and the row type had been in the model from step 3. The
advanced editor now has a *run of days* section:

* `WhenTable.byRange` (a **list**, not a map — runs overlap on purpose and the later row wins) and
  `ofParts(ranges: …)`, which writes them between dates and weekdays so the file reads in precedence
  order.
* Three prompts in a row (first day, last day, amount) rather than one sheet: two days and an amount
  do not fit on 240×324, and `promptForDate` is already the app's one way to name a day.
* **An inverted pair is refused, not swapped** — a snackbar, and no amount prompt at all. A user who
  picked the 20th and then the 6th meant something; rewriting it to 6th–20th would invent a stretch
  of days he never asked for. Same instinct as a refused zero-length window (`R20`).
* Tapping a run edits its **amount**, not its ends: every other section works that way, and changing
  the ends is remove-and-add, which cannot silently widen a run the user narrowed.

Four widget checks (shown, saved back unchanged, added through the UI and landing in the file,
refused when inverted, removed again) and three table checks.

What is still unauthorable is `R25`'s **boundary** amount — "finish the perek" — because the app had
no perakim in hand yet: `assets/catalog/perakim.json` was read by the CLI, not by `lib/`.

**That is no longer true of the data.** `lib/` now reads the same table:
`JsonPerakimRepository` (against the catalog, since a perek start is a printed reference and the
sefer's numbering is what turns it into a unit), `PerekMap` with `startOf`/`endOf`/`remainingFrom`,
`perekMapsProvider` + `perekMapProvider`, and 15 checks on the conversion plus 3 on the provider
graph — including one that loads the file through `rootBundle`, which is the only way to catch an
asset that exists on disk and not in the bundle.

**The rule the conversion needed, and did not have to invent:** this app counts dapim, and a tick on
a daf means the whole daf — so a perek whose first amud is `17b` begins at **daf 17**, because a
learner who has ticked daf 17 has read `17b`. Placing it at 18 would say he is still in the previous
perek after reading its successor's first line. That is not a rounding of the model's amud precision;
it is what a daf-sized unit can mean, and `PerekMap`'s doc says so where the number is computed.

What remained of the boundary amount was behaviour, not data, and it is built:

* **`LearningPlan.until`** — `'perek'` says the plan's *base* amount is a boundary. `unitsPerDay`
  stays, and stays meaningful: it is the rate every reader without a log has (the calendar cell, the
  pacing check, the target) and the fallback when the sefer has no map. A narrower row still wins,
  because the boundary takes the base's place in the order and not a place of its own (`R3`).
* **`PlanAsk.amountFor`** — the resolver. It hands `DayAmount.of` a base amount it could not have
  known (`DayAmount.of(plan, info, base:)`), so there is still one place that decides *which* row
  speaks; the position comes from `PlanProgress.positionOn`, the app's one answer to "where is the
  learner", which already honours `flowsToNextItem` and the wrap rule. Every unreadable case falls
  back to the stated rate — never to `0`, which would claim the learner owes nothing.
* **The editor** — one switch, shown only for a sefer with a map, and kept visible for a plan that
  already carries the flag so a save cannot silently drop it (`F26`).
* **The ledger** — `DayLedger.forDay` takes the perek table and asks `PlanAsk`, and its rows now
  start at the position (`F27`).

### F27 — the day's ledger walked from the range's start, not from the position

**Found** while wiring `R25`: a boundary amount gave the right *number* and the wrong *units*.

`DayLedger.unitsFor` took `amount` units from `PlanRange.walk`, which begins at the range's first
unit. Nothing skipped the units already done, so a plan forty dapim into a masechta offered dapim
2–6 on the day sheet — every row already ticked, subtitled "done elsewhere" — and the one question
the list answers ("what do I learn today") was answered with the plan's beginning. It was harmless
while every amount was a rate the user kept in step by hand, and `R25` makes it plain: "the rest of
the perek" from daf 2 is a different perek from the one the learner is in.

**Fixed** by asking `PlanProgress.positionOn` once per ledger and starting the current item's walk
at the position: `if (from != null && i == current && unit < from) continue;`. Finished items are
walked as before (their rows are how a backlog shows), and a wrapping range keeps cycling from its
own start, which is what "go round again" means.

`day_ledger_screen_test.dart` had one check whose premise was the old behaviour — "the plan also
learns three today, and unit 2 is one of those three" — and it now reads units 3, 4, 5 with unit 2
still a **review** row beside them. The test's point (two different claims, two different rows)
survives unchanged; only which units today holds moved. Recorded here because a test edited to match
the code must say which is the one that changed and why.

### One door for an amount, and who still walks past it

The first pass left the boundary amount reachable only from the day sheet, which meant a calendar cell
saying "7 a day" beside nine dapim of rows — the exact disagreement `R25` exists to prevent. So the
readers that *display* an amount now ask one object:

* **`PlanAsks`** (`lib/application/asks.dart`) — the catalog, the folded log, the perek table and the
  profile's day kinds, plus `amountFor(plan, day)`. It decides nothing on its own (it calls
  `PlanAsk.amountFor`); what it adds is that the four inputs are gathered **once, from providers**, so
  a reader cannot be the one that forgot one.
* **Migrated to it**: the month grid and the week list (`_dueOn`), the day list's per-plan rows, the
  day sheet's amount row and its edit prompt, the "added/removed units" confirmations, and the
  advanced editor's pacing projection — which now projects the amount the days will actually hold
  rather than the plan's stated rate.
* **The solvers take the same answer as a value.** `AskAmount` — `int Function(LearningPlan, Day)`,
  which `PlanAsks.amountFor` already is as a tear-off — is now a parameter of `PlanRate.of`,
  `Recompute.shortfallAsOf` and `PlanTargets.current`/`forItem`/`chain`. So `askedPerDay` (and
  therefore `isBehind`), the "still owed" figure a reflow spreads, and the target's slide all count
  the amounts the plan really asked. A learner who finished the perek exactly as told is no longer
  told he is behind. Left null, each falls back to the stated rate, which is what a caller without a
  log gets.
* **`PlanEdit` had the same bug in the one place it shrinks.** `+` raised the number it computed
  (`unitsPerDay`) rather than the number the day showed, so on a boundary plan pressing `+` on a day
  of nine dapim wrote eight — a day that *shrank* while the toast said a unit was added. Both
  `addUnits` and `removeUnit` now take `{required AskAmount? ask}`, required so a caller has to say
  whether it has the log, and the sheet passes the ask it displayed.
* **What still reads the stated rate, each for a stated reason**: `Recompute.spread` writes date
  overrides — a number written down, which is exactly what a boundary cannot be — and
  `Spillover.walk` has one caller, the calculator, which builds a draft plan from a flat pace and
  never carries a boundary. `ReviewDue.asksOn` and `PlanTargets`' `?? ` fallbacks need the amount
  only as "greater than zero" or as a last resort. None of these is a boundary path that a user can
  reach with a number that disagrees.

**A hazard found while wiring it, fixed in `PlanAsk`:** an *unloaded* catalog resolves no node, which
looks exactly like a finished plan — `PlanProgress.positionOn` returns no position, and the "nothing
left" branch answered `0`. That is the one answer this design refuses, because it tells the learner he
owes nothing. The branch now asks the catalog whether it can see the plan's sefers at all: a sefer it
knows with nothing owing is finished; a catalog that does not know them leaves the rate standing.
`plan_ask_test.dart` pins it ("an unloaded catalog is not a finished plan").

**`PlanEdit` had the same disagreement in the one command that can shrink a day.** `+` raised the
figure it computed rather than the one the sheet displayed, so on a boundary plan pressing `+` on a
day of nine dapim wrote eight. Both mutators now take the ask the sheet used.

One deliberate non-decision: `PlanAsks` takes the day kinds as a `DayTypesOf` rather than reading
`dayKindsProvider` itself, and the provider passes `dayKindsProvider.onDay`. That is what lets a
widget test hand it its own calendar without a preferences store, and it keeps the object testable as
a value.

## Verification

- `dart analyze --fatal-infos` — clean.
- `dart run tool/self_check.dart` — **120 checks, 0 failed** (102 named + 18 vectors).
- `dart run tool/conformance.dart` — **18 vectors, 0 failed**.
- `grep -rn "package:flutter" lib tool` — no hits.
- `cd cli && dart run tool/cli_check.dart` — **54 checks, 0 failed**.
- Step 1 in the app: `flutter analyze lib` clean, `flutter test` green, 25 new checks — 22 in
  `test/application/day_kinds_test.dart`, 3 in `test/features/day_types_screen_test.dart`.
- ~~Not verified: anything on a device or an emulator, and the 240x324~~ — **partly
  closed.** The 240×324 surface is now measured rather than assumed:
  `test/features/unit_tick_size_test.dart` builds `UnitTick` at that size and reads the real
  geometry. A short label renders 90.3×48, a long one fills 240×48 with the text wrapping
  to two lines at 192×40, an absent label still renders 64×48 (the theme minimum, still
  tappable), and none of the three raises an overflow. Still unverified: the same on a real
  XP5s screen, the D-pad and T9 paths, and the keypad layout of the new sheet.

**A device is connected, and it cannot run this app yet.** `adb` sees a Moto G Stylus
(2025, Android 16, 1220×2712, density 450), but Flutter cannot target it: `flutter doctor`
reports *"Unable to locate Android SDK"* and *"Android SDK file not found: adb"*, so
`flutter run -d <serial>` lists only Linux and Chrome. Nothing about the app is at fault —
this machine has no Android SDK installed. What did run: the web target builds and serves
(`http 200`, `main.dart.js`, no exception or overflow in the run log), which exercises the
Flutter layout engine on the same widget code but at a desktop viewport, not the keypad's.

**A correction worth recording.** The one test that stayed red all session —
`device_harness_coverage_test.dart` — was never a missing device. It shells out to plain
`flutter devices --machine`, and `flutter` is not on `PATH` on this machine; run with
`PATH=$HOME/flutter-3.44.4/bin:$PATH` it passes, and the whole suite is **1381 passed, 0
failed**. The red line was a toolchain-path bug in this environment, reported honestly but
not diagnosed for far too long.

## Step 4 landed, and one thing in the work order below was wrong

The three maps are gone: `LearningPlan.when` is the plan's own table, `PlanItem.when` is
an item's, `DayAmount.of` reads the plan's table, `forItem` lets the item speak first, and
`forPlan` sums the items. `PlanEdit` appends one-day rows; `withDates` replaces exactly the
days a recompute decided; `withoutDate` removes the rows a day carried.

**The correction.** This work order said step 4 deletes `PlanOverride`. It should not.
`PlanOverride` is not an amount — it is a range of days on which an assignment does **not
fire** (`PlannerSchedule.assignmentsOn`). Folding it into amount rows would have changed
*when plans fire* inside a commit whose whole claim was that only *how much they ask* moved.
It stays until firing has a row form of its own.

**A second correction, found by a stack overflow.** `forItem`'s fallback must be
`DayAmount.of`, never `forPlan`: `forPlan` sums the items, and an item asking what to fall
back on would be calling itself. The recursion was caught by a test, which is the only
reason it is not in the shipped build.

## Step 4's second half, as a work order

The rows exist (`item_when.dart`), an item can hold them, and `DayAmount.forItem`
reads them. What is left is the change that **changes answers**, and it is
mechanical if it is done in this order. Measured before starting, so nothing here
is a guess:

1. **Readers, all twelve.** `DayAmount.of` is called at
   `calendar_screen.dart:378,701`, `day_sheet.dart:203,239,520,678`,
   `spillover.dart:116`, `recompute.dart:160,233,286`, `plan_rate.dart:378`,
   `day_ledger.dart:160`. Each needs an *item* to ask, and each site already knows
   which item it is walking — that is the whole point of the ledger, and why this
   step waited until `forItem` existed.
2. **Write path.** `plan_edit.dart:29,42,58,68,99,109` edits `dateAmounts`
   directly; `recompute.dart:155,307` spreads `weekdayAmounts`/`dateAmounts`;
   `day_sheet.dart:109,248,434,474` copies `dateAmounts` to edit one day. A
   one-day edit becomes "append an `add` row covering one day" (`R17`) — one row,
   never a rewrite, and that is what makes the undo free.
3. **Delete** `PlanOverride` (`learning_plan.dart:73`) and the three amount maps,
   after the two steps above have no readers left.
4. **Legacy import, at the parse boundary only.** Old backups carry
   `weekdayAmounts`/`dateAmounts`/`dayTypeAmounts`. Read them in `fromJson` and
   turn them into rows on every item, then never write them again. Behaviour for
   an old file is preserved; the format stops growing a field it cannot explain.
5. **Test triage, not translation.** ~17 files and ~190 references. Split them
   first: assertions about *what the plan asks on a day* get moved to `forItem`;
   assertions about *which map was written* get deleted. `day_amount_test.dart`
   (31 references) is almost entirely the first kind; `plans_advanced_screen_test`
   (21) is largely the second.

Starting it before that triage is how a refactor of this size turns into two
half-migrated readers that disagree — the defect this whole model exists to kill.

## What I did not do, and why

- **The rest of the app** (steps 6 and 9): everything else landed — the tick widget (`R2`), the dated
  rows (`R3`), the pacing solver (`R8`), review windows (`R20`), Daf Yomi as a built-in plan (step 8),
  and targets in place of goals (`R22`). What is left is `F2`'s data (blocked on `perekStarts` the
  catalog does not carry, and which cannot be invented) and the app's adoption of the package's own
  types (step 9), which is a refactor of 40k lines that should not share a commit with anything.
- ~~**The CLI** (step 10)~~ — built in `cli/`: fifteen commands, 54 end-to-end checks, and the
  catalog import above. What it deliberately does not do is edit a mark or store a derived number.
- **`package:test`**: the harness is deliberately dependency-free so a port can run it with nothing by
  the SDK. If the repo's CI wants `dart test`, the checks move behind a group wrapper without changing
  a single assertion.
