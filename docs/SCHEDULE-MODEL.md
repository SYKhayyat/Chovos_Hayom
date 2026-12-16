# Chovos Hayom — The Schedule Model

> **Status: final proposal**, revised after `docs/SCHEDULE-MODEL-AUDIT.md` and after the membership
> ruling (§3 R2: a plan is satisfied only by a mark made for it). Nothing here is
> implemented. This is the model the next change is held to, in the sense `CONTRIBUTING.md` means it.
> It is *not* `ARCHITECTURE.md`, which describes what is built and whose section numbers seven source
> files cite — nothing here renumbers it.
>
> It replaces the scheduling vocabulary of `PLAN.md` phases 4, 6 and 7, and the `SequentialCycle`,
> `Goal` and calculator-as-object around it. Read with `PLAN.md` (the work order) and
> `ARCHITECTURE.md` (as-is).

## 1. The problem, in one paragraph

The log is right: one append-only record, everything else a fold. The vocabulary around it is not.
There are **four competing objects for one question** — `learning_plan.dart`, `learning_cycle.dart`,
`goal_evaluator.dart` and `calculator_section.dart` all answer "what should I do, and how much" —
and **five doors for one write**: the unit grid, the day sheet (`day_sheet.dart:371`), Today
(`today_screen.dart:90`), cycles (`cycles_screen.dart:316`) and the bulk sheet. The ledger itself is
consistent — `day_ledger.dart` never reads `planId`, and a unit done on another day already counts
— but the doors **record** differently: the day sheet writes the plan, the other three write none.
So the same daf carries different provenance depending on which door you came through, and a
question the app could answer ("was this the plan's work or mine?") it answers only half the time.
Each phase added a **new object** where the honest move was a new **view** of the same object.

## 2. The model

### 2.1 Four nouns and a verb

| | What it is | Where |
|---|---|---|
| **Log** | append-only record of what happened | `learning_event` (unchanged) |
| **Plan** | what is asked: items, rules, pacing | `learning_plan.dart` |
| **Day** | the calendar-day type | `core/day.dart` |
| **Kind** | a set the user named and assigned things to — *yom tov* is a kind of day, *amud* is a kind of unit | preferences, per profile |
| **Mark** *(verb)* | the one write | `logging_service.dart` |

Everything else — progress, passes, rate, projection, siyumim, streaks, the day's ledger — is a
fold over (plan, log, day). **Nothing derived is stored, and a new noun is a decision** (`R11`), not
an addition. That is what keeps the model small while the app stays flexible.

```
        MARK (unit, day, provenance?)
              │
              ▼
        ┌───────────┐        ask: day → amount
        │    LOG    │◀──────  ┌──────────┐
        │ append-   │         │   PLAN   │
        │ only      │         │ items    │
        └─────┬─────┘         │ rules    │
              │ fold          │ pacing   │
              ▼               └────┬─────┘
        ledger · rate ·           │
        passes · siyum            └─ preview: to the plan's end, or one lap
```

### 2.2 A plan is three fields

- **items** — an ordered list of scopes `{node, startUnit, endUnit, wraps}`, or `ByCycle(cycle)`.
  What the plan speaks about, and in what order.
- **rules** — *per item*, a table of `{when → amount}`, operator `set` or `add`. When and how much.
- **pacing** — one **target**: a rate, a finish date, or neither. It is a constraint the app checks
  against, never a second source of amounts. The ask always comes from rows (`R8`).

Optional, and each is a flag rather than an object: `spillover` (ignore / catch-up / slide),
`review` (a review *item*, not a feature). There is no `counts` flag: a plan is satisfied by a mark
made for it, and by nothing else (`R2`).

The **log is unchanged** by all of this: `{profileId, nodeId, unitIndex, kind, day, loggedAt, planId?,
durationMin?, haara?}`, with `kind` in `done · undone · reviewed`. The model has not added a field to it
and does not intend to.

**A ledger row has four states, and the fourth is new.**

| State | Means | Since |
|---|---|---|
| done here | a mark with this plan's id, on this day | #42 |
| done elsewhere | a mark with this plan's id, on another day (`R13`) | shipped |
| **recorded, not counted** | a manual mark here, no plan id — the gap `R2` makes visible, with a one-tap "add to this plan" | new |
| not done | nothing on it | shipped |

A plan can also ask nothing at all for a stretch, which is its own row and not an empty list (`R24`).

### 2.3 The pattern: kinds are data

A plan is not a mode. It is **a name the user owns, a set of things that belong to it, and the fact
that rules may speak about it** — and the day type the user invented for *bein hazmanim* is the same
object with days as its members. That is the mechanism, and it is why the model can add flexibility
without adding a screen:

| | A plan | A day type | A unit kind |
|---|---|---|---|
| **Name** | "Finish Shas" | "Bein hazmanim" | "Amud" |
| **Members** | items: sefer + range | days the user marked | the sefer that declares it |
| **Rules speak about it** | by its pacing and its rows | `daytype(beinHazmanim) → 4` | the plan asks in it: "amud 71" |

So: **every kind is a row the user created, and behaviour refers to the kind by name.** The day type
was already the right answer — it is the answer wherever the app would otherwise ship an enum of the
user's vocabulary.

A kind is **typed by what it classifies** — `Kind {id, name, target: day | unit | plan, colour}` — so
"yom tov" can never be used where a plan kind belongs. One table, three targets, no type errors that
reach the ledger.

**The test, and its one line:** if two users would disagree about what belongs to the set, it is a
*kind*; if the app has to know what it *does*, it is an *enum*. "Bein hazmanim" is a kind — no two
yeshivos define it alike. "Catch-up / slide / ignore" is an enum — the arithmetic is the app's, not
the user's. **Kinds are vocabulary; enums are behaviour.**

Where it applies, and where it deliberately stops:

| Kind | Status | What it replaces |
|---|---|---|
| Day types | **in this model** (`R15`) | a built-in yom tov predicate, a diaspora flag |
| Unit kinds (`daf`, `amud`, `perek`, `halacha`) | **in this model** (`R18`) | "daf" hardcoded in the model and in the strings |
| Mefarshim layers | already shipped | — |
| Plan kinds (priority, "core", "extra", template) | permitted later, not now | a `priority` column |
| Mark contexts (chavrusa, place, class) | permitted later, not now | a `partnerId` column and a design meeting |

Three disciplines keep the pattern from becoming the creep it replaces:

1. **A kind with no members is invisible mass.** A kind is created by marking something with it, or by
   naming it in a rule; an unused kind is offered for deletion rather than shown forever.
2. **Deleting a kind is a collapse, not a delete.** Its members lose it, and every rule naming it
   becomes inert **and is reported** — the catalog-forest rule (nothing disappears silently) applied
   to vocabulary.
3. **A kind makes "why is this here?" mandatory.** One more indirection is one more way for a day's
   ask to look arbitrary, so the day sheet and the preview must name the kind that produced each row.
   This is how audit `S18` stops being optional.

### 2.4 Units: one truth, many names

| Sefer | Stored (primary) | Names derived from it | Mapping |
|---|---|---|---|
| Berachos · Shas | 126 amudim | 63 dapim, 9 perakim | daf exact (2:1); perakim by `perekStarts` |
| Berachos · Mishnayos | 9 perakim | — | no amud scheme: the perek is the unit |
| Berachos · Yerushalmi | Vilna amudim | perakim (58) | `perekStarts`, bigger half at boundaries |
| Pirkei Avos | 6 perakim | — | no pagination finer than a perek |
| a user's own sefer | whatever they counted | — | they name the unit (`§2.3`) |

A mark is always in the primary. Everything else is either a **label** (the daf number under an amud)
or an **editor affordance** (type dapim, store amudim). This is why `R18` can add amudim without a
migration: the coarse units never held data to migrate — they were already derived.

## 3. Rulings

**R1 — One write.** `mark(unit, day, provenance?)`. Bulk is the same write batched; per-meforish is
the same write with an attribute. Nothing outside `logging_service.dart` writes the log.

**R2 — Provenance is membership.** A plan's ledger counts a unit done when there is a mark carrying
**that plan's id**. A mark from the tree or the grid carries none: it records learning and never
clears a plan row. *Why:* under coverage the app's most useful answer — "are you on top of what this
plan asked?" — is unfalsifiable, and a plan's rate is inflated by work it never asked for. *Cost,
named:* the plan can lag your actual learning **by design**, and reconciling is one voluntary tap —
the day sheet shows a unit you recorded today as "recorded, not counted for this plan", with an
"add to this plan" action. The price in code is a by-plan index on `LogFold` (`§7`).

