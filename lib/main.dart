import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'app_state.dart';
import 'screens/copying_screen.dart';
import 'screens/mode_chooser.dart';
import 'screens/quick_start.dart';
import 'screens/report_screen.dart';
import 'screens/room_screens.dart';
import 'screens/setup_screen.dart';
import 'screens/staff_dashboard.dart';
import 'services/settings.dart';
import 'theme.dart';
import 'widgets/motion.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = Settings();
  await settings.load();
  final state = AppState(settings);
  runApp(HopperApp(settings: settings, state: state));
  await state.start();
}

class HopperApp extends StatelessWidget {
  const HopperApp({super.key, required this.settings, required this.state});
  final Settings settings;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        Motion.reduce = settings.reduceMotion;
        return MaterialApp(
        title: 'Hopper',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: settings.themeMode,
        home: AppScope(state: state, child: const Shell()),
      );
      },
    );
  }
}

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final mode = state.settings.deviceMode;
    final roomFlow = state.isRoom && !state.staffUnlocked;

    final Widget screen;
    if (mode.isEmpty) {
      screen = ModeChooser(settings: state.settings);
    } else if ((mode == 'room' || mode == 'staff') && !state.settings.setupDone && state.stage == Stage.setup) {
      screen = const QuickStart();
    } else if (state.isStaffMode || (state.isRoom && state.staffUnlocked && state.showDashboard)) {
      screen = const StaffDashboard();
    } else {
      screen = switch (state.stage) {
        Stage.setup => roomFlow ? const RoomFlow() : const SetupScreen(),
        Stage.copying => const CopyingScreen(),
        Stage.report => state.result?.shootCode != null ? const RoomReportScreen() : const ReportScreen(),
      };
    }
    final key = '$mode-${state.settings.setupDone}-${state.stage}-${state.staffUnlocked}-${state.showDashboard}-${state.roomStep}-${state.cards.isEmpty}-${state.finding}';
    return Scaffold(
      backgroundColor: c.bg,
      body: AnimatedSwitcher(
        duration: Motion.d(context, 320),
        transitionBuilder: Motion.screenTransition,
        child: KeyedSubtree(key: ValueKey(key), child: screen),
      ),
    );
  }
}
