// Draws the Pro screens off-screen at common window sizes so layout
// problems (overflow stripes) fail the build instead of showing on a TV.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
import 'package:hopper/models.dart';
import 'package:hopper/services/offload.dart';
import 'package:hopper/screens/room_screens.dart';
import 'package:hopper/screens/settings_dialog.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  for (final (family, file) in [('Inter', 'Inter.ttf'), ('SpaceGrotesk', 'SpaceGrotesk.ttf'), ('JetBrainsMono', 'JetBrainsMono.ttf')]) {
    final bytes = File('assets/fonts/$file').readAsBytesSync();
    final loader = FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

Future<AppState> _state({bool onAirButton = true}) async {
  SharedPreferences.setMockInitialValues({});
  final s = Settings();
  await s.load();
  s
    ..deviceMode = 'room'
    ..roomName = 'Podcast Room'
    ..design = 'pro'
    ..onAirButton = onAirButton
    ..setupDone = true
    ..bookings = 'Mon 15:00-17:00 L3 Media Y2';
  return AppState(s);
}

Widget _app(AppState state, Widget child) {
  HopperType.pro = true;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.dark, pro: true),
    home: AppScope(state: state, child: Scaffold(body: child)),
  );
}

void main() {
  setUpAll(_loadFonts);
  final save = Platform.environment['HOPPER_SHOTS'] != null;

  for (final size in [const Size(1360, 860), const Size(1920, 1080), const Size(1280, 720)]) {
    testWidgets('Pro dashboard fits at ${size.width.toInt()}×${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state();
      await tester.pumpWidget(_app(state, const ProDashboard()));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      if (save && size.width != 1920) {
        await expectLater(find.byType(ProDashboard), matchesGoldenFile('shots/pro_dashboard_${size.height.toInt()}.png'));
      }
      // ON AIR
      state.goOnAir();
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      if (save && size.width == 1360) {
        await expectLater(find.byType(ProDashboard), matchesGoldenFile('shots/pro_on_air.png'));
      }
      state.goOffAir();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('Pro dashboard without the ON AIR button fits', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state(onAirButton: false);
    await tester.pumpWidget(_app(state, const ProDashboard()));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Settings: Look & sound shows both designs', (tester) async {
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state();
    await tester.pumpWidget(_app(state, Builder(builder: (context) => SettingsDialog(settings: state.settings))));
    await tester.pump();
    await tester.tap(find.text('Look & sound'));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    expect(find.text('Classic'), findsOneWidget);
    expect(find.text('Pro'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (save) await expectLater(find.byType(SettingsDialog), matchesGoldenFile('shots/settings_design.png'));
    await tester.tap(find.text('Classic'));
    await tester.pump();
    expect(state.settings.design, 'classic');
  });

  for (final pro in [false, true]) {
    final name = pro ? 'Pro' : 'Classic';
    testWidgets('$name: step 2 (what you filmed) draws without errors', (tester) async {
      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state();
      state.settings.design = pro ? 'pro' : 'classic';
      HopperType.pro = pro;
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light, pro: pro),
        home: AppScope(state: state, child: const Scaffold(body: WhatStep())),
      ));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      if (save) await expectLater(find.byType(WhatStep), matchesGoldenFile('shots/what_${name.toLowerCase()}.png'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('Classic waiting screen still draws', (tester) async {
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state();
    state.settings.design = 'classic';
    HopperType.pro = false;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark),
      home: AppScope(state: state, child: const Scaffold(body: AttractScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    if (save) await expectLater(find.byType(AttractScreen), matchesGoldenFile('shots/classic_attract.png'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  SourceCard fakeCard(String vol, String label, String model, int clips, {bool scanning = false}) {
    final card = SourceCard(path: '/Volumes/$vol', volumeName: vol)
      ..label = label
      ..model = model
      ..brand = 'Sony'
      ..scanning = scanning
      ..firstShot = DateTime(2026, 12, 13, 10, 4)
      ..lastShot = DateTime(2026, 12, 13, 11, 52);
    if (!scanning) {
      card.files = [
        for (var i = 1; i <= clips; i++)
          MediaFile(
            path: '/Volumes/$vol/PRIVATE/M4ROOT/CLIP/C${i.toString().padLeft(4, '0')}.MP4',
            relativePath: 'PRIVATE/M4ROOT/CLIP/C${i.toString().padLeft(4, '0')}.MP4',
            size: 520 * 1000 * 1000,
            modified: DateTime(2026, 12, 13, 10, i % 60),
            kind: MediaKind.video,
          ),
      ];
    }
    return card;
  }

  Widget proApp(AppState state, Widget child, {Size size = const Size(1360, 860)}) {
    HopperType.pro = true;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark, pro: true),
      home: AppScope(state: state, child: Scaffold(body: child)),
    );
  }

  for (final size in [const Size(1360, 860), const Size(1280, 720)]) {
    testWidgets('Pro cards step fits at ${size.width.toInt()}×${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state();
      state.settings.mainDestination = '/Volumes/2TB/Hopper';
      state.cards.addAll([
        fakeCard('A7IV', 'Cam A', 'Sony A7 IV', 38),
        fakeCard('OSMO', 'Cam B', 'DJI Osmo 4', 6),
        fakeCard('SD_CARD', '', '', 0, scanning: true),
      ]);
      state.selectCard(state.cards.first);
      await tester.pumpWidget(proApp(state, const ProShell(step: 0, child: ProCardsStep())));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      if (save) {
        await expectLater(find.byType(ProShell), matchesGoldenFile('shots/pro_cards_${size.height.toInt()}.png'));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Pro what-you-filmed fits in the sidebar layout at ${size.width.toInt()}×${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state();
      await tester.pumpWidget(proApp(state, const ProShell(step: 1, child: WhatStep())));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      if (save) {
        await expectLater(find.byType(ProShell), matchesGoldenFile('shots/pro_what_${size.height.toInt()}.png'));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Pro copying fits at ${size.width.toInt()}×${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state();
      state.settings.mainDestination = '/Volumes/2TB/Hopper';
      final a = fakeCard('A7IV', 'Cam A', 'Sony A7 IV', 38);
      final b = fakeCard('OSMO', 'Cam B', 'DJI Osmo 4', 6);
      state.cards.addAll([a, b]);
      final jobs = [
        for (final card in [a, b])
          for (final f in card.files) CopyJob(file: f, relativeTarget: 'Cam/${f.baseName}'),
      ];
      for (var i = 0; i < 31; i++) {
        jobs[i].status = FileStatus.done;
      }
      for (var i = 38; i < 40; i++) {
        jobs[i].status = FileStatus.copied;
      }
      final r = OffloadRunner(jobs: jobs, projectRoots: ['/Volumes/2TB/Hopper/X'], verify: true, makeProxies: false, onChange: () {})
        ..bytesDone = 33 * 520 * 1000 * 1000
        ..checkBytesDone = 31 * 520 * 1000 * 1000
        ..speed = 412 * 1000 * 1000
        ..currentFile = 'C0032.MP4';
      state.runner = r;
      await tester.pumpWidget(proApp(state, const ProShell(step: 2, child: ProCopying())));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      if (save) {
        await expectLater(find.byType(ProShell), matchesGoldenFile('shots/pro_copying_${size.height.toInt()}.png'));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  for (final size in [const Size(1360, 860), const Size(1280, 720)]) {
    testWidgets('Pro done screen fits at ${size.width.toInt()}×${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state();
      final a = fakeCard('A7IV', 'Cam A', 'Sony A7 IV', 38);
      final jobs = [for (final f in a.files) CopyJob(file: f, relativeTarget: 'Cam A/${f.baseName}')..status = FileStatus.done];
      state.result = OffloadResult(
        cards: [a],
        projectName: 'L3 Media Y1/2026-12-13 GREEN-OWL-89',
        destinations: ['/Volumes/2TB/Hopper/L3 Media Y1/2026-12-13 GREEN-OWL-89'],
        jobs: jobs,
        started: DateTime(2026, 12, 13, 14),
        finished: DateTime(2026, 12, 13, 14, 12),
        verified: true,
        cancelled: false,
        shootCode: 'GREEN-OWL-89',
        preset: 'Interview',
        course: 'L3 Media Y1',
      )..healthDone = true;
      await tester.pumpWidget(proApp(state, const ProShell(step: 3, child: RoomReportScreen())));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      if (save) {
        await expectLater(find.byType(ProShell), matchesGoldenFile('shots/pro_done_${size.height.toInt()}.png'));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('apprenticeship computer: no big shoot code on Who\u2019s it for, copying or Done', (tester) async {
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state();
    state.settings.apprenticePc = true;
    expect(state.isApprenticePc, isTrue);

    await tester.pumpWidget(proApp(state, const ProShell(step: 1, child: WhatStep())));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Your shoot code'), findsNothing);
    expect(find.text('New code'), findsNothing);

    final a = fakeCard('A7IV', 'Cam A', 'Sony A7 IV', 4);
    final jobs = [for (final f in a.files) CopyJob(file: f, relativeTarget: 'Cam A/${f.baseName}')..status = FileStatus.done];
    state.result = OffloadResult(
      cards: [a],
      projectName: 'Riverside/2026-12-13 GREEN-OWL-89',
      destinations: ['/Volumes/2TB/Hopper/Riverside/2026-12-13 GREEN-OWL-89'],
      jobs: jobs,
      started: DateTime(2026, 12, 13, 14),
      finished: DateTime(2026, 12, 13, 14, 12),
      verified: true,
      cancelled: false,
      shootCode: 'GREEN-OWL-89',
      preset: 'Interview',
      course: '',
    )..healthDone = true;
    await tester.pumpWidget(proApp(state, const ProShell(step: 3, child: RoomReportScreen())));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('GREEN-OWL-89'), findsNothing);
    expect(find.text('Take a photo of this now'), findsNothing);
    expect(find.text('Saved with the project'), findsOneWidget);
    expect(find.textContaining('GREEN-OWL-89'), findsOneWidget); // still saved and shown quietly
    if (save) {
      await expectLater(find.byType(ProShell), matchesGoldenFile('shots/pro_done_apprentice.png'));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
