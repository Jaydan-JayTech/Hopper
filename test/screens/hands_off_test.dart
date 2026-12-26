// The hands-off lock on room computers while copying (1.13).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/theme.dart';
import 'package:hopper/widgets/hands_off.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  for (final (family, file) in [
    ('Inter', 'Inter.ttf'),
    ('SpaceGrotesk', 'SpaceGrotesk.ttf'),
    ('JetBrainsMono', 'JetBrainsMono.ttf')
  ]) {
    final bytes = File('assets/fonts/$file').readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  final save = Platform.environment['HOPPER_SHOTS'] != null;

  for (final pro in [true, false]) {
    testWidgets(
        'locks after 10 s, ignores taps, opens with a 3 s hold, locks again (${pro ? 'Pro' : 'Classic'})',
        (tester) async {
      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      s
        ..deviceMode = 'room'
        ..roomName = 'Media Room'
        ..design = pro ? 'pro' : 'classic';
      final state = AppState(s);
      HopperType.pro = pro;
      var taps = 0;
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(pro ? Brightness.dark : Brightness.light, pro: pro),
        home: AppScope(
          state: state,
          child: Scaffold(
            body: HandsOffLock(
              active: true,
              info: () => const BusyInfo(
                fraction: 0.46,
                title: 'Copying and checking',
                timeLeft: Duration(minutes: 9),
                detail: '42 GB of 92 GB copied · 96 of 214 files',
              ),
              child: Center(
                  child: ElevatedButton(
                      onPressed: () => taps++,
                      child: const Text('Under the lock'))),
            ),
          ),
        ),
      ));

      // Not locked yet: the screen underneath works.
      await tester.tap(find.text('Under the lock'));
      expect(taps, 1);
      expect(find.text('Hold to see details'), findsNothing);

      // 10 seconds with no touches: locked.
      await tester.pump(const Duration(seconds: 11));
      expect(find.text('Hold to see details'), findsOneWidget);
      expect(find.text('46%'), findsOneWidget);
      if (save) {
        await expectLater(
            find.byType(Scaffold),
            matchesGoldenFile(
                'shots/hands_off_${pro ? 'pro' : 'classic'}.png'));
      }

      // Taps and keys do nothing while locked.
      await tester.tap(find.text('Under the lock'), warnIfMissed: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(taps, 1);

      // A quick tap on the hold button isn't enough.
      final hold = find.text('Hold to see details');
      final quick = await tester.startGesture(tester.getCenter(hold));
      await tester.pump(const Duration(milliseconds: 800));
      await quick.up();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Hold to see details'), findsOneWidget);

      // Holding for 3 seconds opens it.
      final g = await tester.startGesture(tester.getCenter(hold));
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await g.up();
      await tester.pump();
      expect(find.text('Hold to see details'), findsNothing);
      await tester.tap(find.text('Under the lock'));
      expect(taps, 2);

      // It locks itself again after 30 seconds.
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('Hold to see details'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('not active: never locks', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final s = Settings();
    await s.load();
    final state = AppState(s);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(
        state: state,
        child: HandsOffLock(
          active: false,
          info: () => const BusyInfo(fraction: 0, title: 'x'),
          child: const Text('free'),
        ),
      ),
    ));
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Hold to see details'), findsNothing);
  });
}
