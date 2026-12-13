import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../app_state.dart';
import '../models.dart';
import '../services/media_info.dart';
import '../services/offload.dart';
import '../services/room.dart';
import '../services/server_space.dart';
import '../services/settings.dart';
import '../services/system.dart';
import '../services/updater.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'find_screens.dart';
import 'folder_picker.dart';
import 'settings_dialog.dart';
import 'staff_pin.dart';

part 'room/shared.dart';
part 'room/attract.dart';
part 'room/pro_dashboard.dart';
part 'room/on_air.dart';
part 'room/pro_shell.dart';
part 'room/pro_cards.dart';
part 'room/pro_copying.dart';
part 'room/cards_step.dart';
part 'room/what_step.dart';
part 'room/report.dart';

// =====================================================================
// Room flow
// =====================================================================

class RoomFlow extends StatelessWidget {
  const RoomFlow({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.finding) return const FindFlow();
    if (state.isEditStation || (!state.roomHasCards && state.continuing == null)) {
      if (state.settings.design == 'pro') return const ProDashboard();
      return Theme(data: buildTheme(Brightness.dark), child: const AttractScreen());
    }
    if (state.settings.design == 'pro') {
      return state.roomStep == RoomStep.cards
          ? const ProShell(step: 0, child: ProCardsStep())
          : const ProShell(step: 1, child: WhatStep());
    }
    return state.roomStep == RoomStep.cards ? const CardsStep() : const WhatStep();
  }
}
