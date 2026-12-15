/// **The app's calendar day is the model's** (`comtai` #3, step 1).
///
/// This file used to hold a second implementation of `Day` — the same ordinal, the same
/// arithmetic, the same ISO string — with the model's sitting beside it in
/// `packages/chovos_model`. Two implementations of "which day is this" are two answers to
/// every question built on it, and the whole point of the package is that a plan means one
/// thing in the app and in the `chv` command line.
///
/// So the class is the package's, and what stays here is only what is about *this app*: a
/// date picker's first day, which is a widget concern rather than a calendar one.
library;

import 'package:chovos_model/chovos_model.dart' show Day;

export 'package:chovos_model/chovos_model.dart' show Day;

/// The first day a date picker may offer — today, at local midnight.
///
/// A picker needs a `DateTime`, and a custom date picker needs a floor. Building it from
/// [Day] rather than from `DateTime.now()` is what keeps a plan from being dated to 23:40
/// of the day before.
DateTime datePickerFirstDate(DateTime now) => Day.of(now).midnight;
