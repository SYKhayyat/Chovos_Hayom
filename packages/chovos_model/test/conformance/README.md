# Conformance vectors

The artefact a **port** of the schedule model is judged by. Each file is one document and a list of
questions with the answers `docs/SCHEDULE-MODEL.md` promises.

`dart run tool/conformance.dart` replays these alone; `dart run tool/self_check.dart` folds the same
replay into its totals, so a vector that stops being run is a `self_check` failure rather than a dead
file.

## Format

```json
{
  "name": "what this file is about",
  "about": "which rulings it pins, for a reader",
  "doc": { ...a whole Document, exactly as the backup format writes it... },
  "cases": [ { "name": "...", "op": "...", "expect": { ... }, "why": "optional" } ]
}
```

`doc` is parsed by `Document.fromJson`, so a port has to implement the document before it can answer
anything — the format is not a second thing that resembles the backup, it *is* the backup.

Six ops, each one a function the package already exposes:

| op | arguments | expects |
| --- | --- | --- |
| `ask` | `plan`, `item`, `day`, `withSpillover?` | `{units}` or `{none: "<reason prefix>"}` |
| `ledger` | `plan`, `day` | `{totalAsked, rows: ["<sefer>:<unit> <state>"]}` |
| `standing` | `plan`, `asOf` | `{doneUnits, totalUnits, activeDays, unitDays, askedPerDay, ratePerDay, projectedFinish}` |
| `isDone` | `sefer`, `unit` | `{done}` |
| `isDoneFor` | `plan`, `sefer`, `unit` | `{done}` |
| `firstUndoneFor` | `plan`, `sefer`, `start`, `end`, `asOf?` | `{unit}` |

`none` is matched as a **prefix**, because a reason is a sentence meant to be read by whoever is
debugging the port, not an identifier.

## How the numbers here were arrived at, and one honest admission

Every expectation was **derived from the rulings by hand before the replays were run** — from `R2`,
`R4`, `R5`, `R6`, `R9`, `R15`, `R17`, `R25` and the spillover section — not recorded from whatever the
code happened to output. That is the only way a vector means anything: a snapshot of current behaviour
tests that behaviour did not change, not that it is right.

Four of the first eighteen disagreed with the code, and **three of the four were the model's fault**:

- `R4`'s rest day absorbed the catch-up shortfall, because `askFor` added the debt to whatever the day
  already asked for — including zero. A day off that hands back yesterday's debt is not a day off.
- An ask could exceed the units the scope had left: the shortfall was capped by the remaining work and
  then today's base ask was added on top of the cap, so a day sheet could say "six" over four rows.
- `Standing.totalUnits` was `null` for a scope with no stated `endUnit`, although `R6` says such a
  scope is "the rest of the sefer" and the ask already bounds it that way. One scope, two answers
  about its size.
- The fourth was mine: I had written that a plan-less mark *consumes* a row of the day's ask. It does
  not — `R2` says the plan cannot count it, and `L1` says the row is still shown, as
  `recordedNotCounted`. The code was right and the vector was wrong.

Those three are `F22`, `F23` and `F24` in `docs/SCHEDULE-MODEL-IMPLEMENTATION-AUDIT.md`; the fourth
is the reason this section exists.

`F21` was found the same way but by a different route — not by a vector disagreeing, but by writing
one: `Standing`'s unit-day numerator counted a mark that was later taken back on the same day, which
credits work the user undid. That is the direction `F11` says these numbers must never err in, and no
existing check would have found it, because no existing check had ever asked the question.
