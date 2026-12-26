// New setup, bookings timetable, clear-out and the leaving-soon warning (1.16).
@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
import 'package:hopper/screens/bookings_dialog.dart';
import 'package:hopper/screens/clear_out_screens.dart';
import 'package:hopper/screens/find_screens.dart';
import 'package:hopper/screens/setup_wizard.dart';
import 'package:hopper/services/clear_out.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/services/shared_setup.dart';
import 'package:hopper/theme.dart';
import 'package:path/path.dart' as p;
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

Future<AppState> _state({String mode = 'room', bool setupDone = true}) async {
  SharedPreferences.setMockInitialValues({});
  final s = Settings();
  await s.load();
  s
    ..deviceMode = mode
    ..roomName = 'Podcast Room'
    ..design = 'pro'
    ..setupDone = setupDone
    ..courses = ['L3 Media Y1', 'L2 Creative', 'L3 Media Y2'];
  return AppState(s);
}

Widget _app(AppState state, Widget child) {
  HopperType.pro = true;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.dark, pro: true),
    builder: (context, c) => AppScope(state: state, child: c!),
    home: Scaffold(body: child),
  );
}

void _size(WidgetTester t) {
  t.view.physicalSize = const Size(1360, 860);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(_loadFonts);
  final save = Platform.environment['HOPPER_SHOTS'] != null;
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('hopper_setup_ui_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  testWidgets('setup: welcome, then what the computer is for', (tester) async {
    _size(tester);
    final state = await _state(mode: '', setupDone: false);
    await tester.pumpWidget(_app(state, const SetupWizard()));
    await tester.pumpAndSettle();
    expect(find.text('Hopper'), findsOneWidget);
    if (save) {
      await expectLater(find.byType(SetupWizard),
          matchesGoldenFile('shots/setup_welcome.png'));
    }
    await tester.tap(find.text('Set up this computer'));
    await tester.pumpAndSettle();
    expect(find.text('What’s this computer for?'), findsOneWidget);
    await tester.tap(find.text('Apprenticeship PC'));
    await tester.pumpAndSettle();
    expect(state.settings.deviceMode, 'room');
    expect(state.settings.apprenticePc, isTrue);
    expect(state.settings.design, 'pro');
    if (save) {
      await expectLater(
          find.byType(SetupWizard), matchesGoldenFile('shots/setup_what.png'));
    }
    await tester.tap(find.text('Staff office'));
    await tester.pumpAndSettle();
    expect(state.settings.deviceMode, 'staff');
    expect(state.settings.apprenticePc, isFalse);
  });

  testWidgets('setup: finds the other Hopper computers and copies their setup',
      (tester) async {
    _size(tester);
    final server = p.join(tmp.path, 'server', 'Hopper');
    final stats = p.join(tmp.path, 'Stats');
    Directory(server).createSync(recursive: true);
    final other = Settings();
    SharedPreferences.setMockInitialValues({});
    await other.load();
    other
      ..mainDestination = server
      ..statsFolder = stats
      ..setupDone = true
      ..deviceMode = 'room'
      ..design = 'pro'
      ..staffPinHash = Settings.hashPin('2468')
      ..courses = ['L3 Media Y1', 'Music Tech'];
    for (final (id, name, appr) in [
      ('A', 'Media Room', false),
      ('B', 'Podcast Room', false),
      ('C', 'Apprenticeship Mac 1', true)
    ]) {
      other
        ..roomName = name
        ..apprenticePc = appr;
      SharedSetup.register(other, id: id);
    }
    SharedSetup.publish(other);

    final state = await _state(mode: 'room', setupDone: false);
    state.settings
      ..mainDestination = server
      ..roomName = 'Edit Suite';
    await tester.pumpWidget(_app(state, const SetupWizard(startStep: 2)));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 other Hopper computers'), findsOneWidget);
    expect(find.text('Use their setup'), findsOneWidget);
    if (save) {
      await expectLater(
          find.byType(SetupWizard), matchesGoldenFile('shots/setup_join.png'));
    }
    await tester.runAsync(() async {
      await tester.tap(find.text('Use their setup'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(state.settings.courses, ['L3 Media Y1', 'Music Tech']);
    expect(state.settings.checkPin('2468'), isTrue);
    expect(state.settings.roomName, 'Edit Suite');
    expect(find.text('Checking everything'), findsOneWidget);
    if (save) {
      await expectLater(find.byType(SetupWizard),
          matchesGoldenFile('shots/setup_checks.png'));
    }
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Suite is ready'), findsOneWidget);
    expect(
        find.textContaining('joined 3 other Hopper computers'), findsOneWidget);
    if (save) {
      await expectLater(
          find.byType(SetupWizard), matchesGoldenFile('shots/setup_ready.png'));
    }
    await tester.tap(find.text('Open the room screen'));
    await tester.pump();
    expect(state.settings.setupDone, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('setup: first computer makes the staff PIN', (tester) async {
    _size(tester);
    final server = p.join(tmp.path, 'Hopper');
    Directory(server).createSync();
    final state = await _state(mode: 'room', setupDone: false);
    state.settings.mainDestination = server;
    await tester.pumpWidget(_app(state, const SetupWizard(startStep: 2)));
    await tester.pumpAndSettle();
    expect(find.textContaining('this is the first'), findsOneWidget);
    expect(find.text('Make the staff PIN'), findsOneWidget);
    final pins = find.byType(TextField);
    await tester.enterText(pins.at(1), '1357');
    await tester.enterText(pins.at(2), '1358');
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('The two PINs don’t match.'), findsOneWidget);
    await tester.enterText(pins.at(2), '1357');
    await tester.runAsync(() async {
      await tester.tap(find.text('Next'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(state.settings.checkPin('1357'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bookings: the week, tap to book', (tester) async {
    _size(tester);
    final state = await _state();
    // Monday 11 Jan 2027.
    state.settings.bookings =
        'Mon 10:00-12:00 L3 Media Y1\nTue 13:00-15:00 L2 Creative\nThu 09:00-11:30 L3 Media Y2\n2027-01-13 14:00-16:00 Apprentices';
    await tester
        .pumpWidget(_app(state, BookingsDialog(now: DateTime(2027, 1, 11, 9))));
    await tester.pumpAndSettle();
    expect(find.text('Room bookings · Podcast Room'), findsOneWidget);
    expect(find.text('Apprentices'), findsWidgets);
    if (save) {
      await expectLater(find.byType(BookingsDialog),
          matchesGoldenFile('shots/bookings_week.png'));
    }
    // Tap Friday 10:00 and book it for L2 Creative.
    await tester.tap(find.bySemanticsLabel('Book Fri 10:00'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Friday'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'L2 Creative'));
    await tester.pumpAndSettle();
    if (save) {
      await expectLater(find.byType(AlertDialog),
          matchesGoldenFile('shots/bookings_add.png'));
    }
    await tester.tap(find.text('Book it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save bookings'));
    await tester.pumpAndSettle();
    expect(state.settings.bookings, contains('Fri 10:00-12:00 L2 Creative'));
    expect(state.settings.bookings,
        contains('2027-01-13 14:00-16:00 Apprentices'));
  });

  testWidgets('clear-out: staff settings and the weekly list', (tester) async {
    _size(tester);
    final state = await _state(mode: 'staff');
    state.settings.mainDestination = p.join(tmp.path, 'Hopper');
    Directory(state.settings.mainDestination).createSync();
    state.serverShoots = [];
    await tester.pumpWidget(_app(
        state,
        Builder(
            builder: (ctx) => Center(
                child: TextButton(
                    onPressed: () => showClearOutSettings(ctx),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Clear old shoots off the server'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    if (save) {
      await expectLater(find.byType(AlertDialog),
          matchesGoldenFile('shots/clearout_settings.png'));
    }
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(ClearOutPolicy.load(state.settings.mainDestination).on, isTrue);
    expect(state.clearPolicy.keepDays, 365);
  });

  testWidgets('Find my footage: “leaves the server on …”', (tester) async {
    _size(tester);
    final state = await _state();
    await tester.pumpWidget(_app(
        state,
        Center(
            child: SizedBox(
                width: 700,
                child: LeavingSoon(
                    goes: DateTime(2027, 1, 12),
                    shootDate: DateTime(2026, 1, 12))))));
    await tester.pump();
    expect(find.text('This shoot leaves the server on 12 January'),
        findsOneWidget);
    expect(find.textContaining('nearly a year old'), findsOneWidget);
    if (save) {
      await expectLater(find.byType(LeavingSoon),
          matchesGoldenFile('shots/clearout_warning.png'));
    }
  });
}
