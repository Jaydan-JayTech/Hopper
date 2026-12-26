import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'app_state.dart';
import 'models.dart';
import 'screens/copying_screen.dart';
import 'screens/report_screen.dart';
import 'screens/room_screens.dart';
import 'screens/setup_screen.dart';
import 'screens/staff_dashboard.dart';
import 'screens/staff_pin.dart';
import 'services/keep_open.dart';
import 'services/settings.dart';
import 'services/system.dart';
import 'theme.dart';
import 'widgets/hands_off.dart';
import 'screens/files_screen.dart';
import 'screens/setup_wizard.dart';
import 'screens/migrate_screen.dart';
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
        // AppScope sits above the Navigator, so pop-ups (Copy to…, the
        // bookings timetable, clear-out settings) can reach the app state too.
        builder: (context, child) => AppScope(state: state, child: child ?? const SizedBox()),
        home: const Shell(),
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
    if (mode.isEmpty || ((mode == 'room' || mode == 'staff') && !state.settings.setupDone && state.stage == Stage.setup)) {
      // The new setup (1.16): asks what the computer is for first.
      screen = const SetupWizard();
    } else if (state.tool != null && state.stage != Stage.copying) {
      // Files and Migrate open over the start screen.
      final tool = state.tool == 'files' ? const FilesScreen() : const MigrateScreen();
      screen = tool;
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
    final key = '$mode-${state.tool}-${state.settings.setupDone}-${state.stage}-${state.staffUnlocked}-${state.showDashboard}-${state.roomStep}-${state.roomHasCards}-${state.finding}';
    // Hands off: room computers lock while files are being copied or moved.
    final runner = state.runner;
    final copying = state.stage == Stage.copying && runner != null && runner.phase != OffloadPhase.finished && !runner.cancelled;
    return Scaffold(
      backgroundColor: c.bg,
      body: HandsOffLock(
        active: roomFlow && (copying || state.takeBusy || state.migrateBusy),
        info: () => _busyInfo(state),
        child: AnimatedSwitcher(
          duration: Motion.d(context, 320),
          transitionBuilder: Motion.screenTransition,
          child: KeyedSubtree(key: ValueKey(key), child: screen),
        ),
      ),
    );
  }

  static BusyInfo _busyInfo(AppState state) {
    final r = state.runner;
    final m = state.migration;
    if (state.migrateBusy && m != null) {
      return BusyInfo(
        fraction: m.overall,
        title: m.job.move ? 'Moving footage' : 'Copying footage',
        timeLeft: m.timeLeft,
        detail: '${m.job.label} · ${m.checkedFiles} of ${m.files.length} files checked',
      );
    }
    if (state.takeBusy) {
      final t = state.takeProgress!;
      return BusyInfo(
        fraction: t.fraction,
        title: 'Taking it home',
        timeLeft: t.timeLeft,
        detail: '${formatBytes(t.copiedBytes)} of ${formatBytes(t.sizeTotal)} copied, every file checked as it goes',
      );
    }
    if (r == null) return const BusyInfo(fraction: 0, title: 'Copying and checking');
    return BusyInfo(
      fraction: r.overall,
      title: r.phase == OffloadPhase.proxies ? 'Making edit copies' : 'Copying and checking',
      timeLeft: r.timeLeft,
      detail: '${formatBytes(r.bytesDone)} of ${formatBytes(r.totalBytes)} copied · ${r.filesFinished} of ${r.filesToCopy} files',
    );
  }
}
