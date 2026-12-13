import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../models.dart';
import '../services/offload.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'staff_pin.dart';

/// Shown on the copying screen when a card was taken out mid-copy.
/// "Cam B was taken out. Put it back in." with a countdown and a way to
/// finish without it.
class CardOutBanner extends StatefulWidget {
  const CardOutBanner({super.key, required this.runner, required this.cards});

  final OffloadRunner runner;
  final List<SourceCard> cards;

  @override
  State<CardOutBanner> createState() => _CardOutBannerState();
}

class _CardOutBannerState extends State<CardOutBanner> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String get _cardName {
    final path = widget.runner.cardOutPath;
    if (path == null) return 'A card';
    for (final c in widget.cards) {
      if (p.isWithin(c.path, path)) {
        if (c.label.isNotEmpty) return c.label;
        return c.volumeName.isEmpty ? 'A card' : c.volumeName;
      }
    }
    return 'A card';
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.runner;
    final since = r.cardOutSince;
    if (since == null) return const SizedBox.shrink();
    final c = HopperColors.of(context);
    final left = r.cardWait - DateTime.now().difference(since);
    final secs = left.isNegative ? 0 : left.inSeconds;
    final clock = '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
    final name = _cardName;

    return Semantics(
      liveRegion: true,
      label: '$name was taken out. Put it back in.',
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
        decoration: BoxDecoration(
          color: c.warnBg,
          borderRadius: BorderRadius.circular(14),
          border: c.pro
              ? Border.all(color: c.warnInk.withValues(alpha: 0.5))
              : c.border(2),
        ),
        child: Row(children: [
          ExcludeSemantics(
              child: Icon(Icons.sd_card_alert_outlined,
                  size: 34, color: c.warnInk)),
          const SizedBox(width: 16),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$name was taken out. Put it back in.',
                  style: display(22, c.warnInk)),
              const SizedBox(height: 4),
              Text(
                'Copying is paused. Hopper starts that file again from the beginning when the card is back. '
                'If it isn’t back in $clock, Hopper finishes without it.',
                style: body(14, c.warnInk, height: 1.4),
              ),
            ]),
          ),
          const SizedBox(width: 16),
          ChunkyButton(
              label: 'Finish without it', onPressed: r.finishWithoutCard),
        ]),
      ),
    );
  }
}

/// Shown on the start screen when a copy didn't finish last time
/// (Hopper was closed or the computer went off part-way).
/// [narrow] stacks it for a side column.
class UnfinishedCopyBanner extends StatelessWidget {
  const UnfinishedCopyBanner({super.key, this.narrow = false});

  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final j = state.unfinished;
    if (j == null) return const SizedBox.shrink();
    final c = HopperColors.of(context);
    final when = j.started;
    final time = '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    final day = DateUtils.isSameDay(when, DateTime.now()) ? 'today' : '${when.day}/${when.month}';

    final forget = ChunkyButton(
      label: 'Forget it',
      onPressed: () async {
        final ok = await askStaffPin(context, state.settings, title: 'Staff: forget the unfinished copy?');
        if (ok) state.forgetUnfinished();
      },
    );
    final carry = ChunkyButton(
      label: 'Carry on',
      icon: Icons.arrow_forward,
      trailingIcon: true,
      kind: ButtonStyleKind.primary,
      height: 56,
      onPressed: state.carryOn,
    );
    final words = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('A copy didn’t finish last time', style: display(narrow ? 22 : 24, c.warnInk)),
      const SizedBox(height: 4),
      Text(
        'Shoot ${j.shootCode}, started $day at $time. Press Carry on, then put the same cards back in. '
        'Files already copied are kept and checked, and it keeps the same code.',
        style: body(15, c.warnInk, height: 1.4),
      ),
    ]);
    final icon = ExcludeSemantics(child: Icon(Icons.history, size: 36, color: c.warnInk));

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
      decoration: BoxDecoration(
        color: c.warnBg,
        borderRadius: BorderRadius.circular(16),
        border: c.pro ? Border.all(color: c.warnInk.withValues(alpha: 0.5)) : c.border(2),
        boxShadow: [
          c.pro
              ? const BoxShadow(color: Color(0x99000000), blurRadius: 28, offset: Offset(0, 10))
              : BoxShadow(color: c.shadow, offset: const Offset(6, 6)),
        ],
      ),
      child: narrow
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [icon, const Spacer()]),
              const SizedBox(height: 10),
              words,
              const SizedBox(height: 16),
              Row(children: [forget, const SizedBox(width: 12), Expanded(child: carry)]),
            ])
          : Row(children: [
              icon,
              const SizedBox(width: 18),
              Expanded(child: words),
              const SizedBox(width: 16),
              forget,
              const SizedBox(width: 12),
              carry,
            ]),
    );
  }
}

/// On the report: the shoot went to the holding folder, so the card must be kept.
class HeldNote extends StatelessWidget {
  const HeldNote({super.key});

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
          color: c.warnBg, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        ExcludeSemantics(child: Icon(Icons.sd_card_outlined, color: c.warnInk)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Don’t format the card yet. The server was down, so this is kept on this computer for now. '
            'Hopper moves it to the server and checks it again when it’s back.',
            style: body(15, c.warnInk, weight: FontWeight.w600, height: 1.4),
          ),
        ),
      ]),
    );
  }
}
