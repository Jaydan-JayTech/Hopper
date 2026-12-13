// Draws the Pro screens off-screen at common window sizes so layout
// problems (overflow stripes) fail the build instead of showing on a TV.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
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
      await tester.pump(const Duration(seconds: 1));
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
    await tester.pump(const Duration(seconds: 1));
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
}
