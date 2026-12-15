# Persona audit — `SCHEDULE-MODEL.md`

> Five people who learn, walked through the model as it now stands. For each: what they would try,
> what the plan gives them, and whether the failure is a **gap** (impossible), a **friction**
> (possible, painful), a **deliberate no** (out of scope on purpose), or **wording** (works, reads
> wrong). Severity is what it costs *this* person: **Blocker** = they cannot do their core job;
> **High** = they can, resentfully; **Medium** = surprising; **Low** = cosmetic.
>
> Method: model read against the catalog and the code. `assets/catalog/catalog.json` decides what a
> unit *is* — which turns out to matter more than anything else in this document (S2, S4).

## P1 — The bochur: fixed sedorim, a week that is not fixed

Three sedorim a day: morning Gemara with Rashi–Tosafos, afternoon Mishnayos and mussar, night
chazara. Bein hazmanim changes the pace for three weeks. The maggid shiur moves the shiur pace.
He learns with two chavrusas and marks whatever he actually finished.

| He tries | He gets | Type | Severity |
|---|---|---|---|
| "Off on yom tov" as one rule | No such rule kind. `date`, `range`, `weekday`, `any` — yom tov is none of them; he must add a date row for every yom tov in the year | Gap | **Blocker** — the plan's own §8 example |
| "A perek of Bava Basra by Friday, the next by next Friday" | One pacing per plan. He needs one plan per perek to give each its own `FinishBy` | Gap | **High** (S4) |
| "Finish Nach this zman" (a category) | Plan items point at a sefer with units; a category has no unit count | Gap | Medium |
| "I already did 40 dapim — set the plan up around that" | A plan created today counts only marks carrying *its* id, so it reports 0%. Manual history is invisible to it | Gap | **Blocker** (S1) — the cost of the membership ruling |
| Shabbos off, bein hazmanim at half pace | Two rows (`weekday`, `range`) | works | — |
| "I learned 3 dapim today because the shiur moved" | Recompute exists, but it is a command he must remember, not a rule | Friction | Medium |
| "Today I did perek 4 instead of perek 3" | `+`/`−` day commands (#43) are not in the model; as a `date` row it becomes a permanent rule about that date | Gap | **High** (S6) |
| Mark morning seder and night chazara of the same daf | Two marks, one day: pass counts handle it; the plan asks once, so the second is manual | works, if he understands the two books | Friction | Low (S12) |
| Log two hours at night seder rather than a unit count | Plans ask in units; `durationMin` exists on events but no plan can ask in minutes | Gap | Medium (S9) |
| Print the week for the fridge | No export except a backup file | Gap | Low |

## P2 — The commuter: 20–40 minutes, on a train, gloves on

Learns whenever the seat is free. Does not want a system; wants to open the app and be told one
thing. Will never build a rule table.

| He tries | He gets | Type | Severity |
|---|---|---|---|
| "Just track me, no target" | A plan must hold a pacing constraint; there is no *track* (S8). His only option is the grid, which gives him no percentage and no finish date — the two things that keep him going | Gap | **Blocker** |
| One tap standing on a train | Today → one row → one tap. Works — if the plan asked today | works | — |
| "I haven't learned in four days; what do I owe?" | Today shows today. The backlog lives on the calendar, and under `ignore` spillover nothing rolls in | Gap | **High** (S13) |
| First run: make a plan for Meseches Shabbos | A rule table, a unit range, and a pacing choice before his first daf. The one-field fast path (`L4`) is the whole difference between using the app and deleting it | Friction | **High** |
| "I did half a daf before the train arrived" | Units are binary; no amud units in the catalog, no half state without mefarshim | Gap | Medium (S2, S10) |
| Half a daf, Amud Yomi style | `berachosShas` has 63 units — dapim. There is no amud unit anywhere in the catalog | Gap | Medium (S2) |
| Lost/upgraded phone | Backup is manual and he will not; there is no cloud by design | Deliberate no | High, but stated |
| Reminder before night seder | Out of scope (`§12`) | Deliberate no | — |

## P3 — The masmid: six tracks at once

Daf Yomi Bavli, Yerushalmi, Mishna Yomi, Nach, Rambam three perakim, plus his own chazara, plus a
"finish Shas in seven years" plan. Tracks hours, not just units.

| He tries | He gets | Type | Severity |
|---|---|---|---|
| Six plans, one day sheet | Grouped layout, one group per plan | works | — |
| "What do I do if I only have 40 minutes?" | Six plans, no order, no minimum day | Gap | **High** (S11) |
| Chazara at 1 week / 1 month / 6 months | Review is "what plan X covered in the last *y* days". Interval scheduling was deleted in #45 | Deliberate no | **High** — worth re-examining (S17) |
| A review item's amount | The scope is *derived*, so "1" could mean one unit or the whole set. The model does not say | Gap | Medium (S7) |
| Daf Yomi, but one day behind (or catching up) | `ByCycle` gives today's daf only; there is no offset or catch-up position | Gap | Medium |
| Amud Yomi | No amud unit | Gap | Medium (S2) |
| "I'm on my third time through Mishnayos" | A wrapping plan has no lap counter by design (#41) | Lost by decision | Medium (`L2`) |
| Hours in kollel | No time-based ask or goal | Gap | Medium (S9) |
| Daf Yomi **and** his own Shabbos review covering the same daf | Two plans ask the same unit on the same day; one physical act, two ticks | Friction | **High** (S12) |
| Set "30 a week" instead of "6 a day" | No `week` row kind; he must encode it as five weekdays | Gap | Low |
| New zman: same plan, new start date | No duplicate/template | Gap | Medium (S14) |

## P4 — The beginner: ten minutes, no vocabulary

Baal teshuva, three months in. Does not know what a daf is versus an amud, what "chazara" means, or
which sefer to start with. Wants the app to tell him what to do and to show him he is moving.

| He tries | He gets | Type | Severity |
|---|---|---|---|
| "What should I learn?" | The plan computes; it does not suggest. No starter plans, no template | Gap | **High** (S14) |
| Pirkei Avos, one perek a day | Works — `avos` units are perakim | works | — |
| Understand a rule row | "5 more / 5 in total", "nothing that day / not scheduled" — readable (R14), but the *table* is still a table | Wording, addressed | Low |
| "Why is daf 12 on my list today?" | The ask shows the amount, not which rule produced it | Gap | Medium (S18) |
| Sets an amount too high, gets discouraged | The preview now runs to the plan's end, so he sees the finish date before committing | works — this is R12 earning its place | — |
| Marks the wrong daf | One undo, bulk clear, bulk history | works | — |
| Learns with a friend on Tuesdays | No partner, no shared record; a profile per person is the workaround | Gap | Low (S15) |
| Wants a nudge at 9pm | Out of scope | Deliberate no | Medium |

## P5 — The keypad user: 240×324, no touchscreen, no smartphone

D-pad, T9, MENU softkey, Android 7. It is the whole reason this app targets a phone nobody else
does — and the plan makes plans read-only there (`L6`).

| He tries | He gets | Type | Severity |
|---|---|---|---|
| Create a plan | Read-only. He needs a second device | Deliberate narrowing | **High**, stated as `L6` |
| Read the preview | The screen that makes rules trustworthy is the one that cannot be read at that width | Gap | **High** — sharpens `L6` |
| See why today asks 10 | No per-row explanation, and the table itself is not viewable | Gap | Medium (S18) |
| Tick today's rows | Works — this is what the keypad work bought | works | — |
| Fix a plan that asks nothing | A plan whose item names a deleted node, or whose rows resolve to nothing, shows an empty day. `coversNothing` exists for the node case; the rule case has no state | Gap | Medium (S19) |
| Two plans, six asks, one screen | Focus ring + scrolling; #49/#51 show this path is the least proven in the app | Friction | Medium |

## Consolidated findings

Ordered by what they would cost if the model shipped as written.

| # | Finding | Personas | Type | Severity |
|---|---|---|---|---|
| **S1** | **A plan adopted mid-track reports 0%.** Strict membership means a plan counts only its own marks, so 40 dapim already learned are invisible to a plan created today | all | Gap | **Blocker** |
| **S2** | **No half-unit: the catalog's leaf is the daf or the perek, never the amud.** `berachosShas` = 63, `berachos` = 9; no amud node exists. Amud Yomi and "half a daf" are inexpressible | P1–P3 | Gap | **High** |
| **S3** | **`yom tov` is not a rule kind.** §8's own example is currently false. Needs a Hebrew-calendar predicate, which in turn needs a diaspora/Israel flag (two-day yom tov) | P1, P3 | Gap | **Blocker** |
| **S4** | **Pacing is per plan, not per item.** A chain cannot say "Yoma by Chanuka, Sukkah by Purim", and "a perek by Friday" needs one plan per perek | P1, P3 | Gap | **High** |
| **S5** | **Rules are retroactive.** Everything derived from (plan, log) means editing a rule rewrites the *past's* judgement: last month goes from "behind" to "fine" with nothing said. The model has no `effectiveFrom` | all | Gap | **High** |
| **S6** | **Day commands have no home.** #43's `+`/`−`/skip are one-day nudges; as `date` rows they become permanent, and a plan collects a row per adjustment | P1, P2 | Gap | **High** |
| **S7** | **A derived scope's amount is undefined.** "1" on a review item covering 7 units means one unit, or the set? | P3 | Ambiguity | Medium |
| **S8** | **There is no open-ended plan.** A plan must hold a pacing constraint; "just track me" is not expressible, and the grid gives no percentage | P2, P4 | Gap | **Blocker** for P2 |
| **S9** | **No time-based ask.** `durationMin` is recorded, never asked for; kollel hours are invisible to plans | P1–P3 | Gap | Medium |
| **S10** | **No partial unit** without mefarshim | P2, P4 | Gap | Medium |
| **S11** | **No priority or minimum day.** Six plans, one question unanswered: "what if I have 40 minutes?" | P2, P3 | Gap | **High** |
| **S12** | **One act, two books, two taps.** Two plans asking the same unit need two marks; the model offers no "also count for X" | P1, P3 | Friction | **High** |
| **S13** | **The backlog is invisible on Today.** Today shows today; the backlog is on the calendar | P2 | Gap | High |
| **S14** | **No templates, presets or duplicate.** New zman = rebuild; new user = blank table | P1–P4 | Gap | Medium |
| **S15** | **No partner, chavrusa or class.** Profiles are a workaround; a shared position (rebbe, class) has no representation | P1, P4 | Gap | Low |
| **S16** | **No reminders.** Out of scope by `§12`, and it is the most-requested thing this model cannot give | all | Deliberate no | — |
| **S17** | **Interval/spaced repetition is gone** (#45). The masmid's actual chazara programme has no expression; "review the last *y* days" is a different thing | P3 | Deliberate no | **High**, deserves re-examination |
| **S18** | **No "why is this here today?"** The ask has no rule provenance, which is the one thing that makes a table trustworthy | P3–P5 | Gap | Medium |
| **S19** | **A plan can ask nothing and look fine.** `coversNothing` covers a deleted node; a rule set that resolves to nothing has no state | P1, P5 | Gap | Medium |
| **S20** | **Custom sefarim in plans — verify.** Custom nodes exist; whether the plan's item picker offers them is unchecked | P1, P4 | Verify | — |
| **S21** | **Hebrew-date rows — verify.** Date parsing exists; the rule kind must accept both calendars | P1 | Verify | — |

## The four that must be decided before step 1

These change what a plan **is**, so they cannot wait until after the code:

1. **S1 — adoption.** Strict membership is right for the question "did I do what this plan asked",
   and wrong for the moment of creating a plan. A `startDay` plus "marks before it count as
   adopted", or an explicit adopted-units set, must be chosen. Without it, the best plan in the app
   is the one nobody can start.
2. **S3 — the calendar predicate.** Without a `yom tov` row kind the headline example in §8 is false,
   and the bochur adds ~20 date rows a year by hand.
3. **S5 — retroactivity.** Either rows carry `effectiveFrom` (a plan has a history, and the past keeps
   its judgement), or editing says "this rewrites what the plan asked for" before it is saved.
4. **S6 — the adjustment.** A day command must not become a permanent rule. Either an ephemeral
   `adjustment` on a date, or the day sheet's `+`/`−` write a one-day row that is *marked* as an
   adjustment and can be swept.

`S2` (amud) can be *declared* rather than solved — "the unit is the catalog's leaf; amud is out" —
but it has to be said out loud, in the vocabulary section, because it is the first question a Beis
Midrash will ask.

## What this audit does not cover

- No device: P5 is reasoned from the 240×324 numbers and the existing keypad code (`core/focus.dart`),
  not from a run.
- No user testing: these are argued personas, and the three "Blockers" are judgement calls about
  what a person will tolerate, not measurements.
- The catalog files were read, not enumerated exhaustively: S2 and S4 rest on `unitCount` per node,
  which holds for every node checked (`berachosShas` 63, `berachos` 9, `berachosYerushalmi` 58,
  `berachosRambam` 11) and on there being no amud node at all.

## Dispositions after the review

| Finding | Outcome | Where |
|---|---|---|
| S1 adoption | **Resolved** — a plan starts from a stated position (`startUnit`); the log is never re-tagged | `R2a` |
| S2 amud / Yerushalmi units | **Resolved** — the unit kind belongs to the sefer; amud becomes a catalog entry, not a code change | `R18` |
| S3 yom tov | **Resolved** — user-named *day kinds*, marked by hand; no calendar in the model | `R15`, `§2.3` |
| S4 per-item pacing | **Resolved** — plan pacing with a per-item override | `R22` |
| S5 retroactivity | **Resolved** — rows carry `from`/`to`; editing closes and appends | `R16` |
| S6 day commands | **Resolved** — a one-day row, shown apart, never deleted | `R17` |
| S7 derived-scope amount | **Resolved** — on a derived scope the amount is the set; a number is a type error | `R21` |
| S8 open-ended plan | **Resolved** — "N a day, see the finish date" is the primary creation path | `R8` |
| S11 "40 minutes" | **Proposal** — minutes-per-unit is a fold; the question is a knapsack | `§13 P1` |
| S12 two plans, two marks | **Accepted cost** — books do not share pages | `R19` |
| S13 backlog on Today | **Proposal** — a derived strip over the last *n* days | `§13 P2` |
| S17 spaced repetition | **Resolved as a scope** — interval windows, still derived | `R20`, `R21` |
| S18 "why is this here?" | **Resolved as a discipline** — kinds make the explanation mandatory | `§2.3` |
| S14 templates | **Resolved** — `PlanCopy.of` and a copy action on the plans list: the same instructions, no history, and a self-review re-pointed at the copy | `plan_copy.dart`, `R23` |
| S19 plan asks nothing | **Resolved** — `PlanHealth.asksNothing`; the plans list says "Asks nothing" rather than a rate of zero. `PlanStanding.coversNothing` still answers the deleted-node case | `plan_health.dart` |
| S15 chavrusa / class | **Permitted later** — mark contexts as kinds, not now | `§2.3` |
| S16 reminders | **Deliberate no** | `§12` |
| S20, S21 | **Verify** — custom sefarim in the item picker; Hebrew dates in rows | — |

The one finding the model cannot absorb is `S16`, a deliberate no. **Every other finding is closed.**
The last two were `S19` (a plan that asks nothing now says so rather than printing a rate of zero) and
`S14` (a template is a plan you copy — `PlanCopy`, and a copy action on the plans list).
