import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'app_state.dart';
import 'screens/copying_screen.dart';
import 'screens/report_screen.dart';
import 'screens/setup_screen.dart';
import 'services/settings.dart';
import 'theme.dart';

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
      builder: (context, _) => MaterialApp(
        title: 'Hopper',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: settings.themeMode,
        home: AppScope(state: state, child: const Shell()),
      ),
    );
  }
}

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final Widget screen = switch (state.stage) {
      Stage.setup => const SetupScreen(),
      Stage.copying => const CopyingScreen(),
      Stage.report => const ReportScreen(),
    };
    return Scaffold(
      backgroundColor: c.bg,
      body: AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: KeyedSubtree(key: ValueKey(state.stage), child: screen)),
    );
  }
}