**R2a — A new plan starts from a stated position, and nothing is backfilled.** Creating a plan for a
sefer you are halfway through sets the item's `startUnit` to where you are ("start from daf 41"). A
wrapping item asks the same question once, and the answer is written as its `startUnit` too: "start
where I am" reads the log *at that moment* and stores the result — the plan never reads the log for
its position again, so `R2` holds and the position cannot drift.

The plan's own count begins there and reads 0 of the units it covers, which is true. The log is never
re-tagged: history stays history, and the sefer's overall progress keeps coming from the fold. *Why
(audit `S1`):* the alternative — satisfying a plan with marks that predate it — is coverage again
through the back door.

**R3 — "When" is a table, per item.** Each item owns rows: `date(d)`, `range(a..b)`, `weekday(x)`,
`any`, each with an amount and an operator. `set` rows resolve most-specific-wins; `add` rows sum.
*Why (audit F4):* one plan-wide table cannot say "10 on Yoma, 3 on Sukkah the same day" and cannot
say "10 a day **plus** 5 on Shabbos" — both of which the app does today (`learning_plan.dart`:
"overlapping assignments all fire").

**R4 — `none` is not `0`.** `0` = scheduled, asked for nothing (a deliberate day off). `none` = not
scheduled. Both show an empty day sheet. **A day that asks `0` also absorbs no shortfall**: a day off
that hands back yesterday's debt is not a day off, it is the catch-up day the user did not ask for,
which makes "spillover steps over a rest day" true of the history and false of the day it lands on
(`F22`). The reason is **not** the rate denominator —
`activeDays` already drops 0-amount days (`plan_rate.dart`) — it is **spillover and recompute**:
`recompute.dart:117` skips day-off days when spreading, and a rest day and an unscheduled day must
not behave the same under `slide`. The shape is not new: `PlanOverride {assignmentId, from, to}`
already has no amount, i.e. it is a `none` range with no name.

**R5 — Review is a scope, and it reads marks, never asks.** A review item's `what` is derived: the
units a plan covered whose most recent mark is old enough (`R20`). It asks, never records.

The guard is the **direction of the dependency**, not a depth limit: a review scope may read marks
dated strictly before the day being asked about, and may never read another plan's *ask*. That makes
self-review legal — "review what I learned in this plan" is the most natural case of all — and it makes
the A-reviews-B, B-reviews-A loop impossible without a rule, because asks are never an input. This
replaces the depth-1 clause the first draft carried, which forbade the one case everybody wants.

