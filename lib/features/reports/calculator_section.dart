import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/targets.dart';
import '../../application/providers.dart';
import '../../application/settings.dart';
import '../../application/stats.dart';
import '../../core/calendar.dart';
import '../../core/day.dart';
import '../../core/parse.dart';
import '../../core/breakpoints.dart';
import '../../domain/entities/progress_node.dart';
import '../../domain/usecases/calculator_draft.dart';
import '../../domain/usecases/pacing_solver.dart';
import '../../domain/usecases/predictor.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/guarded.dart';
import '../common/naming.dart';
import '../common/node_picker.dart';

enum _CalcMode { rate, cycle, target }

/// Flexible siyum planning.
///  * Rate   — at X/day (and Y on Shabbos), when do I finish?
///  * Cycle  — a custom repeating cycle of any length (you set each day's amount
///             and which cycle-day is today).
///  * Target — to finish by a date, what flat daily rate do I need?
///
/// The third mode is a target in every respect except that it could not be kept:
/// it names a sefer, a target date and the pace that reaches it, which is exactly
/// what `PlanTargets` checks — and the answer used to evaporate the moment you
/// navigated away, because there was nowhere to put it. **Keep it** writes the
/// date into the plan that carries the sefer (or the plan the date implies), which
/// is one write and the same one a sefer's own flag makes.
class CalculatorSection extends ConsumerStatefulWidget {
  const CalculatorSection({super.key});

  @override
  ConsumerState<CalculatorSection> createState() => _CalculatorSectionState();
}

