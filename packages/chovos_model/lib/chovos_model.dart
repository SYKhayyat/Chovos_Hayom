/// The schedule model: pure Dart, no Flutter, no I/O.
///
/// Read `docs/SCHEDULE-MODEL.md` first. The short version: an append-only log is the truth, a plan
/// says what is asked, a kind names the sets the user invented, and every number the UI shows is a
/// fold over those three.
library;

export 'src/ask.dart';
export 'src/day.dart';
export 'src/document.dart';
export 'src/health.dart';
export 'src/kind.dart';
export 'src/ledger.dart';
export 'src/log.dart';
export 'src/pace.dart';
export 'src/plan.dart';
export 'src/preview.dart';
export 'src/rate.dart';
export 'src/review.dart';
export 'src/table.dart';
export 'src/unit_scheme.dart';