**R6 — Multiplicity is a wrap.** Already true (#50). A wrapping range asked for N a day is N passes;
no field, no flag.

**A scope with no stated end is "the rest of this sefer", and that is one fact, not two.** The ask
bounds it by the sefer's own `unitCount`; the total and the position must read the same bound, or one
scope has two sizes and the plan screen shows a bare count for work anyone can count (`F23`). Only
`wraps` is endless on purpose.

**R7 — A cycle is a scope, not an object.** `ByCycle(dafYomi)` — one row `any → 2` (one daf, in amudim), unit = *f(day)*,
externally determined, so `PlanPosition`'s "next one owed" is the **wrong** ordinal for it and needs
a scope-type branch: a late starter's first Daf Yomi tick is today's daf, not Bava Kamma 1. The
`SequentialCycle` class goes; Daf Yomi Bavli and Yerushalmi ship as built-in plans.

**R8 — Pacing is a check, never a source of amounts.** The ask comes from rows, always. A rate
(`AmountPerDay`) **is** the base row — `any → n (set)` — and a date (`FinishBy`) is a **target the app
compares against**, not a scheduler: the plan screen says what the current rows produce against that
date ("at 2 a day you finish on 9 March — 23 days after your target; 2.4 a day would make it"), and
adopting the suggestion is one tap that rewrites the base row, with the old row kept by `R16`.

*Why:* the shipped code already works this way — `DayAmount.of` reads `unitsPerDay`, `weekdayAmounts`
and `dateAmounts`, while `requiredPerDay` is computed only for the standing screen. Letting the target
mutate the ask would put two authorities on one number; this model allows one.
*Consequence:* "finish by June" never silently changes what tomorrow asks. If the user wants the
schedule to chase the date, he adopts the rate, and the change is a dated row he can see.

The **primary** creation path is the smallest one: pick a sefer, type **N a day**, see when that
finishes. No target, no rules, no deadline — one base row plus the preview. Everything else in the
editor is a refinement of that sentence, never a prerequisite for it (audit `S8`).

**R9 — The door is the intent, and the intent is the provenance.** Today and the day sheet tick *for
a plan* and always write its id. The tree, the grid and search record learning and write none.
Nothing is inferred, and no screen asks "which plan was this for?" — the door you came through is
the answer. Today stays the default door, and where the two books disagree (a unit recorded in the
grid that a plan is asking for today) the day sheet says so and offers to count it (`R2`).

**R10 — Nothing derived is stored.** Ledger, day's ask, rate, projection, pass count: functions of
(plan, log, day). Restated because a rule table is the easiest place in the app to accidentally
cache a schedule.

**R11 — Flexibility has a written frontier.** A new wish is a **row** in an existing table. A new
*row type or scope type* is code, and must ship with a preview case and a ledger test. A new *field*
on a plan needs a decision entry in this file first. A new **noun** is the thing this document
exists to prevent. The honest claim is *flexible enough to need no new field*, not *infinitely
flexible* (audit F15).

And where the wish is a category rather than a behaviour, it is not code at all: it is a **kind the
user creates** (`§2.3`). That is the difference between "add a *yom tov* feature" (an enum, a
release) and "mark these days as one of mine" (a row, today).

**R12 — The preview is part of the feature, and its horizon is derived, not chosen.** A plan is not
editable without it: dates, amounts, and which row produced each. A rule table without a
consequence view is a programming language with no REPL.

Three different things hide under the word "preview", and only the first is safe to extend forever:

1. **The schedule** — the ask per day. A pure function of (rules, day), `DayAmount.of` is O(rows)
   per day. Ten years is ~3,600 lookups. **This part is free at any length.**
2. **The content** — which item (which sefer, which range) falls on day D. Depends on cumulative
   progress; exact only under *"assuming you do what the plan asks"*, because falling behind moves
   every later boundary.
3. **The holding** — `FinishBy`, `catch-up`/`slide`, review items. Depends on marks that do not
   exist yet. Knowable only as a projection.

So the horizon is derived:

- **Until the plan ends, when it has an end.** Every plan but an open-ended one has one: a finite
  range runs out of units, `FinishBy` runs out of dates. That is a few months, not 30 days.
- **One lap, for a wrapping plan.** Its content repeats and its rule pattern repeats with period
  `lcm(lap, 7)`; ten years of it is a list nobody reads, and one lap plus a "repeats every N days"
  line says the same thing. This is the same instinct `plan_run.dart` already has: an open-ended
  plan's `totalUnits` is **null**, and the screen shows a bare count rather than a fraction.
- **At least until every rule row has fired once.** This is the criterion the arbitrary 30 was
  standing in for: a row the user just wrote — a yom tov, a zman end, a siyum date — must be
  visible, or they cannot check what they wrote. A date row eight months out extends the horizon.
- **Labelled exact or projected**, by one test: if a day's ask does not depend on future marks
  (`AmountPerDay`, `ignore` spillover, static items, no review), the preview *is* the schedule and
  says so; otherwise it is a projection and says "at the rate this implies". After a `FinishBy`
  plan's own end nothing is defined, so the preview stops rather than guessing.

**Guard:** the preview calls the same `DayAmount.of` and ledger functions as the day sheet. A second
implementation of "what does this day ask" is how a preview starts disagreeing with the app.

**R13 — A plan's marks count from the day they happened.** A mark carrying a plan's id clears the
plan's row for that unit wherever it falls in the plan's window; the ledger still shows *which* day
it was done (`doneElsewhere`), and the rate counts the day of the work, not the day it was asked.
This was open in the first draft and the membership ruling settles it: a mark is a fact about the
unit, and a plan is a book, not a calendar of obligations.

**R14 — The UI never names an operator.** "5 more on Shabbos" and "5 in total on Shabbos" are the
two phrases the editor offers; `set` and `add` are code words. Likewise "nothing that day" and "not
scheduled that day" for `0` and `none`. A row's meaning must be readable from its own sentence,
because a row whose operator is misread produces a silently different schedule (`L8`, retracted).

**R15 — A day type is a kind whose members are days.** The model computes no calendar. What a person
calls *yom tov*, *bein hazmanim*, *Elul* or *vacation* is a **kind** they name, and days they mark
with it — one day from the day sheet, or a date range in one go. A rule may then ask by kind:
`daytype(yomTov) → 0 (set)`. It is the pattern in `§2.3`, not a special case of it.

There is no built-in `yom tov` predicate, no diaspora flag, and nothing that knows a Hebrew month.
That knowledge stays with the person, as data. *Why (audit `S3`):* a computed calendar is a second
source of truth — locality, a yeshiva's own zman, a fast day nobody encoded — and this model promised
no `DateTime` and no framework in its path. A rule table is for the user's statements, not the app's.
*Cost:* yom tov is marked by hand, about two ranges a year. A future convenience may **pre-fill those
marks** from a calendar; it may never evaluate them.

**A day kind applies retroactively, and that is not the same problem as `R16`.** A day kind is a
statement about the world ("that week was bein hazmanim"), so marking it later corrects the past — the
day's ask changes, and so does what the plan says it wanted then. A rule row is a statement about the
user's *intent*, so it is versioned instead. **The world is corrected; intent is versioned.** Both are
surfaced the same way: the day sheet says which kind produced the row, and changing a kind asks before
it rewrites the past.

Precedence with the new kind: `date` > `range` > `weekday` > `daytype` > `any` — **the narrower fact
wins**, and a weekday (one day in seven) is narrower than a kind the user defined. So "Shabbos is off"
beats "bein hazmanim is half pace", which is what a bochur means. When an exception must beat a
weekday, the tool is a `date` or `range` row, which beat everything. A day may carry more than one
type; two `set` rows on the same type resolve by the plan's own row order, and `add` rows sum. The
preview names the winning row for every day, and that is the conflict report (`S18`).

**R16 — Rules are effective-dated.** A row carries `from` and `to` (a `Day`). Editing a rule does not
overwrite it: it closes the current row the day before, and appends a new one. *Why (audit `S5`):*
everything is derived from (plan, log), so an overwritten rule would rewrite the **past's** judgement —
last month's "you were behind" would quietly become "you were fine". With effective dates a plan has
a history of what it asked, the past keeps the answer it was given, and an edit is also its own undo
unit. *Cost:* the table is a timeline; the editor shows the current rows and hides closed ones behind
"history".

**R17 — A one-day adjustment is a row that lasts one day.** #43's `+`, `−` and skip stay. They write a
row with `from == to == that day` (today, or a chosen future day), with an operator, marked as an
adjustment. The view groups adjustments apart from the schedule and stops showing them once the day
has passed; nothing is deleted to hide a nudge, and an adjustment cannot be made for a past day — the
log is what happened, the row is what was asked. *Why (audit `S6`):* without this, a one-day nudge
either becomes a permanent rule about that date or has nowhere to live.

**R18 — A sefer has one truth and as many unit names as it has paginations.** The ledger indexes the
**finest unit the sefer is paginated in**: for Bavli that is the **amud**, not the daf; for Yerushalmi
the **Vilna amud**. Mishnayos has **no amud scheme**: its perek *is* the finest unit, and inventing
half-perakim there would be precision nobody asked for. Every coarser unit — daf, perek,
mesechta — is a **derived grouping** over the fine ones, described by a boundary map that is **data**:
`perekStarts: [1, 13, 21, …]`.

- **daf → amud is exact.** Amud `2d-1` and `2d` are daf `d`; no table needed, and marking either amud
  moves the daf's bar because the daf has no separate existence.
- **perek → amud is approximate at the edges, and the rule is the bigger half** — and this applies to
  **Yerushalmi only**, where Vilna amudim are the primary and perakim are derived. An amud that
  straddles a perek boundary belongs to the perek that holds more of it; an exact tie goes to the
  earlier perek. Applied **once, when the map is authored**, never at runtime.
- **A plan asks in the fine unit.** `startUnit`/`endUnit` are amudim even when the editor was given
  dapim: daf 44–63 is stored as amud 87–126.
- **The display scheme is the user's language**, per profile or per plan: "show me dapim" renders amud
  87–88 as *daf 44*, and a ledger row reads "daf 45 · second amud". Truth is one number; the words are
  the user's.
- **A sefer's `unitName` is its scheme, and changing it is not a display change.** The units already
  stored are in that unit; switching a sefer from dapim to amudim re-interprets every mark written
  against it, and the log is never re-tagged (`F12`). So the scheme is fixed when the sefer is
  authored, `dafOf` only *widens* a finer primary to a coarser word, and it refuses on a sefer whose
  primary is already coarser.

*Why (audit `S2`):* the model has been saying "daf" wherever it means "unit". The catalog's leaves are
`berachosShas` 63 dapim, `berachos` 9 perakim, `berachosYerushalmi` 58 perakim, `berachosRambam` 11 —
and **no amud anywhere** — so Amud Yomi, half-daf marking, and Yerushalmi-by-daf were all
inexpressible, while the app already carried a `unitLabelDaf` string that should have been per-node.
*Cost:* boundary maps are authored data — `perekStarts` for Yerushalmi — and a perek there can read
one amud off at a boundary. Paid once per sefer, not once per name.

**R19 — A plan is a book, and books do not share pages.** Two plans asking for the same daf on the
same day means two marks. There is no "count this for both". *Why:* the strict question is worth more
than one saved tap, and every cross-plan rule reintroduces coverage by the back door. *Cost:* named
in `L1` and audit `S12`.

**R20 — Spaced repetition is a scope, not a scheduler.** A review item carries window sizes —
`windows: [7, 30, 180]` — and its due set is the units of a plan whose **most recent mark is at least
*w* days old**, for any *w* in the list.

Nothing is stored: the age is a fold over the log, which is #45's doctrine. **A review restarts the
clock**, because the review itself is a mark — so a unit learned on day 1 is due on day 8, and
reviewed on day 8 it is due again on day 38, not on day 31, which is what "every 30 days" means to a
person. Windows union and deduplicate: a unit 200 days old is one unit, not three (#50's "one unit is
one unit", extended to a list).

*Status:* replaces the "deliberate no" in audit `S17`, and it answers the draft's own open question —
there is **no band and no missed-window deadline**, because a window is a **minimum age**. A review you
skipped is still owed tomorrow, which is the only behaviour that survives a busy week.

**R21 — On a derived scope, the amount is the set.** A review item carries no number and no operator.
Its ask for a day is the *count of the units the window covers*, and progress is the rows ticked. So
"review what I learned last week" means all of it, and doing half of it reads as half — the ledger
already shows both. *Why (audit `S7`):* "3 of the 7" has no sensible meaning for a set whose membership
is what it is; making the question illegal is better than picking an answer. *Consequence:* the ask of
such a day is derived, so it is labelled **projected** in the preview (`R12`) — tomorrow's review set
depends on tomorrow's learning — and a review item may not carry an `add` row.

**R22 — The target is per plan, with a per-item override.** The plan's target is checked against the
chain as a whole ("these four sefarim by Purim"); an item may carry its own, and while that item is
current its target is the one checked ("Yoma by Chanuka, then Sukkah by Purim"). No override means
inherit. Both are **checks** (`R8`), never amounts. *Why (audit `S4`):* a chain with one finish date
cannot say what a zman actually is; and the workaround — four plans — loses the one object the chain
exists to be. *Cost:* the plan screen reports two comparisons, the current segment and the chain, which
is what #47 already does with two windows.

**R23 — A template is a plan you copy.** No template object and no flag: `Duplicate` on any plan
copies its items, rows and pacing and shifts the dates to a chosen start day — "same plan, new zman".
The beginner's half of the same idea: three or four **built-in plans** shipped beside Daf Yomi
("Pirkei Avos, a perek a day") that can be adopted in one tap and then edited. *Why (audit `S14`):* a
copy is already what a plan is; a template object would be a fifth noun for a plan with a flag on it.

**R24 — A plan that asks nothing says so.** Two different silences, two different sentences. A plan
whose item names a node that is gone **covers nothing** (`plan_run.dart`'s `coversNothing`). A plan
whose rows resolve to `0` or `none` for a stretch **asks nothing** — and with day kinds and effective
dates there are more ways to reach that state than there used to be. Neither is ever rendered as an
empty day: the plan screen names which one it is and offers the matching fix, and the day sheet shows
one row, "this plan asks nothing", instead of nothing at all. *Why (audit `S19`):* silence is the one
thing a rule table cannot afford, because the user's conclusion is "the app is broken" and there is no
visible evidence either way.

**R25 — An amount is a count or a boundary.** A row's amount is `n` units, or
`{"boundary": "perek"}` — *the rest of the current perek, as far as the next boundary*. Its size varies
by position, which is exactly what "a perek a day" means and what a fixed count cannot say. The
boundary is read from the sefer's map (`R18`), so it is exact wherever the map is — and that map is
data, shipped as `assets/catalog/perakim.json` for 74 sefers across both Talmuds (579 perakim), read
out of a local Otzaria library by `tool/extract_perakim.py` (`F2`); and because the
rate's denominator counts **unit-days**, a variable-size ask does not distort it (`plan_rate.dart`
already counts this way).
*Why:* where the amud is primary (Bavli, Yerushalmi) a perek is not a fixed number of units, and
"finish the perek" is a common ask; where the perek is primary (Mishnayos) a count of 1 says it.

**One door for readers that display an amount** (`lib/application/asks.dart`, `PlanAsks`): the catalog,
the folded log, the perek table and the day kinds, gathered from providers once. A screen that shows a
number asks that object, so a calendar cell cannot read "7 a day" beside a day sheet offering nine
dapim. The solvers take the same answer as a value — `AskAmount` is a parameter of `PlanRate`,
`Recompute.shortfallAsOf` and `PlanTargets`, so the rate, the owed figure and the target's slide count
the amounts the plan really asked — and `PlanEdit`'s `+`/`−` take it too, because raising a day from
its stated rate rather than from what it shows is how `+` shrinks the day under the finger.

**Built in the app twice, because a boundary is a statement about a sefer.** `LearningPlan.until` is
the plan-wide flag and `PlanItem.until` is the step's own: **the step in hand speaks first**, since a
chain of three may be right to finish one sefer's perakim and wrong to do it for the next, which a
plan-wide flag cannot say. `PlanAsk` reads the position once and takes the step's boundary when it has
one, the plan's otherwise.

**The plan's own `until`** — `until: 'perek'` is the plan saying its base amount is a boundary, `PlanAsk.amountFor` resolves it where the log is in hand (the position comes from
`PlanProgress.positionOn`, so it is the same position the plan screen and the targets read), and the
editor offers the switch only for a sefer whose perakim the app has a map for. Two consequences worth
naming: a narrower row still wins, because the boundary is the **base** and not a rule of its own
(`R3`); and the plan's `unitsPerDay` is not dead when a boundary is on — it is the rate every reader
without a log uses, and the fallback when the sefer has no map.

**R26 — An ask never exceeds what the scope has left, and never shrinks under the user's finger.**
Two clauses, one number:

* **Never more than is left.** A day whose rows and shortfall add up to six over a scope with four
  units remaining asks **four**: the ledger offers a tick per unit it can place, so six over four rows
  is a number nobody can answer, and it is what you get when the shortfall is capped by the remaining
  work and the day's own ask is then added on top of the cap (`F24`).
* **Never less because of today.** The remaining count is read **before** the day being asked about
  (`R9`): counting the day's own marks would cut the ask as the user ticks it — the first tick turning
  six into five, under the finger.
*Why:* the ask is a claim about what is left, and both clauses are the same claim stated at its two
edges. A wrapping scope is exempt, because it is endless on purpose.

## 4. The rule table, worked

| Wish | Today | Under the model |
|---|---|---|
| Ten a day | `AmountPerDay(10)` | one row: `any → 10 (set)` |
| 5 extra on Shabbos | a second assignment firing | one row: `weekday(shabbos) → 5 (add)` |
| Day off on a date | `dateAmounts` entry of `0` | one row: `date(...) → 0 (set)` |
| Not scheduled that range | `PlanOverride` (no amount) | one row: `range(...) → none (set)` |
| Weekly review of the last 7 days | `PlanReview` + `ReviewWhen` (3 kinds) | one review *item*: `derived(plan, 7)`, rule `weekday(...) → 1` |
| Twice over the same range | `wrapsRange` × amount | unchanged: one item, `wraps`, `any → 2` |
| Daf Yomi | `SequentialCycle` + screen | built-in plan, item `ByCycle(dafYomi)`, `any → 2` (one daf) |
| Finish the mesechta by June | Calculator → "keep as goal" | pacing `FinishBy(June)`; the solver shows the rate |

Precedence is total and stated in one place: `date` > `range` > `weekday` > `daytype` > `any`; within
a kind, `set` beats `add`, and the first row in the plan's own order wins a tie. `range`, `daytype`
and `add` are new to the model (audit F5, R15); the rest already exist in some form.

## 5. Vocabulary

Twelve words. A change that needs a thirteenth needs a decision in this file (`R11`).

| Term | Means | Not | Why |
|---|---|---|---|
| **Plan** | a standing answer to *what should I do*; a thing you own | program, track, seder, schedule | *schedule* is what a plan's rules do; the noun is the plan |
| **Item** | one scope in a plan's ordered list | segment, step | *segment* is `SequentialCycle`'s word and leaves with it; a step implies fixed actions |
| **Rule** | one row of an item's table | override, recurrence | there are no exceptions any more, only rows; a recurrence is a pattern, a rule is a fact about a day |
| **Ask** | the units a plan requests on a day | target, quota | "the plan is what was asked, the log is what happened" is the sentence the app is legible through |
| **Mark** | recording a unit as learned, on a day | log, complete, tick | *log* is the noun; completion is a fold; a tick is the widget |
| **Covered** | the units a plan speaks about | assigned, targeted | an assignment is a row; a target is a date |
| **Pass** | one time over a unit | review, round | a review is what a review item asks for; round is the progress bar's word |
| **Provenance** | which plan a mark answered | source, origin | never user-facing; shown as the plan's name or "on your own" |
| **Kind** | a set the user named, with members they assigned | tag, category | a tag is for finding things; a kind is for **asking** about them |
| **Scheme** | a unit a sefer is paginated in, and the map from a coarser one | unit type | one scheme holds the truth; the rest are names |
| **Row** | one rule in an item's table, in force for a period | override, exception | there are no exceptions any more; a row is in force, and then it is history |
| **Adjustment** | a row that lasts one day | override, nudge | it is a row like any other, and it is never deleted to hide itself |

Two rules keep the words honest. **One noun per thing, in both locales** — the Hebrew must translate
*that* noun, not a different English word that happened to fit the sentence. And **the UI may not
use a synonym where the model has a noun**: if the screen says *seder* and the domain says *plan*,
the next reading of the code is a translation exercise.

**User-created names are not translated.** A kind's name is the user's own words ("bein hazmanim",
"Elul zman"), so it never enters an `.arb` file and is never machine-translated — including in the
Hebrew UI. The app's chrome translates; the user's vocabulary does not.

## 6. Language

The model is portable; the app is not. This section says which is which, so a future "should we
rewrite this in Rust" question has an answer that is not a mood.

**What the app actually requires** (the hard ones, in order of how much they bind):

| Requirement | Flutter/Dart | Kotlin Multiplatform | Rust + a UI crate |
|---|---|---|---|
| 240×324 keypad: focus ring, D-pad, T9, soft keys | **proven** (`core/focus.dart`, `breakpoints.dart`) | Compose focus/D-pad weaker, per-platform accessibility | no mature accessible toolkit |
| Android 7.1 + Windows from one codebase | yes | yes; the JVM desktop leg is the weak one | no |
| Hebrew + RTL everywhere | yes — `gen-l10n`, 312 catalog names | yes | depends on the toolkit |
| SQLite, charts, file dialogs, export | yes | mostly | build it yourself |
| A pure model that could be re-hosted | yes — `domain/` has **zero** Flutter imports | yes | best |

**Decision: Flutter/Dart stays the shell. The model is the asset and is kept portable.** A Rust
rewrite now would win the part that is already clean (`domain/`, ~7k lines, no framework) and lose
the part that is hard and already paid for — the keypad work, one codebase, RTL. Wrong trade, wrong
price.

What that obliges, from today:

- `domain/` and the model files in `core/` hold no framework import. `domain/` is clean; the four
  Flutter-dependent `core/` files (`focus`, `breakpoints`, `bar_actions`, `equality`) must not enter
  a model file's import path, and a guard keeps it that way.
- The model uses nothing a port would have to guess: `Day` is an int ordinal, no `DateTime` in the
  model, no `late`, no implicit `dynamic`, real `==` on every value type (already guarded).
- Behaviour ships as **conformance vectors**: `test/conformance/*.json`, each a
  `(plan, log, day) → ask / ledger / rate` case. Any future host — Rust via FFI, TypeScript/WASM, a
  CLI — must pass the same file. This is what makes "rethink the language later" a compile target
  instead of a rewrite.
- **Switch triggers, written down:** a fold over 30k events taking >250 ms on the Sonim; a **third**
  host appearing (web, a widget, a service computing reminders); or rule evaluation needing to run
  where no Dart does. The CLI has already fired the *second* host — and the answer was to move the
  engine into a package, not into another language. Any future trigger moves the engine the same way,
  and the vectors say whether the move was faithful.
- **Not doing:** a DSL. A table plus an evaluator is one small language; a schedule DSL is a second
  one to parse, document and version, for no capability a row does not already give.

### The second host: a CLI

A command-line client is not a convenience feature. It is the first proof that the model is a
**package** and not a folder in `lib/` — and it is why the extraction below is step 0 rather than a
later ambition.

- **Layout.** `packages/chovos_model/` (pure Dart: `core/` + `domain/`), `app/` (Flutter), `cli/`. Both
  hosts depend on the package; neither depends on the other. One `dart test` runs the model, the app's
  widget tests run the app, the CLI gets a handful of golden transcripts.
- **The document is the interface.** One JSON profile bundle — events, plans, kinds, settings — and it
  **is** the backup format, not a second thing that resembles it. The app imports and exports it; the
  CLI reads and writes it. `chv export` and Settings → Export must produce the same bytes for the same
  state, and a test asserts it.
- **One writer at a time.** There is no live sync between a phone and a laptop; the document is the
  meeting point, exactly as the backup already is. Said out loud rather than discovered.

The smallest useful surface — every command is a thin call into the same functions the screens call:

```
chv today                     what today asks, and the row and kind that produced each
chv mark bavaBasra 45         record learning (no plan)
chv mark --plan zman 45       answer a plan
chv day 2026-01-27 --why      one day, with its reasons
chv plan ls | show | preview  where it stands, and the horizon, exact or projected
chv plan new --template pirkei-avos
chv due --days 7              the backlog strip, as text
chv next --minutes 40         the knapsack from §13
chv kind mark bein-hazmanim 2026-01-20..27
chv check                     the conformance vectors, against the model
```

Two things it buys that the document did not have: **plan authoring for the keypad user** — write it on
a laptop, import to the Sonim, where plans stay read-only (`L6`, softened rather than removed) — and
**the "why" habit**, because a table of rows is much easier to trust when `--why` is one word away.

## 7. What changes

| Object | Fate | Lines |
|---|---|---|
| `SequentialCycle` + `application/cycles.dart` | built-in plans; `ByCycle` scope | ~420 |
| `cycles_screen.dart` + `edit_cycle_screen.dart` | gone; Today and the plan editor | ~700 |
| `Goal` (`Map<String, DateTime>` + evaluator + tab) | a query over plans with `FinishBy` | ~220 |
| calculator as an object | the pacing solver + a scratchpad | ~380 |
| `PlanAssignment` + `PlanOverride` | rules on an item (`set`/`add`/`none`) | rewritten |
| `PlanPacing` | unchanged — already the right shape | — |
| `day_sheet` layout setting | **untouched** — presentation, not scheduling (audit F14) | — |
| `LogFold` | one new index: marks by plan (`R2`) | small |
| model package | `lib/core` + `lib/domain` → `packages/chovos_model`, no behaviour change | move |
| `cli/` | the first non-UI host (`§6`) | ~400 |
| catalog: one **scheme** per node + `perekStarts` | the finest pagination and the maps to coarser names (`R18`) | data, across the tree |
| the log, `Day`, `plan_rate`'s arithmetic | **untouched** — only its numerator's source changes | — |

## 8. What this buys

- **One tick.** One widget, one undo, one event shape. The three-way disagreement in `§1` stops
  being a defect and becomes a stated meaning: the door tells you what is being recorded.
- **The plan's rate becomes falsifiable.** "You asked for 7 a day and you are doing 3 on this plan"
  is now a statement about this plan, not about everything you happened to learn on its units. This
  is the gain that pays for `L1`.
- **One schedule object.** Four ways to say "what should I do" become one. That is the whole point:
  the app stops asking the user to choose a *concept* before doing the work.
- **Rows instead of features.** "10 a day, 5 more on Shabbos, off on *bein hazmanim* (a day type you
  marked), review the last week" is four rows on one item. The next such wish costs a row, not a
  screen (`R11`).
