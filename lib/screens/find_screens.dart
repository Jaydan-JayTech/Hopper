import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../models.dart';
import '../services/find.dart';
import '../services/room.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/hands_off.dart';
import '../widgets/follow_list.dart';
import '../widgets/motion.dart';
import 'folder_picker.dart';
import 'room_screens.dart';
import 'staff_pin.dart';

part 'find/code_step.dart';
part 'find/forgot_step.dart';
part 'find/found_step.dart';
part 'find/take_home.dart';
part 'find/widgets.dart';

/// "Find my footage": a student gets an earlier shoot back with its code,
/// then opens it or takes it to their own computer.
/// No names or logins. 3 wrong codes locks it for a minute; only the last
/// 30 days; Hopper never deletes or moves footage on the server.
class FindFlow extends StatelessWidget {
  const FindFlow({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final steps = [
      ('code', 'Your code'),
      ('forgot', 'Can’t remember'),
      if (state.found != null) ('found', 'Your footage'),
      if (state.found != null) ('take', 'Take it home'),
    ];
    return Column(children: [
      RoomTopBar(
        middle: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (id, label) in steps)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: AnimatedContainer(
                duration: Motion.d(context, 200),
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: state.findStep == id ? c.ink : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: state.findStep == id ? null : Border.all(color: c.line, width: 2),
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(label, style: body(14, state.findStep == id ? c.inkOnInk : c.soft, weight: FontWeight.w600)),
                ),
              ),
            ),
        ]),
      ),
      Expanded(
        child: AnimatedSwitcher(
          duration: Motion.d(context, 300),
          transitionBuilder: Motion.screenTransition,
          child: switch (state.findStep) {
            'forgot' => const _ForgotStep(key: ValueKey('forgot')),
            'found' => const _FoundStep(key: ValueKey('found')),
            'take' => _TakeStep(key: ValueKey('take-${state.takeStep}')),
            _ => const _CodeStep(key: ValueKey('code')),
          },
        ),
      ),
    ]);
  }
}
