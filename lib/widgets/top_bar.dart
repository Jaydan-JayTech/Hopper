import 'package:flutter/material.dart';

import '../theme.dart';
import 'common.dart';

class HopperTopBar extends StatelessWidget {
  const HopperTopBar({super.key, this.middle, this.trailing = const []});
  final Widget? middle;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.ink, width: 2))),
      child: Row(children: [
        const LogoMark(),
        const SizedBox(width: 10),
        Text('Hopper', style: display(24, c.ink)),
        const SizedBox(width: 20),
        if (middle != null) middle!,
        const Spacer(),
        for (var i = 0; i < trailing.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          trailing[i],
        ],
      ]),
    );
  }
}

/// Copy → Check → Report steps shown while working.
class PhaseSteps extends StatelessWidget {
  const PhaseSteps({super.key, required this.active, this.done = const {}});
  final int active; // 0, 1, 2
  final Set<int> done;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    const labels = ['Copy', 'Check', 'Report'];
    final children = <Widget>[];
    for (var i = 0; i < 3; i++) {
      if (i > 0) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Icon(Icons.chevron_right, size: 18, color: c.muted),
        ));
      }
      final isDone = done.contains(i);
      final isActive = i == active && !isDone;
      children.add(Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isDone ? c.successSoft : (isActive ? c.ink : Colors.transparent),
          borderRadius: BorderRadius.circular(999),
          border: isDone || isActive ? null : Border.all(color: c.line, width: 2),
        ),
        child: Text(
          isDone ? '✓ ${labels[i]}' : '${i + 1} ${labels[i]}',
          style: body(14, isDone ? c.successInk : (isActive ? c.inkOnInk : c.soft), weight: FontWeight.w600),
        ),
      ));
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}
