// Server clear-out (1.16): the staff settings page and the weekly list.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../services/clear_out.dart';
import '../services/library.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec'
];
String _d(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

Future<void> showClearOutSettings(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const ClearOutDialog());

class ClearOutDialog extends StatefulWidget {
  const ClearOutDialog({super.key});
  @override
  State<ClearOutDialog> createState() => _ClearOutDialogState();
}

class _ClearOutDialogState extends State<ClearOutDialog> {
  late ClearOutPolicy _p;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final state = AppScope.of(context);
    final now = state.clearPolicy;
    _p = ClearOutPolicy(
        on: now.on,
        keepDays: now.keepDays,
        warnDays: now.warnDays,
        keep: {...now.keep});
    if (state.serverShoots.isEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => state.loadServerShoots());
    }
  }

  Widget _choice(
      List<(int, String)> options, int value, void Function(int) set) {
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final (v, label) in options)
        ChoiceChip(
            label: Text(label),
            selected: value == v,
            onSelected: (_) => setState(() => set(v))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final shoots = state.serverShoots;
    final (thisMonth, nextMonth, nextBytes) =
        ClearOut.preview(shoots, _p.keepDays, _p.keep, DateTime.now());
    final server = state.settings.mainDestination;

    Widget row(String title, String sub, Widget control) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: body(16, c.ink, weight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(sub, style: body(13.5, c.soft, height: 1.4)),
            const SizedBox(height: 8),
            control,
          ]),
        );

    return AlertDialog(
      title: const Text('Server clear-out'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (server.isEmpty)
                  Text('Set the footage folder (server) first.',
                      style: body(15, c.danger, weight: FontWeight.w600))
                else ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _p.on,
                    onChanged: (v) => setState(() => _p.on = v),
                    title: Text('Clear old shoots off the server',
                        style: body(16, c.ink, weight: FontWeight.w700)),
                    subtitle: Text(
                        'Course shoots only. Apprenticeship projects are never cleared.',
                        style: body(13.5, c.soft)),
                  ),
                  Opacity(
                    opacity: _p.on ? 1 : 0.5,
                    child: IgnorePointer(
                      ignoring: !_p.on,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            row(
                                'Keep shoots for',
                                'Counted from the day each shoot was copied.',
                                _choice(const [
                                  (183, '6 months'),
                                  (365, '1 year'),
                                  (730, '2 years')
                                ], _p.keepDays, (v) => _p.keepDays = v)),
                            row(
                                'Warn students first',
                                'Find my footage shows “leaves the server on …” so they can take it home.',
                                _choice(
                                    const [(14, '2 weeks'), (28, '4 weeks')],
                                    _p.warnDays,
                                    (v) => _p.warnDays = v)),
                            row(
                                'Kept in _Deleted for 30 days',
                                'Cleared shoots wait in the server’s _Deleted folder before they’re really gone. Staff can put them back.',
                                const SizedBox.shrink()),
                            row(
                                'Weekly list for staff',
                                'The staff dashboard shows what goes in the next 7 days, with Keep buttons.',
                                const SizedBox.shrink()),
                          ]),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: c.accentSoft, borderRadius: rad(10)),
                    child: Text(
                      state.serverShootsLoading
                          ? 'Counting the shoots on the server…'
                          : 'With ${ClearOutPolicy.describe(_p.keepDays)}: $thisMonth shoot${thisMonth == 1 ? '' : 's'} would go this month · '
                              '$nextMonth next month (${formatBytes(nextBytes)}).',
                      style: body(14, c.ink, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: server.isEmpty
              ? null
              : () {
                  state.saveClearPolicy(_p);
                  Navigator.of(context).pop();
                },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Staff dashboard: what leaves the server in the next 7 days.
class ClearOutWeek extends StatefulWidget {
  const ClearOutWeek({super.key, this.now});
  final DateTime? now;
  @override
  State<ClearOutWeek> createState() => _ClearOutWeekState();
}

class _ClearOutWeekState extends State<ClearOutWeek> {
  bool _started = false;
  String? _saved;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final state = AppScope.of(context);
    if (state.clearPolicy.on && state.serverShoots.isEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => state.loadServerShoots());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final policy = state.clearPolicy;
    final now = widget.now ?? DateTime.now();
    if (!policy.on) {
      return _panel(c, [
        Text('Server clear-out is off',
            style: body(16, c.ink, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
            'Turn it on in Settings, Staff, if shoots should leave the server after a while.',
            style: body(14, c.soft)),
      ]);
    }
    // Show kept ones too, so Keep can be undone.
    final all = ClearOut(ClearOutPolicy(on: true, keepDays: policy.keepDays))
        .goingWithin(state.serverShoots, now, 7);
    final going = all.where((s) => !ClearOut.isApprenticeship(s)).toList();
    final bytes = going
        .where((s) => !policy.keep.contains(s.code))
        .fold<int>(0, (a, s) => a + s.bytes);
    return _panel(c, [
      Row(children: [
        Expanded(
            child: Text('Leaving the server this week',
                style: body(17, c.ink, weight: FontWeight.w700))),
        if (going.isNotEmpty)
          TextButton(
            onPressed: () => _saveForIt(state, going),
            child: const Text('Save the list for IT'),
          ),
      ]),
      const SizedBox(height: 4),
      Text(
        state.serverShootsLoading
            ? 'Looking at the server…'
            : going.isEmpty
                ? 'Nothing this week.'
                : '${going.length} shoot${going.length == 1 ? '' : 's'} · ${formatBytes(bytes)} · they go to _Deleted for 30 days first',
        style: body(14, c.soft),
      ),
      if (_saved != null) ...[
        const SizedBox(height: 4),
        Text('Saved: $_saved', style: body(13, c.successInk)),
      ],
      const SizedBox(height: 8),
      for (final s in going.take(30))
        _ShootRow(
            shoot: s,
            kept: policy.keep.contains(s.code),
            leaves:
                ClearOut(ClearOutPolicy(on: true, keepDays: policy.keepDays))
                    .leavesOn(s)),
    ]);
  }

  void _saveForIt(dynamic state, List<Shoot> going) {
    final folder = state.settings.statsFolder.isNotEmpty
        ? state.settings.statsFolder as String
        : state.settings.mainDestination as String;
    try {
      final now = DateTime.now();
      final f = File(p.join(folder,
          'Clear-out ${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.csv'));
      f.writeAsStringSync(state.clearOut.csv(going));
      setState(() => _saved = f.path);
    } catch (e) {
      setState(() => _saved = 'couldn’t save ($e)');
    }
  }

  Widget _panel(HopperColors c, List<Widget> children) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: c.panel,
            borderRadius: rad(14),
            border: c.pro ? c.border() : Border.all(color: c.line, width: 2)),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

class _ShootRow extends StatelessWidget {
  const _ShootRow(
      {required this.shoot, required this.kept, required this.leaves});
  final Shoot shoot;
  final bool kept;
  final DateTime? leaves;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final s = shoot;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          flex: 4,
          child: Text(
              '${s.course.isEmpty ? 'Shoot' : s.course} · ${s.preset.isEmpty ? s.code : s.preset}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: body(14, kept ? c.muted : c.ink, weight: FontWeight.w600)),
        ),
        Expanded(flex: 2, child: Text(s.code, style: body(13, c.soft))),
        Expanded(
            flex: 2,
            child: Text(formatBytes(s.bytes),
                textAlign: TextAlign.right, style: body(13, c.soft))),
        const SizedBox(width: 16),
        Expanded(
            flex: 3,
            child: Text(
                kept ? 'Kept' : 'Goes ${leaves == null ? '' : _d(leaves!)}',
                style: body(13, kept ? c.successInk : c.soft))),
        ChunkyButton(
          label: kept ? 'Kept ✓' : 'Keep',
          height: 34,
          kind: kept ? ButtonStyleKind.quiet : ButtonStyleKind.secondary,
          onPressed: () => state.toggleKeep(s.code),
        ),
      ]),
    );
  }
}
