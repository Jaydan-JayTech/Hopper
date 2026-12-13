// Draws the 1.11 screens (card taken out, unfinished copy, server down,
// kept on this computer) in both designs, at the usual window sizes.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
import 'package:hopper/models.dart';
import 'package:hopper/screens/copying_screen.dart';
import 'package:hopper/screens/room_screens.dart';
import 'package:hopper/services/offload.dart';
import 'package:hopper/services/resume_journal.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/theme.dart';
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

Future<AppState> _state(bool pro) async {
  SharedPreferences.setMockInitialValues({});
  final s = Settings();
  await s.load();
  s
    ..deviceMode = 'room'
    ..roomName = 'Podcast Room'
    ..design = pro ? 'pro' : 'classic'
    ..setupDone = true
    ..mainDestination = '/Volumes/2TB/Hopper';
  return AppState(s);
}

Widget _app(AppState state, Widget child,
    {required bool pro, Brightness b = Brightness.light}) {
  HopperType.pro = pro;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(pro ? Brightness.dark : b, pro: pro),
    home: AppScope(state: state, child: Scaffold(body: child)),
  );
}

SourceCard _card(String vol, String label, int clips) {
  final card = SourceCard(path: '/Volumes/$vol', volumeName: vol)
    ..label = label
    ..model = 'Sony A7 IV'
    ..brand = 'Sony'
    ..scanning = false;
  card.files = [
    for (var i = 1; i <= clips; i++)
      MediaFile(
        path:
            '/Volumes/$vol/PRIVATE/M4ROOT/CLIP/C${i.toString().padLeft(4, '0')}.MP4',
        relativePath:
            'PRIVATE/M4ROOT/CLIP/C${i.toString().padLeft(4, '0')}.MP4',
        size: 520 * 1000 * 1000,
        modified: DateTime(2026, 12, 13, 10, i % 60),
        kind: MediaKind.video,
      ),
  ];
  return card;
}

