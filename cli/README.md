# chv

The command line for a Chovos Hayom profile. Same model as the app, one JSON file, no server.

```bash
dart pub get
dart run bin/chv.dart --help
dart run tool/cli_check.dart     # 62 end-to-end checks, no test package
```

A session, start to finish:

```bash
chv init
chv catalog import assets/catalog/catalog.json     # 268 sefarim; dapim become amudim
# …and, from `perakim.json` beside it, where each perek begins — 74 sefers across
# both Talmuds, so "a perek a day" is expressible as a boundary amount and not as
# a guess. `tool/extract_perakim.py` writes that file from a local Otzaria library.
chv sefer add bavaBasraShas "Bava Basra" --units 350 --unit amud \
    --group perek:1,2,18,30,44,58,76,92,108,130,154
chv plan new zman "Zman" --sefer bavaBasraShas --units 93-126 --per-day 2 \
    --finish 2026-03-01 --spill catch-up
chv plan new chazara "Chazara" --sefer bavaBasraShas --units 1-126 --per-day 1 \
    --review zman@7,30
chv kind mark bein-hazmanim 2026-01-18..2026-01-25
chv today --why
chv mark bavaBasraShas 93 --plan zman --min 12
chv next --minutes 40
chv export ~/backup-2026-01-21.json
```

## What it will not do

- **Edit a mark.** The log is append-only; `chv unmark` appends an `undone`, which is what the app
  does too.
- **Store a derived number.** Every figure — position, ask, rate, what is due — is folded from the
  log on demand. `chv today` and the app on the same file cannot disagree, because there is nothing
  to disagree with.
- **Sync.** One writer at a time (`docs/SCHEDULE-MODEL.md` §6). Two writers on one file will lose
  whichever wrote first.

## The profile

`~/.chovos-hayom/profile.json`, or `--profile <file>`, or `$CHV_PROFILE`. It is written whole, to a
temporary file, then renamed — a crash mid-write leaves the previous profile intact.

`$CHV_TODAY` pins "today" for a reproducible run.

It is also the backup: `chv export` writes the same document the app imports, and `chv import-app`
reads a backup the app wrote (marks only — plans, cycles and goals in an old backup are reported, not
invented).