class _CalculatorSectionState extends ConsumerState<CalculatorSection>
    with AutomaticKeepAliveClientMixin {
  String? _nodeId;
  _CalcMode _mode = _CalcMode.rate;

  final _dailyCtrl = TextEditingController(text: '1');
  final _shabbosCtrl = TextEditingController();
  final _cycleCtrl = TextEditingController(text: '5, 5, 5, 5, 5, 0, 10');
  final _cycleStartCtrl = TextEditingController(text: '1');

  /// A year out, as the opening guess for "finish by". Counted in calendar
  /// days, not 8,760 hours — the `Duration` form drifts an hour across a DST
  /// boundary and, started late enough in the evening, names the day before.
  late DateTime _target;

  /// A `TabBarView` disposes the page you tabbed away from, and four
  /// controllers' worth of typing is not something to lose because you glanced
  /// at Siyumim. This is the one section here that holds state a user entered.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // Through the clock, like everything else that asks what day it is: the
    // tests override it, and a screen that reads the wall clock directly is a
    // screen no test can place in time.
    _target = (Day.of(ref.read(clockProvider)()) + 365).midnight;
  }

  @override
  void dispose() {
    _dailyCtrl.dispose();
    _shabbosCtrl.dispose();
    _cycleCtrl.dispose();
    _cycleStartCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // AutomaticKeepAliveClientMixin
    final catalog = ref.watch(mergedCatalogProvider).asData?.value;
    final mode = ref.watch(settingsProvider.select((s) => s.calendar));
    final now = ref.watch(clockProvider)();
    final l10n = AppLocalizations.of(context);

    if (catalog == null) {
      return const Center(child: CircularProgressIndicator());
    }
    // Every node worth targeting: roots, their categories, and individual
    // leaves (a single mesechta/sefer) so a siyum can be computed for one
    // thing, not only for whole categories. Four levels is where a tree of
    // sefarim stops being a list of destinations and starts being a list of
    // dapim.
    final choices = nodeChoices(l10n, catalog, maxDepth: 3);
    if (choices.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    // The *subtree*, not the whole forest. This used to watch
    // `progressForestProvider` and walk all 312 nodes into a parallel list on
    // every build, to read `remaining` and `total` off one of them — so a mark
    // anywhere in the catalog rebuilt this tab. `progressNodeProvider` is a map
    // lookup with value equality on the other side of it, so it notifies only
    // when the thing being counted down actually moved.
    final selectedId = choices.any((c) => c.id == _nodeId)
        ? _nodeId!
        : choices.first.id;
    final selected = ref.watch(progressNodeProvider(selectedId));
    if (selected == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return _body(context, l10n, choices, selectedId, selected, mode, now);
  }

  Widget _body(
    BuildContext context,
    AppLocalizations l10n,
    List<NodeChoice> choices,
    String selectedId,
    ProgressNode selected,
    CalendarMode mode,
    DateTime now,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        NodeDropdown(
          label: l10n.calculatorWhatFinishing,
          choices: choices,
          value: selectedId,
          onChanged: (v) => setState(() => _nodeId = v),
        ),
        const SizedBox(height: 8),
        Text(
          l10n.calculatorRemaining(selected.remaining, selected.total),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        SegmentedButton<_CalcMode>(
          segments: [
            ButtonSegment(
              value: _CalcMode.rate,
              label: Text(l10n.calculatorModeRate),
            ),
            ButtonSegment(
              value: _CalcMode.cycle,
              label: Text(l10n.calculatorModeCycle),
            ),
            ButtonSegment(
              value: _CalcMode.target,
              label: Text(l10n.calculatorModeByDate),
            ),
          ],
          selected: {_mode},
          // The tick beside the selected segment costs about 24dp, and on a
          // 240dp screen that is the difference between "Rate" and a column of
          // letters reading R-a-t-e. The segment is already filled to show
          // which one is chosen, so the tick was saying it twice.
          showSelectedIcon: !isCompact(context),
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        const SizedBox(height: 16),
        ..._inputs(context, l10n, mode, now),
        const SizedBox(height: 24),
        _Result(text: _compute(l10n, selected, mode, now)),
        if (_mode == _CalcMode.target) ...[
          const SizedBox(height: 12),
          _KeepAsTarget(node: selected, target: _target),
        ],
      ],
    );
  }

  List<Widget> _inputs(
    BuildContext context,
    AppLocalizations l10n,
    CalendarMode mode,
    DateTime now,
  ) {
    switch (_mode) {
      case _CalcMode.rate:
        return [
          TextField(
            controller: _dailyCtrl,
            keyboardType: TextInputType.number,
            // The model's amounts are whole units — a daf, a perek, a siman
            // (`R25`) — so the box that feeds it does not take a fraction it
            // would have to round silently.
            decoration: InputDecoration(labelText: l10n.calculatorAmountPerDay),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _shabbosCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: l10n.calculatorAmountShabbos,
              helperText: l10n.calculatorAmountShabbosHelper,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ];
      case _CalcMode.cycle:
        return [
          TextField(
            controller: _cycleCtrl,
            decoration: InputDecoration(
              labelText: l10n.calculatorCycleAmounts,
              helperText: l10n.calculatorCycleAmountsHelper,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cycleStartCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: l10n.calculatorCycleDay,
              helperText: l10n.calculatorCycleDayHelper,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ];
      case _CalcMode.target:
        return [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.calculatorTarget(DateDisplay.format(_target, mode)),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _target,
                    firstDate: datePickerFirstDate(now),

                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _target = picked);
                },
                child: Text(l10n.calculatorPickDate),
              ),
            ],
          ),
        ];
    }
  }

  /// The pace the rate boxes describe, or null while they do not describe one.
  ///
  /// **A half-typed box is a normal state, not an error.** This readout recomputes
  /// on every keystroke, so "5" on the way to "50" must not flash a warning; it
  /// must simply not have an answer yet, and the caller says which box to fill.
  CalculatorDraft? _draft() {
    final perDay = positiveInt(_dailyCtrl.text);
    if (perDay == null) return null;
    final raw = _shabbosCtrl.text.trim();
    if (raw.isEmpty) return CalculatorDraft(perDay: perDay);
    // `0` is a real answer here — "nothing on Shabbos" — so this reads a
    // non-negative integer rather than the positive one used for the base.
    final shabbos = nonNegativeInt(raw);
    if (shabbos == null) return null;
    return CalculatorDraft(perDay: perDay, shabbos: shabbos);
  }

  String _compute(
    AppLocalizations l10n,
    ProgressNode selected,
    CalendarMode mode,
    DateTime now,
  ) {
    final remaining = selected.remaining;
    if (remaining <= 0) return l10n.calculatorAlreadyFinished;
    final today = Day.of(now);

    switch (_mode) {
      case _CalcMode.rate:
        // **The model's question, not the calculator's own arithmetic** (`R8`).
        // These two boxes are a plan's base amount and a row speaking about
        // Saturday; the date they produce comes from walking those rows day by
        // day, which is what the calendar and the plan screens do too. The old
        // path had a flat-pace formula and a Shabbos-aware one, and the two
        // disagreed by a day at the edges.
        final draft = _draft();
        if (draft == null) return l10n.calculatorEnterDailyAmount;
        return _finishText(
          l10n,
          draft.finishFor(remaining: remaining, from: today),
          mode,
          today,
        );

      case _CalcMode.cycle:
        final amounts = _cycleCtrl.text
            .split(',')
            .map((s) => double.tryParse(s.trim()) ?? 0)
            .toList();
        if (amounts.isEmpty) return l10n.calculatorEnterAmounts;
        // Falls back rather than refusing: this is a live readout that
        // recomputes on every keystroke, so a half-typed box is a normal state
        // and not an error to report.
        final startDay = positiveInt(_cycleStartCtrl.text) ?? 1;
        // **The one mode that is not the model's, and the reason is a row kind
        // that does not exist yet.** A cycle's amount depends on the day's
        // position in the cycle, so a five-day cycle drifts across the week and
        // cannot be written as weekday or date rows until step 8 gives it a form.
        // See [CalculatorDraft] — the other two modes go through it.
        final date = Predictor.finishDateWithCycle(
          remaining: remaining,
          amounts: amounts,
          startIndex: startDay - 1,
          from: today,
        );
        if (date == null) return l10n.calculatorCycleNeverFinishes;
        return _finishText(l10n, date, mode, today) +
            l10n.calculatorCycleLength(amounts.length);

      case _CalcMode.target:
        // **The model's arithmetic, because one button below it is the model's
        // write.** This used to be [Predictor.requiredPerDay] — a fractional rate
        // — with a comment saying that the goal line reported the same quantity
        // and that moving this answer onto the model was the step which moved
        // goals. `R22` is that step: the number here and the number the target
        // then reports are `PacingSolver`'s, computed the same way and rendered
        // by the same function, so pressing *Keep as a finish date* cannot change
        // the answer under your hand.
        //
        // A whole unit, not a fraction, because a plan asks for whole units:
        // `ceil(155 / 92) = 2`, and "1.69 a day" was a rate no screen could ever
        // ask for — following it exactly still finishes late.
        final perDay = PacingSolver.perDayFlat(
          remaining: remaining,
          days: Day.of(_target).daysBetween(today) + 1,
        );
        if (perDay <= 0) return l10n.calculatorPickFutureDate;
        return l10n.calculatorRequiredRate(
          measuredPerDayText(perDay.toDouble()),
          DateDisplay.format(_target, mode),
        );
    }
  }

  String _finishText(
    AppLocalizations l10n,
    Day? date,
    CalendarMode mode,
    Day today,
  ) {
    if (date == null) return l10n.calculatorNeverFinish;
    return l10n.calculatorFinishOn(
      DateDisplay.format(date.midnight, mode),
      date.daysBetween(today),
    );
  }
}

/// Keeps what the "By date" mode just worked out, as a finish date on the plan
/// that carries the sefer — or on a plan the date implies, if none does.
///
/// Disabled rather than hidden when this exact date is already the answer: the
/// button is the answer to "can I keep this", and a control that vanishes when the
/// answer is *you already did* is a control that reads as broken.
class _KeepAsTarget extends ConsumerWidget {
  const _KeepAsTarget({required this.node, required this.target});

  final ProgressNode node;
  final DateTime target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final existing = ref.watch(nodeTargetProvider(node.id));
    final already =
        existing != null && existing.check.finishBy == Day.of(target);
    return Align(
      child: FilledButton.icon(
        icon: const Icon(Icons.flag_outlined, size: 18),
        label: Text(
          already ? l10n.calculatorTargetSaved : l10n.calculatorSaveTarget,
        ),
        onPressed: already ? null : () => _save(context, ref),
      ),
    );
  }

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    final name = nodeName(l10n, node.node);
    await guard.run(
      () => setTargetForNode(ref, node.id, Day.of(target)),
      what: l10n.whatSettingTarget(name),
      success: l10n.calculatorTargetSetFor(name),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}
