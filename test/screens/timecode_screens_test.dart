// Draws the take-home done screen with the timecode notes, in both designs.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
import 'package:hopper/screens/find_screens.dart';
import 'package:hopper/services/library.dart';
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

void main() {
  setUpAll(_loadFonts);
  final save = Platform.environment['HOPPER_SHOTS'] != null;

  for (final pro in [false, true]) {
    for (final size in [const Size(1360, 860), const Size(1280, 720)]) {
      final tag = '${pro ? 'pro' : 'classic'}_${size.height.toInt()}';
      testWidgets('take-home done screen shows the timecode notes ($tag)',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final s = Settings();
        await s.load();
        s
          ..deviceMode = 'room'
          ..roomName = 'Edit Suite'
          ..design = pro ? 'pro' : 'classic'
          ..setupDone = true;
        final state = AppState(s)
          ..found = Shoot(
            path: '/srv/Hopper/L3 Media Y1/2026-12-13 GREEN-OWL-89 - Podcast',
            date: DateTime(2026, 12, 13),
            code: 'GREEN-OWL-89',
            title: 'Podcast',
            preset: 'Podcast',
            course: 'L3 Media Y1',
          )
          ..findStep = 'take'
          ..takeStep = 'done'
          ..takeEditApp = 'premiere'
          ..takeResultPath = '/Volumes/SSD/2026-12-13 GREEN-OWL-89 - Podcast'
          ..takeProjectFile =
              '/Volumes/SSD/2026-12-13 GREEN-OWL-89 - Podcast/05 Project/Podcast - Premiere.xml'
          ..takeProjectNotes = [
            'Lined up by timecode: Cam A, Cam B, Audio.',
            'GoPro had no timecode, so it isn’t on the synced timeline. It has its own timeline.',
          ];
        HopperType.pro = pro;
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(pro ? Brightness.dark : Brightness.light, pro: pro),
          home: AppScope(state: state, child: const Scaffold(body: FindFlow())),
        ));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull);
        expect(find.text('Lined up by timecode: Cam A, Cam B, Audio.'),
            findsOneWidget);
        if (save) {
          await expectLater(find.byType(FindFlow),
              matchesGoldenFile('shots/take_done_timecode_$tag.png'));
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 3));
      });
    }
  }
}