- **The calculator becomes general** — it appears where plans are made, as the solver for the pacing,
  and survives as a scratchpad. Its three modes stop being three.
- **A capability that does not exist today: the preview.** Nothing in the app shows what a plan will
  ask, to the plan's own end (or one lap when it has none), labelled exact or projected. That is the
  screen that makes flexibility usable (`R12`).
- **The model becomes portable and verifiable** (conformance vectors), so the programming-language
  question becomes a compile target rather than a rewrite.
- **Guards.** No new noun, no stored derived state, every field visible, every row kind previewed.
- **~1,100 lines of duplicate schedule surface deleted** — real, even though the net is flat (`L7`).

## 9. What it costs — the real losses

These are not risks; they are things a user can do today and will not be able to do after, or things
the app can promise today and will have to promise more carefully.

**L1 — The two books can disagree, and reconciling costs a tap.** A unit learned in the grid does
not clear a plan asking for it, so a plan can sit "behind" while the learning is in fact done. That
is the price of the strict question, and it is the right price: the alternative is a plan that
reports progress it did not cause. Mitigation is mandatory, not optional — the day sheet shows
"recorded, not counted for this plan" with a one-tap **add to this plan**, so the gap is visible and
closable rather than invisible. What is lost is only the *automatic* reconciliation.

