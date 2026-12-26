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
import '../widgets/follow_list.dart';
import 'migrate_screen.dart';
import '../widgets/hands_off.dart';
import '../widgets/motion.dart';
import 'carry_on_widgets.dart';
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
      final pro = state.settings.design == 'pro';
      final home = pro ? const ProDashboard() : const AttractScreen();
      final mig = state.migrateNotNow ? null : state.unfinishedMigration;
      if (mig != null && state.unfinished == null) {
        // A migration that didn't finish: ask on the start screen.
        final note = Stack(children: [
          Positioned.fill(child: home),
          Positioned(left: 40, right: 40, bottom: 22, child: UnfinishedMigrationCard(job: mig, compact: true)),
        ]);
        return pro ? note : Theme(data: buildTheme(Brightness.dark), child: note);
      }
      final withNote = state.unfinished == null || state.isEditStation
          ? home
          // Floats over the least important part of the start screen (Pro:
          // the bottom tiles, Classic: the clock and stats) so the screen
          // keeps its layout at every size.
          : Stack(children: [
              Positioned.fill(child: home),
              if (pro)
                const Positioned(left: 40, right: 40, bottom: 22, child: UnfinishedCopyBanner())
              else
                // Classic: over the clock and stats column, clear of the big buttons.
                const Positioned(top: 96, right: 48, width: 380, child: UnfinishedCopyBanner(narrow: true)),
            ]);
      if (pro) return withNote;
      return Theme(data: buildTheme(Brightness.dark), child: withNote);
    }
    if (state.settings.design == 'pro') {
      return state.roomStep == RoomStep.cards
          ? const ProShell(step: 0, child: ProCardsStep())
          : const ProShell(step: 1, child: WhatStep());
    }
    return state.roomStep == RoomStep.cards ? const CardsStep() : const WhatStep();
  }
}
