import 'dart:ui' show AppExitResponse;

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
import 'screens/staff_pin.dart';
import 'services/keep_open.dart';
import 'services/settings.dart';
import 'theme.dart';
import 'widgets/motion.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = Settings();
  await settings.load();
  final state = AppState(settings);
  runApp(HopperApp(settings: settings, state: state));
  await KeepOpen.started();
  await KeepOpen.apply(settings);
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
        final pro = settings.design == 'pro';
        HopperType.pro = pro;
        return MaterialApp(
        title: 'Hopper',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light, pro: pro),
        darkTheme: buildTheme(Brightness.dark, pro: pro),
        themeMode: pro ? ThemeMode.dark : settings.themeMode,
        home: AppScope(state: state, child: const Shell()),
      );
      },
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final AppLifecycleListener _life;
  bool _asking = false;

  /// "Keep Hopper open": on a room computer, closing (✕, Cmd+Q, Alt+F4)
  /// needs the staff PIN. Staff closing it on purpose stops the auto-reopen.
  Future<AppExitResponse> _onExitRequested() async {
    final state = AppScope.read(context);
    if (!state.isRoom || !state.settings.keepOpen) return AppExitResponse.exit;
    if (_asking) return AppExitResponse.cancel;
    _asking = true;
    final ok = state.settings.staffPinHash.isEmpty || await askStaffPin(context, state.settings, title: 'Hopper stays open in this room');
    _asking = false;
    if (!ok) return AppExitResponse.cancel;
    await KeepOpen.staffClosed();
    return AppExitResponse.exit;
  }

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onExitRequested: _onExitRequested);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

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
      final pro = roomFlow && state.settings.design == 'pro';
      screen = switch (state.stage) {
        Stage.setup => roomFlow ? const RoomFlow() : const SetupScreen(),
        Stage.copying => pro ? const ProShell(step: 2, child: ProCopying()) : const CopyingScreen(),
        Stage.report => state.result?.shootCode != null
            ? (pro ? const ProShell(step: 3, child: RoomReportScreen()) : const RoomReportScreen())
            : const ReportScreen(),
      };
    }
    final key = '$mode-${state.settings.setupDone}-${state.stage}-${state.staffUnlocked}-${state.showDashboard}-${state.roomStep}-${state.roomHasCards}-${state.finding}';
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