**L2 — The cycle as a thing you own.** `cycles_screen` and `edit_cycle_screen` (~700 lines) go, and
with them the noun "cycle" and the lap. A wrapping plan has **no lap counter and no total by
design** (#41). Recommendation: add a derived lap for a wrapping item — it is a fold, so it costs
one function and keeps a concept users already think in. Without it, "I'm on my third time through
Mishnayos" has nowhere to be said.

**L3 — Daf Yomi as a shared reference.** Today anyone can see today's daf, participant or not, and
log it in one tap. As a personal plan it becomes "my position" — better for the late starter, worse
for the person who just wants to know what today's daf is. Replacement: keep a read-only Daf Yomi
lookup outside any plan. Not replaceable by the plan itself.

**L4 — The light-touch goal.** A goal is a `Map<String, DateTime>` in the backup: a sefer and a date,
no rules, set and forget. Every goal becomes a plan, which is a heavier object. Replacement: a
one-field fast path (pick a sefer, pick a date, save) which writes the `FinishBy` target **and the base
row the solver implies**, so the plan asks something on the first day. If that path is not built
**first**, the casual case gets slower, and the casual case is most of the users.

**L5 — One-tap "keep as goal" from the calculator.** The calculator survives twice — as the editor's
solver and as a scratchpad — but its answer can no longer become a separate object in one tap.
Adopting it into a plan is one more step. Small, but it was the calculator's only write.

**L6 — Creating plans on the Sonim, in the app.** The keypad is the app's proudest claim, and a rule
table is not editable at 240×324 with a D-pad and T9. Plans are **read-only** on the XP5s: marking,
Today, the tree and the calendar all still work, but authoring moves to a phone, a desktop, or the
CLI (`§6`) — write it on a laptop, import it, where the keypad only has to *read* it. That softens the
loss from "the keypad cannot own a plan" to "the keypad cannot author one here", which is the
narrowest form it can take; neither the preview nor a 20-row table becomes readable at that width.

**L7 — Not a smaller app.** ~1,100 lines of cycles, ~380 of calculator and ~220 of goals go; the
table, the preview, the editor work, five guards and a CLI (~400) arrive. **Net flat to slightly up.**
The win is fewer nouns and fewer doors. Say that out loud, because "we are deleting four objects"
invites the expectation of a smaller codebase and it will not be one.

**L8 — Old backups lose two object families.** Cycles and goals live in preferences/backup JSON, so
an old file opened after this change has neither. Replacement: a lossless import mapping (cycle
segments → items, `unitsPerDay` → the base row, `startDate`, `repeats` → `wraps`; goal → a plan with a
`FinishBy` target and the base row it implies), kept for one release. If that mapping is skipped, files
open with parts missing and no message — the one outcome the app's backup doctrine forbids. The
document's version field bumps once; the reader accepts the old keys for one release and then refuses
them, never silently dropping them.

**L9 — A finer ledger, and maps somebody has to author.** Amudim mean twice the rows: two dapim a day
is four rows, and a year of masmid work crosses 4,000 units. The day sheet groups them by daf, but the
log is genuinely bigger, and `R18`'s `perekStarts` arrays are **editorial data, not generated code** —
for Yerushalmi somebody has to decide where each perek begins, amud by amud, and the
bigger-half rule exists precisely because those boundaries do not fall on amud edges. Expect a perek's
bar to read one amud off at a seam, and say so rather than chasing it with arithmetic.

**Already gone, not lost here:** the Chazara screen and the chazara scheduler were deleted in #45.
That subtraction is the precedent this document follows, not a cost of it.

## 10. Guards

Nine guards. The first four have precedent in the repo (one write, no stored derived state, real `==`
on every derived type, the day-math copy ban); the rest are new, and each exists because a specific
finding would otherwise come back.

1. **One write, semantically** — one path into the repository, one event shape, one undo. The
   batch-shaped writers (`logBatch`, `markReview`) are a **closed list**, not a forbidden sixth, so
   the guard tests the semantics rather than counting functions (audit F9).
2. **No new noun** — a domain type holding what a plan, a log or a day already holds fails
   `test/domain/model_guard_test.dart`, which also fails on a *stored* derived field.
3. **Precedence is total** — property test: any day, any plan, exactly one resolution; `set` and
   `add` compose in that order; no negative ask; and `askedPerDay` averages **after** composition or
   a Shabbos boost is averaged as an alternative rather than an addition (audit F13).
4. **Every row type has a preview case** — a table test ties row types to the preview and to the
   ledger, so a type cannot be half-shipped.
5. **A review scope reads marks dated strictly before the day** — a fold test asserting it never takes
   another plan's ask. This is what makes self-review safe and cycles impossible.
6. **Exact or projected is computed, not claimed** — a property test: a plan whose ask depends only on
   rows (`AmountPerDay`, `ignore`, static items) must be labelled exact; adding a review item, a
   `FinishBy` or `slide` must flip it.
7. **No enum of user vocabulary** — a guard test: an `enum` whose values name things a user could name
   differently (day kinds, units, sefer categories) fails. Behavioural enums (spillover) are exempt and
   listed.
8. **The conformance vectors are live** — `test/conformance/*.json` is generated from the app and must
   pass in the app and in the CLI; a stale file fails like stale codegen.
9. **Every plan field is visible somewhere** — the `notify_guard` analogue: a field added to a plan
   and shown nowhere fails the build.
10. **The unit map is total and monotonic** — every fine unit belongs to exactly one coarser unit; the
    map starts at 1, ends at the count, and never goes backwards. A missing or straddling entry is a
    data error at load, not a silent gap in a perek's bar (`R18`).

## 11. Sequencing

Each step ships alone and is verifiable on its own; nothing depends on a step after it.

0. **Extract the model** — `lib/core` + `lib/domain` → `packages/chovos_model` (pure Dart), tests move
   with them, no behaviour change. Mechanical and boring on purpose: every later step lands in the
   right home, and the CLI becomes possible the day it finishes. ~~**Done**~~ — as a rewrite against
   the document rather than a move, which is why the app still runs its own model until step 1
   (`docs/SCHEDULE-MODEL-IMPLEMENTATION-AUDIT.md` `F1`).
1. **Day kinds** — the first kind: a table, marking a day or a date range from the day sheet, and
   `daytype(x)` rows. This is the smallest complete instance of `§2.3` and it unblocks the bochur.
   ~~**Done**~~ — `lib/application/day_kinds.dart` (the package's `Kind` types, not a copy),
   `Plan.dayTypeAmounts`, the precedence chain in `DayAmount.of`, the day sheet's marking line and
   range, and the plan editor's amounts; one `DayTypesOf` lookup reaches the ledger, the reflow, the
   spillover walk and the rate, so no two screens can disagree about a day.
2. **The doors write the plan** — `today_screen.dart:90` and `cycles_screen.dart:316` gain their
   plan's id (the day sheet already has it); the grid and the tree stay `null`. Then the day sheet
   gains the "recorded, not counted for this plan" state, and `LogFold` gains a by-plan index so the
   rate reads marks instead of coverage. Plus the creation choice in `R2a` ("start from daf 41").
3. **One tick widget** — Today, day sheet, grid and cycles adopt it. **Done, verified, with one
   deliberate exception.** The evidence is a grep of every write in `lib/`: `LoggingService` is the
   only caller of the repository's append, and the only statements that reach it outside `tickUnit`
   are the ones named below as deliberate — the commentary ticks in `unit_layers_sheet` (one
   optional meforish at a time, `layers:`), the two *record with details* sheets in
   `log_unit_sheet` (duration and haara, a different statement from a tick), `unit_details_sheet`'s
   un-mark after closing itself, and the backup's import. **A review row in the day sheet is the same
   `tickUnit` statement** — `done` on the reviewed plan's behalf (`R20`) — which is what "a review row
   is ticked with that same statement" was asking for. `features/common/unit_tick.dart` holds `tickUnit`, the one statement (unit, day, on
   whose behalf, which pass), and the day sheet, the Today list and the cycles screen all call it —
   a cycle's mark carrying **no plan id**, because a cycle is not a plan and a claim about the
   learner must not count towards one (`R2`).
   **The grid adopts it for whole units and not for mefarshim.** A grid cell's tap and its long-press
   menu are the same statement as the day sheet's — unit, today, on nobody's behalf — so they call
   `tickUnit` and gain the explicit day they used to leave to "now". What stays in
   `unit_layers_sheet.dart` is a **different statement**: it ticks one optional commentary at a time
   (`layers:`), and a unit is learned when its required set is complete. Teaching `tickUnit` a second
   subject to save nothing would have been the wrong trade.
   **One whole-unit write is deliberately left alone:** `unit_details_sheet.dart` un-marks after
   closing itself, and `tickUnit` reports through the caller's context — a defunct context is the
   kind of failure that shows up as a missing message rather than an error. It is named here so the
   exception is a decision rather than an oversight.
4. **Rows per item, with `from`/`to`** (`R16`) — replace per-plan `weekdayAmounts`/`dateAmounts`/
   `PlanOverride` with dated item rows, and add the one-day adjustment (`R17`). All of it is
   preferences JSON, so no rows on disk change. **Done, with one deliberate exception.**
   `domain/usecases/item_when.dart` holds the table — `WhenRow`/`WhenTable`, the precedence
   `date > range > weekday > dayType > any`, later row wins among equals, `set` and `add` composed
   as two separate questions. `LearningPlan.when` is the plan's own table and `PlanItem.when` an
   item's, so the three parallel maps are gone: `DayAmount.of` now reads the plan's table through
   `WhenTable.amountFor`, `DayAmount.forItem` lets an item speak first, and `DayAmount.forPlan`
   answers "how much does this plan want today" as the sum of its items.
   The write path is rows too: `PlanEdit`'s `+`/`−` append a one-day row (`R17`), a recompute
   replaces exactly the days it decided (`LearningPlan.withDates`), and "clear this plan from the
   day" removes the date rows (`withoutDate`) — which is not the same thing as a row of `0`.
   **`PlanOverride` did not go, and the reason is a correction to this plan.** It is not an amount:
   it is a *range of days on which an assignment does not fire* (`PlannerSchedule.assignmentsOn`),
   so replacing it with amount rows would have quietly changed when plans fire in a commit that was
   meant to change only how much they ask. It stays until it has a row form that speaks about
   firing, which is step 8's mapping, not this one.
   The old file format is read by `LearningPlan._whenFrom`: three maps in, one table out, zeros
   kept, and nothing written back that a later reader would have to special-case.
5. **Pacing solver** in the editor; per-item override (`R22`); the calculator becomes its face and a
   scratchpad. The "N a day, see the finish date" path (`R8`) is the default screen here.
   **Partly done:** `domain/usecases/pacing_solver.dart` answers both directions — `forFinish`
   (what rate lands on a date) and `finishFor` (when a rate lands) — and both count **open days**:
   the caller passes the plan's own amount for a day, so a rest day pushes the date out instead of
   being counted as work. The editor shows the missing half under the pacing controls, computed
   from the plan *as it is being edited*, so the readout cannot describe a plan the user is no
   longer looking at.
   **`R22` done:** `PlanItem.finishBy` is a step's own deadline (`PlanItem.withFinishBy`), edited on
   the step in the advanced editor, and `domain/usecases/plan_targets.dart` reports **both** targets
   — `PlanTargets.current` for the step in hand, `PlanTargets.chain` for the plan — because one being
   on time and the other late is a fact, not a contradiction. Both are checks: `needsPerDay` comes
   from `forFinish`, `recentPerDay` from the log, and a rate that does not exist yet is null rather
   than zero, so a plan nobody has started is not reported as behind.
   **`slide` unblocked:** `Spillover.slidFinish` now computes where a slid plan ends — over open days,
   not calendar ones, which is the only thing that ever separated `slide` from `catchUp` (`F10`).
   **The calculator is the model's face:** its rate boxes are a plan in miniature —
   `CalculatorDraft` builds a base amount plus one weekday row for Saturday, and the date comes
   from `PlanSchedule.projectedFinishDay` walking those rows, the same walk the calendar and the
   plan screens use. The Shabbos-aware formula that used to sit in `Predictor` is deleted: it was the
   third arithmetic for one question, and the three disagreed by a day at the edges. **Two modes
   still are not the model's, and both say why:** a *cycle*'s amount depends on the day's position
   in the cycle, which no `WhenRow` kind can say until step 8 gives it a form; and *By date* keeps
   `Predictor.requiredPerDay` because the **goal line** one button below reports the same figure and
   the same fraction — moving that answer onto the model means moving goals in the same breath.
   **The slid finish is shown:** `TargetCheck.slidTo` carries the date a `slide` plan really ends,
   and the plan screen prints it under the chain's target. `F10` is closed on both halves.
6. **Units** in the catalog (`R18`, `R25`) — one scheme per node (its finest pagination), the daf map
   (arithmetic, no table), the `perekStarts` arrays, and the display scheme. The editor takes dapim and
   stores amudim; a boundary amount reads the same map. **This is the biggest data job in the plan and
   the only one that needs an editor's eyes rather than a programmer's.**
7. **Review items with windows** (`R20`, `R21`). **Done, and it is a scope rather than the
   scheduler it replaced.** `PlanItem.review` names a plan to review and the window sizes to review it
   by; `ReviewDue.of` reads the plan's own marks and answers what is due, oldest first.
   `LogFold.touchedAtByPlan` is the index it reads — *last touched, learning or reviewing* — kept
   beside `doneAtByPlan` because the two answer different questions and a review must restart the
   first without moving the second. Windows are a **minimum age**, never a band: a review you skipped
   is still owed tomorrow. The ledger appends a review step's due set after the sefer work and does
   not count it in the plan's rate, so "five dapim and a chazara" stays five; and a review ticked
   today stays on the list (`R9`), because the day-start due set no longer names it.
   **What the deleted scheduler had and this does not:** any stored next-review date, any policy
   about how long until next time, and any state that could go stale. The windows are on the step and
   readable on the screen.
   **The app is down to one review mechanism.** Until step 7 it had two — this one and a shipped
   plan-level `PlanReview{windowDays, when}` with a `PlanReviewFold` beside it, both wired into screens,
   and two classes called `ReviewDue`. `plan_review.dart` is deleted and an old file's block is read at
   the boundary as a review step (F18). The migration is exact for a date and for a weekday; a period
   becomes a **window with no rows**, which asks the same work on more days — a schedule is not a
   scope, and pretending otherwise in a table would have been a schedule wearing a table's clothes.
8. **Cycles → built-in plans** (Daf Yomi first), with the import mapping in `L8`; **goals → query**,
   then delete the map, the evaluator and the tab; delete the screens and routes.
   **The data it needs is now in the catalog.** This half was blocked, and measurably so: the catalog
   carried 37 Shas leaves against the cycle's 40, `Shekalim` was absent, its order put `Rosh Hashana`
   before `Yoma`, and the leaves summed to 2684 against 2711. `assets/catalog/catalog.json` now holds
   the published cycle — 40 leaves in cycle order, 2,711 dapim, `Kinnim` and `Middos` added, `Tamid`
   corrected to 8, and the four Masechtos that share `Meilah`'s pagination carrying running
   `unitOffset`s (2, 23, 26, 34) instead of four restarts (F19). `test/data/daf_yomi_catalog_test.dart`
   pins the table.
   **The built-in Daf Yomi plan exists** (`DafYomiPlan`, and one button on the cycles card). It is one
   item over `shas`, `wrapsRange`, `any → 1`, `ignore` for spillover — the cycle moves for everybody,
   so a missed daf is not a debt — starting at *today's* daf from `kosher_dart`'s own calendar and
   shifted into catalog units by the cumulative counts. Two details are the substance rather than the
   plumbing: `getMasechtaNumber()` counts **from zero** (it indexes the library's own list), shifted
   once at the boundary; and the mapping is keyed by **number, not name**, because `kosher_dart` spells
   nine masechtos differently from the catalog (`Beitzah`/`Beitza`, `Hagigah`/`Chagiga`,
   `Midos`/`Middos`, …).
   The proof is one test: walking the 14th cycle day by day for 2,711 days must produce units
   `1 … 2711` with nothing repeated or skipped — which covers the order of forty masechtos, every daf
   count, and the four that share one pagination.
   **Goals are gone, and what replaced them is a filter.** `GoalEvaluator`, `GoalsController`, the
   `Map<String, DateTime>` in preferences and in the backup, `goalStatusProvider` and the Goals section
   are deleted. A target date is a plan's `finishBy` (`R22`), so "what am I aiming at" is
   `plansWithTargetsProvider` — a filter over the plans the user has, read through the same
   `PlanTargets` the plan screen reads. Setting one has **one writer**
   (`TargetSetting.forNode`): the step that already covers the sefer takes the date, or a plan is made
   whose only step is that sefer, carrying the date *and* the base rate the date implies — a plan that
   carried only a date would ask for nothing on its first day, and the one-tap path would be slower
   than the object it replaced (`L4`).
   Three things fell out of it, all of them simplifications:
   * **The date always sits on a step, never on the plan's pacing.** One field for the banner to read
     and the remove button to clear; a plan built *from* a date would otherwise carry it twice.
   * **The calculator's "By date" answer is the model's arithmetic now.** It was `Predictor`'s fraction
     with a comment saying it had to move in the same breath as goals; it is `PacingSolver.perDayFlat`
     — a whole unit, because a plan asks for whole units. "Learn 1.69 a day" was a rate no day could
     ever ask for.
   * **"Clear settings" no longer claims to remove goals** (it would have been a warning under the
     wrong name), and a restore-everything no longer counts them separately: a plan travels in the
     settings map, which that mode already replaces wholesale.
9. Re-baseline the coverage floors and add the conformance vectors. **Done, and the adoption it
   guarded is closed** — see `docs/SCHEDULE-MODEL-IMPLEMENTATION-AUDIT.md`'s "Step 9" section for
   what adoption could and could not finish, and why the answer to the last part is a boundary rather
   than a migration.
10. **The CLI** — a thin shell over the package (`§6`): `today`, `mark`, `day --why`, `plan preview`,
    `due`, `next --minutes`, `kind mark`, `check`. Last because it needs the preview and the document
    format to be settled; and it is the only step that can be built without touching the app.
    ~~**Done**~~ — `cli/`, package `chv`, plus `catalog import` (which is step 6's data job in its
    first, derivable half) and `import-app` for the app's own backup format.

## 12. Non-goals, and what is still open

Not in scope: notifications, cloud sync, new platforms, the mefarshim model, the day-sheet layouts,
and live sync between two hosts (`§6`: one writer at a time, the document is the meeting point).

**Closed by the review:** `S1` (R2a — start from a stated position), `S3` (R15 — day types, no
calendar), `S5` (R16 — effective-dated rows), `S6` (R17 — a one-day row), `S8` (R8 — N a day is the
primary path), `S12` (R19 — two plans, two marks), `S17` (R20 — intervals as a derived scope).

**Nothing is open.** `R23` and `R24` close the last two findings (`S14`, `S19`). `S20` and `S21` are
**verifications**, not decisions — whether the item picker offers custom sefarim, and whether date rows
accept Hebrew input. Both are expected to be yes and must be confirmed before step 4.

**Changed by request after the audit:** the primary unit is the **amud** for Bavli and the **Vilna
amud** for Yerushalmi, with perakim and dapim derived (`R18`). **Mishnayos stays on perakim** — no amud
scheme, no half-perek. `R25` covers the boundary ask where a perek is derived (Bavli, Yerushalmi).

The CLI softens `L6`: plans stay read-only on the Sonim, but they can be authored on a laptop and
imported (`§6`).

## 13. Proposals, deliberately not in this model

Two findings from the personas have good answers that do not need new nouns, and are written here so
nobody builds them as a field later.

**P1 — "What do I do with 40 minutes?" (audit `S11`).** The app records `durationMin` on every mark
and already folds the log. So the estimate of *minutes per unit* is a fold (a median over that sefer's
marks), and the question becomes a small knapsack: choose rows whose estimated time fits. No priority
field, no planner, no new noun — a derived estimate and a sort. Empty until the log has work in it,
which the screen must say rather than guess.

**P2 — "What do I owe from the days I missed?" (audit `S13`).** The answered asks of the last *n*
days are already derivable from (plan, log). A single strip on Today — "17 units from 4 days" —
opens the calendar at the oldest unpaid day. It is a query, and it is what makes `ignore` spillover
defensible: the backlog is not rolled forward, but it is not hidden either.

## 14. Acceptance

*(The model's own bar, not the product's: §12 lists what the personas still want.)*

- From Today, one tap marks and the plan's ledger moves. From the tree, the same tap records the
  learning and **leaves the plan alone** — by design (`R2`, `R9`) — and no screen asks which plan it
  was for.
- "Ten a day plus five on Shabbos, off on bein hazmanim" is three rows on one item, and bein hazmanim
  is a day type the user marked by hand — the app computed no calendar to know it.
- A plan asks in the sefer's own unit: "amud 71" or "perek 4", never a daf the sefer does not have.
- Daf 45 and amudim 89–90 are the same fact: marking either moves the same bar, and the display
  scheme decides only which of the two numbers is spoken. A perek's bar is the sum of its amudim, by
  the bigger-half map.
- "A perek a day" is expressible where the perek is the unit, and as a **boundary** amount where the
  amud is (`R25`) — never as a guess about how many amudim a perek holds.
- "Finish this sefer by June" is one item and one target, created on one screen; the rate it implies
  is shown and adopted in one tap, and it lands as a dated row.
- No screen has a mode picker for scheduling, and no two screens offer a different answer to "how
  much does this plan want today?".
- The preview runs to the plan's own end — or one lap for an open-ended plan — and every rule row the
  plan holds has been shown at least once. It says whether it is exact or projected.
- A unit recorded in the grid does **not** clear the plan; the day sheet offers to count it, and the
  plan's rate never moves for work the plan did not ask for.
- The domain still has four nouns (log, plan, day, kind) and no scheduler object.
- Every category the app would otherwise have hardcoded is a kind the user created and can rename,
  extend and collapse — and every row the rules produce says which kind produced it.
- `chv check` runs the same conformance vectors the app runs, in under a second, and `chv export`
  produces the same bytes as Settings → Export for the same state.
- `chv today` names the row that produced each ask, which is the "why" column as a habit.

## 15. Appendix — one plan, end to end

A bochur's zman, in the model, plus two days resolved. It is here because it is the cheapest test of
whether the model is complete: write a real plan down and see what has no place to go.

**Profile-level** — a kind of day belongs to the profile, not to one plan:

```json
{
  "kinds": [
    {"id": "k1", "name": "Bein hazmanim", "target": "day", "colour": "amber"}
  ],
  "kindAssignments": [
    {"kindId": "k1", "from": "2026-01-20", "to": "2026-01-27"}
  ]
}
```

**The plan** — a chain, a per-item target, four rows, one adjustment, and a review of itself. Amounts
are in **amudim**, the ledger's unit (`R18`): the editor was given dapim, and daf 44–63 became amud
87–126. Where this reads "a daf", it is two of them.

```json
{
  "id": "zman", "name": "Zman — Bava Basra",
  "pacing": {"mode": "finishBy", "finishDay": "2026-02-02"},
  "spillover": "ignore",
  "items": [
    {"id": "i1", "kind": "node", "nodeId": "bavaBasraShas", "startUnit": 87, "endUnit": 126,
     "pacing": {"mode": "finishBy", "finishDay": "2026-01-05"}},
    {"id": "i2", "kind": "node", "nodeId": "sukkahShas", "startUnit": 1, "endUnit": 66},
    {"id": "i3", "kind": "review", "ofPlanId": "zman", "windows": [7, 30]}
  ],
  "rows": [
    {"id": "r1", "itemId": "i1", "when": {"any": true},      "amount": 4, "op": "set", "from": "2025-11-24"},
    {"id": "r2", "itemId": "i1", "when": {"weekday": 6},     "amount": 0, "op": "set", "from": "2025-11-24"},
    {"id": "r3", "itemId": "i1", "when": {"daytype": "k1"},  "amount": 2, "op": "set", "from": "2025-11-24"},
    {"id": "r4", "itemId": "i2", "when": {"any": true},      "amount": 2, "op": "set", "from": "2026-01-06"},
    {"id": "r5", "itemId": "i3", "when": {"weekday": 6},                            "from": "2025-11-24"},
    {"id": "r6", "itemId": "i1", "when": {"date": "2025-12-31"}, "amount": 1, "op": "add",
     "from": "2025-12-31", "to": "2025-12-31", "adjustment": true}
  ]
}
```

`r5` has no `amount`, and that is not an omission: a derived scope's amount is the set (`R21`).

**Wednesday 2026-01-21** — bein hazmanim, not Shabbos:

| item | resolution | ask |
|---|---|---|
| i1 | no `date`, no `range`, not Shabbos; `daytype(k1) → 2` beats `any → 4` | **2** = one daf (r3) |
| i2 | not current — i1 still owes units, so the chain has not advanced | nothing |
| i3 | runs on weekday 6 only | — |
| **total** | | **2**, exact |

And the line under it: *at one daf a day you finish Bava Basra on 14 January — 9 days after your target.*
That sentence is **projected**, because it depends on work not yet done (`R12`, `R8`).

**Shabbos 2026-01-24** — still bein hazmanim:

| item | resolution | ask |
|---|---|---|
| i1 | `weekday(6) → 0` beats `daytype(k1) → 2` — **the narrower fact wins** (`R15`) | 0 |
| i2 | still not current | nothing |
| i3 | runs; due set = units of `zman` whose most recent mark is ≥ 7 or ≥ 30 days old | **6**, projected |
| **total** | | **6**, projected |

Three things worth noticing. The self-review is legal because a review scope reads **marks**, not asks
(`R5`). One day can be *exact in its rows and projected in its total* — which is why the label belongs
to each number, not to the plan (`R12`). And `r6` — the one-day adjustment — sits in the same table as
the schedule without pretending to be part of it (`R17`).

**What the same week would take in the shipped schema:** two plans (a chain cannot hold two targets),
one cycle for the review (which has no notion of windows), a goal for the 5 January date, and a
hand-written date row for every yom tov in the year — because *yom tov* was not expressible at all.

### The check this appendix performs

If a real plan cannot be written in this shape without a comment that says "except", the model is not
ready. This one reads without exceptions — which is the bar, and the reason it lives in the document
rather than in a commit message.
