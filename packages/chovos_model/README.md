# chovos_model

The schedule model of Chovos Hayom: pure Dart, no Flutter, no I/O, no dependencies.

The document it implements is [`docs/SCHEDULE-MODEL.md`](../../docs/SCHEDULE-MODEL.md). The short
version: an append-only log is the truth; a plan says what is asked; a kind names the sets the user
invented; every number the UI shows is a fold over those.

```bash
dart pub get
dart analyze --fatal-infos
dart run tool/self_check.dart      # 117 checks, no test package needed
dart run tool/conformance.dart     # the 18 vectors alone, with names
```

`tool/self_check.dart` is the conformance harness: any port must pass the same file. It is not
`package:test` on purpose — the SDK alone runs it, which is what makes `chv check` trivial and a
port verifiable.

`test/conformance/*.json` is the other half of that promise: a document plus questions with
hand-derived answers, which a port can be fed without reading any Dart. `self_check` replays them, so
they cannot rot into files nobody runs. Format and provenance: `test/conformance/README.md`.

| File | What lives there |
|---|---|
| `day.dart` | the calendar day as an integer, never a `DateTime` |
| `kind.dart` | a set the user named (day / unit / plan), and day-kind assignments |
| `unit_scheme.dart` | the sefer, its primary unit, and the derived daf/perek map |
| `log.dart` | the mark, and the twice-folded log (whole, and per plan) |
| `plan.dart` | items, effective-dated rows, amounts, targets, spillover |
| `ask.dart` | what a plan asks on a day: precedence, `set`/`add`, boundaries, spillover |
| `review.dart` | review windows as a minimum age |
| `ledger.dart` | the four states a row can be in, and the day's rows |
| `rate.dart` | unit-day rate, standing, the rate a target would need |
| `preview.dart` | the derived horizon, and whether each day is exact or projected |
| `health.dart` | why a plan asks nothing |
| `document.dart` | the profile document — also the backup format |