ResumeJournal _journal() => ResumeJournal(
      shootCode: 'GREEN-OWL-89',
      projectName: 'L3 Media Y1/Interview/2026-12-13 GREEN-OWL-89',
      destinations: [
        '/Volumes/2TB/Hopper/L3 Media Y1/Interview/2026-12-13 GREEN-OWL-89'
      ],
      layout: 'organised',
      preset: 'Interview',
      course: 'L3 Media Y1',
      started: DateTime.now().subtract(const Duration(minutes: 40)),
      targets: const {},
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _done(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  setUpAll(_loadFonts);
  final save = Platform.environment['HOPPER_SHOTS'] != null;
  const sizes = [Size(1360, 860), Size(1280, 720)];

  for (final pro in [true, false]) {
    final name = pro ? 'pro' : 'classic';
    for (final size in sizes) {
      final tag = '${name}_${size.height.toInt()}';

      testWidgets(
          '$name: "a copy didn’t finish" on the start screen at ${size.height.toInt()}',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final state = await _state(pro);
        state.unfinished = _journal();
        await tester.pumpWidget(_app(state, const RoomFlow(), pro: pro));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('A copy didn’t finish last time'), findsOneWidget);
        if (save) {
          await expectLater(find.byType(RoomFlow),
              matchesGoldenFile('shots/unfinished_$tag.png'));
        }

        // Carry on → straight to "put your cards in", same code.
        await tester.tap(find.text('Carry on'));
        await _settle(tester);
        expect(state.unfinished, isNull);
        expect(state.shootCode, 'GREEN-OWL-89');
        expect(state.continuing?.projectName, _journal().projectName);
        expect(state.roomStep, RoomStep.cards);
        expect(tester.takeException(), isNull);
        await _done(tester);
      });

      testWidgets(
          '$name: card taken out while copying at ${size.height.toInt()}',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final state = await _state(pro);
        final a = _card('A7IV', 'Cam A', 20);
        final b = _card('OSMO', 'Cam B', 6);
        state.cards.addAll([a, b]);
        state.selectCard(a);
        final jobs = [
          for (final card in [a, b])
            for (final f in card.files)
              CopyJob(file: f, relativeTarget: '${card.label}/${f.baseName}'),
        ];
        for (var i = 0; i < 20; i++) {
          jobs[i].status = FileStatus.copied;
        }
        final r = OffloadRunner(
            jobs: jobs,
            projectRoots: ['/x'],
            verify: true,
            makeProxies: false,
            onChange: () {})
          ..bytesDone = 20 * 520 * 1000 * 1000
          ..cardOutSince = DateTime.now().subtract(const Duration(seconds: 75))
          ..cardOutPath = b.files[1].path;
        state.runner = r;
        state.stage = Stage.copying;
        final screen = pro
            ? const ProShell(step: 2, child: ProCopying())
            : const CopyingScreen();
        await tester.pumpWidget(_app(state, screen, pro: pro));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(
            find.text('Cam B was taken out. Put it back in.'), findsOneWidget);
        if (save) {
          await expectLater(find.byType(Scaffold),
              matchesGoldenFile('shots/card_out_$tag.png'));
        }
        await tester.tap(find.text('Finish without it'));
        await _done(tester);
      });

      testWidgets(
          '$name: server down → "Keep it here for now" at ${size.height.toInt()}',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final tmp = Directory.systemTemp.createTempSync('hopper-hold-');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final state = await _state(pro);
        state.settings
          ..mainDestination = '${tmp.path}/server-not-here'
          ..holdingFolder = tmp.path;
        state.checkServer();
        state.cards.add(_card('A7IV', 'Cam A', 12));
        expect(state.serverDown, isTrue);
        expect(state.canHold, isTrue);
        expect(state.roomBlocker, contains('can’t reach'));
        final screen =
            pro ? const ProShell(step: 1, child: WhatStep()) : const WhatStep();
        await tester.pumpWidget(_app(state, screen, pro: pro));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        if (save) {
          await expectLater(find.byType(Scaffold),
              matchesGoldenFile('shots/server_down_$tag.png'));
        }
        await tester.tap(find.text('Keep it here for now'));
        await _settle(tester);
        expect(state.holding, isTrue);
        expect(state.roomBlocker, isNull);
        expect(tester.takeException(), isNull);
        if (save) {
          await expectLater(find.byType(Scaffold),
              matchesGoldenFile('shots/holding_$tag.png'));
        }
        await _done(tester);
      });

      testWidgets(
          '$name: kept on this computer report at ${size.height.toInt()}',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final state = await _state(pro);
        final a = _card('A7IV', 'Cam A', 12);
        final jobs = [
          for (final f in a.files)
            CopyJob(file: f, relativeTarget: 'Cam A/${f.baseName}')
              ..status = FileStatus.done
        ];
        state.result = OffloadResult(
          cards: [a],
          projectName: 'L3 Media Y1/2026-12-13 GREEN-OWL-89',
          destinations: ['/hold/L3 Media Y1/2026-12-13 GREEN-OWL-89'],
          jobs: jobs,
          started: DateTime(2026, 12, 13, 14),
          finished: DateTime(2026, 12, 13, 14, 12),
          verified: true,
          cancelled: false,
          shootCode: 'GREEN-OWL-89',
          preset: 'Interview',
          course: 'L3 Media Y1',
        )
          ..healthDone = true
          ..held = true;
        expect(state.result!.safeToFormat, isFalse);
        final screen = pro
            ? const ProShell(step: 3, child: RoomReportScreen())
            : const RoomReportScreen();
        await tester.pumpWidget(_app(state, screen, pro: pro));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(
            find.textContaining('Don’t format the card yet'), findsOneWidget);
        if (save) {
          await expectLater(find.byType(Scaffold),
              matchesGoldenFile('shots/held_report_$tag.png'));
        }
        await _done(tester);
      });
    }
  }
}
