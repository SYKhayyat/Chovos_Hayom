# First run on the phone: what to press, and what "right" looks like

The APK builds (`docs/ANDROID-BUILD.md`) and 1,575 tests pass, but **nothing has run on
hardware yet** and the person doing the checking cannot see a screenshot. So this is the
part the tests cannot do: a short ordered list, each item saying what to press and what
should happen, worst-first.

Run it with:

```sh
cd ~/projects/Chovos_Hayom
PATH=$HOME/flutter-3.44.4/bin:$PATH flutter run -d ZA2238DZ92
```

`flutter run` prints Dart errors to the terminal as they happen — a red screen in the
app is the same stack trace there, so keep the terminal in view.

## In order

1. **The app starts and the calendar appears.** The month grid should show today with
   the Hebrew date, and the bottom bar should be reachable one-handed. If it crashes on
   launch, the log is the whole story; nothing else on this list can be judged.
2. **Open a day.** Tap today's cell. The sheet shows the plans that fire, each with an
   amount. Tick one unit. The row should go to *done* and stay put — not disappear, not
   jump to the top.
3. **Tick, then untick.** Long-press or the row's own control (whichever the sheet
   offers) should undo it. The count above must go back down by exactly one. This is the
   path `F11` fixed: **the last word on a unit that day is what counts.**
4. **Make a plan that finishes a perek.** Plans → new → a sefer with a perek map
   (Berachos, Yoma, Shabbos…), turn on **Finish the perek**. Save. On a day the plan
   fires, the sheet should offer *the rest of the perek* — for Berachos from the start,
   dapim 2 to 12, i.e. eleven rows — not the plan's stated rate.
5. **Press `+` on that day.** It should ask for **twelve**, not nine-then-eight. This is
   `PlanEdit`'s fix: `+` raises the number on screen.
6. **Read the plan screen for that plan.** "Asked: N a day" should be in the same
   neighbourhood as the amounts the day sheet is handing out. A plan showing asked ≈ 7
   while its days ask 11 is the bug the `AskAmount` work removed — report it if seen.
7. **A review step.** On a plan with a spaced-repetition step, the review rows should
   appear only for units whose last mark is old enough, and the row should be labelled
   "Review · …". Nothing visual about this has ever been checked on a screen.
8. **The keypad, if a number is typed anywhere.** 240×324 was the size the widget tests
   use; the real screen is 434×965 dp. Check the keypad is not clipped and that T9 entry
   works with the app's own keyboard rather than the system one.
9. **Restart the app.** Everything above should still be there — plans, ticks, days off.
   The perek table is an asset, so it should not have to download anything.
10. **Export a backup, then import it.** Settings → backup. The round trip must keep
    every plan, tick and day off, and a **v7** file must still import — its goals read as
    plans (`_importGoalsAsPlans`), which is the one migration no widget test has run
    against a file the user actually has.

## What is already known, so it is not reported as new

- The app has only ever been run under `flutter test` (widget) and `dart test`
  (domain) — never on Android, never on Windows, never in Chrome.
- `flutter analyze` reports 17 infos, all pre-existing and all in tests.
- The `240×324` layout tests pin the *smallest* surface the app supports, not the phone.

Anything on this list that fails is worth a `TODO(comtai):` marker in the source at the
line that is wrong, plus the log line — that is what turns a session on the phone into
work that survives it.
