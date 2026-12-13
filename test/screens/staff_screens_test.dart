// Draws the staff screens that changed in 1.10, in Classic and Pro.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
import 'package:hopper/screens/shoot_tools_dialogs.dart';
import 'package:hopper/screens/staff_dashboard.dart';
import 'package:hopper/services/library.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/theme.dart';
import 'package:hopper/widgets/common.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  for (final (family, file) in [('Inter', 'Inter.ttf'), ('SpaceGrotesk', 'SpaceGrotesk.ttf'), ('JetBrainsMono', 'JetBrainsMono.ttf')]) {
    final bytes = File('assets/fonts/$file').readAsBytesSync();
    final loader = FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  final save = Platform.environment['HOPPER_SHOTS'] != null;
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('hopper_staff_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<AppState> state(bool pro) async {
    SharedPreferences.setMockInitialValues({});
    final s = Settings();
    await s.load();
    s
      ..deviceMode = 'staff'
      ..design = pro ? 'pro' : 'classic'
      ..setupDone = true
      ..statsFolder = p.join(tmp.path, 'stats')
      ..mainDestination = p.join(tmp.path, 'footage');
    Directory(s.statsFolder).createSync(recursive: true);
    Directory(s.mainDestination).createSync(recursive: true);
    final st = AppState(s)..mainSpace = (1600 * 1000 * 1000 * 1000, 8000 * 1000 * 1000 * 1000);
    return st;
  }

  Widget app(AppState st, Widget child, bool pro) {
    HopperType.pro = pro;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(pro ? Brightness.dark : Brightness.light, pro: pro),
      home: AppScope(state: st, child: Scaffold(body: child)),
    );
  }

  for (final pro in [false, true]) {
    final name = pro ? 'pro' : 'classic';
    testWidgets('$name: staff dashboard shows the footage drive panel', (tester) async {
      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final st = await state(pro);
      await tester.pumpWidget(app(st, const StaffDashboard(), pro));
      // The dashboard reads the stats folder from disk: let real file reads finish.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(find.text('Footage drive'), findsOneWidget);
      if (save) await expectLater(find.byType(StaffDashboard), matchesGoldenFile('shots/staff_dashboard_$name.png'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('$name: fix-this-shoot dialog draws', (tester) async {
      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final st = await state(pro);
      final shoot = Shoot(
        path: p.join(st.settings.mainDestination, 'L3 Media Y1', 'Interview', '2026-12-10 BLUE-PANDA-73 - Intervews'),
        date: DateTime(2026, 12, 10),
        code: 'BLUE-PANDA-73',
        title: 'Intervews',
        preset: 'Interview',
        course: 'L3 Media Y1',
      );
      await tester.pumpWidget(app(
        st,
        Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showFixShootDialog(context, st.settings, shoot, ['L3 Media Y1/Interview', 'Apprenticeships/Open Day 2027']),
              child: const Text('open'),
            ),
          ),
        ),
        pro,
      ));
      await tester.tap(find.text('open'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.enterText(find.byType(TextField), 'Interviews');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200)); // buttons fade between states
      expect(tester.takeException(), isNull);
      expect(find.text('L3 Media Y1 / Interview / 2026-12-10 BLUE-PANDA-73 - Interviews'), findsOneWidget);
      final move = tester.widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Move it'));
      expect(move.onPressed, isNotNull, reason: 'Move it should be enabled once something changed');
      if (save) await expectLater(find.byType(AlertDialog), matchesGoldenFile('shots/fix_dialog_$name.png'));
    });
  }
}
