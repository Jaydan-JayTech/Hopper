// Files and Migrate screens (1.15).
@Timeout(Duration(seconds: 45))
library;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/app_scope.dart';
import 'package:hopper/app_state.dart';
import 'package:hopper/screens/files_screen.dart';
import 'package:hopper/screens/migrate_screen.dart';
import 'package:hopper/services/file_ops.dart';
import 'package:hopper/services/migrate.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/services/system.dart';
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

Future<AppState> _state({bool apprentice = false}) async {
  SharedPreferences.setMockInitialValues({});
  final s = Settings();
  await s.load();
  s
    ..deviceMode = 'room'
    ..roomName = 'Edit Suite'
    ..design = 'pro'
    ..setupDone = true
    ..apprenticePc = apprentice;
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

void main() {
  setUpAll(_loadFonts);
  final save = Platform.environment['HOPPER_SHOTS'] != null;
  late Directory tmp;
  late String home, server, drive;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hopper_files_ui_');
    home = p.join(tmp.path, 'home');
    server = p.join(tmp.path, 'server', 'Hopper');
    drive = p.join(tmp.path, 'Volumes', 'SAMSUNG T7');
    for (final d in ['Movies', 'Documents', 'Downloads', 'Desktop']) {
      Directory(p.join(home, d)).createSync(recursive: true);
    }
    Directory(server).createSync(recursive: true);
    for (final d in ['Love is Love backup', '2026-12-18 Day 2', 'Music']) {
      Directory(p.join(drive, d)).createSync(recursive: true);
    }
    for (final (n, size) in [
      ('C0001.MP4', 1200000),
      ('C0002.MP4', 830000),
      ('ZOOM0001.WAV', 64000),
      ('DSC01422.ARW', 24000)
    ]) {
      File(p.join(drive, n)).writeAsBytesSync(List.filled(size, 0));
    }
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  for (final full in [false, true]) {
    testWidgets(
        'Files: ${full ? 'apprenticeship computer, full access' : 'room computer, student view'}',
        (tester) async {
      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state(apprentice: full);
      final ops = FileOps(
          access: full ? FileAccess.full : FileAccess.student,
          serverFolder: server,
          home: home,
          drives: [Volume(drive, 'SAMSUNG T7')]);
      await tester.pumpWidget(_app(state, FilesScreen(opsForTest: ops)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('C0001.MP4'), findsOneWidget);
      expect(find.text('Love is Love backup'), findsOneWidget);
      // Folders come first.
      expect(tester.getTopLeft(find.text('Music')).dy,
          lessThan(tester.getTopLeft(find.text('C0001.MP4')).dy));
      expect(find.text('Delete'), full ? findsOneWidget : findsNothing);
      expect(find.text('Server'), full ? findsWidgets : findsNothing);
      expect(find.text('Desktop'), full ? findsOneWidget : findsNothing);
      if (!full) expect(find.textContaining('Find my footage'), findsWidgets);
      // Select a file: Rename and Copy to… come on.
      await tester.tap(find.text('C0002.MP4'));
      await tester.pump();
      if (save) {
        await expectLater(find.byType(FilesScreen),
            matchesGoldenFile('shots/files_${full ? 'full' : 'student'}.png'));
      }
      // Double-click a folder to open it.
      await tester.tap(find.text('Music'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('This folder is empty.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Files: delete on the server explains the 30-day Deleted folder',
      (tester) async {
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state(apprentice: true);
    final music = Directory(p.join(server, 'L3 Media', 'Music'))
      ..createSync(recursive: true);
    File(p.join(music.path, 'a.wav')).writeAsBytesSync(List.filled(5000, 0));
    final ops = FileOps(
        access: FileAccess.full,
        serverFolder: server,
        home: home,
        drives: const []);
    late BuildContext ctx;
    await tester.pumpWidget(_app(state, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final result = confirmDelete(ctx, ops, [music.path], counted: (14, 540 * 1000 * 1000));
    await tester.pumpAndSettle();
    expect(find.text('Delete “Music”?'), findsOneWidget);
    expect(find.textContaining('30 days'), findsOneWidget);
    if (save) {
      await expectLater(find.byType(AlertDialog),
          matchesGoldenFile('shots/files_delete.png'));
    }
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(music.existsSync(), isTrue);
  });

  testWidgets('Migrate: pick from and to', (tester) async {
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state(apprentice: true);
    state.tool = 'migrate';
    await tester.pumpWidget(_app(state, const MigrateScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Move a lot of footage'), findsOneWidget);
    if (save) {
      await expectLater(find.byType(MigrateScreen),
          matchesGoldenFile('shots/migrate_setup.png'));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Migrate: a migration that didn’t finish offers Carry on',
      (tester) async {
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state(apprentice: true);
    state.settings.migrateJob =
        '{"sources":["/Volumes/Server/Hopper"],"dest":"/Volumes/LaCie 2 TB","move":false}';
    await tester.pumpWidget(_app(state, const MigrateScreen()));
    await tester.pumpAndSettle();
    expect(find.text('A migration didn’t finish'), findsOneWidget);
    expect(find.text('Carry on'), findsOneWidget);
    await tester.tap(find.text('Forget it'));
    await tester.pumpAndSettle();
    expect(find.text('A migration didn’t finish'), findsNothing);
    expect(state.settings.migrateJob, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  for (final waiting in [false, true]) {
    testWidgets('Migrate: running${waiting ? ', waiting for a drive' : ''}',
        (tester) async {
      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state(apprentice: true);
      final m = Migration(
          MigrateJob(
              sources: ['/Volumes/Server/Hopper'], dest: '/Volumes/LaCie 2 TB'),
          onChange: () {});
      for (var i = 0; i < 1324; i++) {
        m.files.add(MigrateFile('/x/$i', 'Hopper/$i.mp4', 393 * 1000 * 1000)
          ..status = i < 851 ? MigrateStatus.done : MigrateStatus.waiting);
      }
      m
        ..totalBytes = 521 * 1000 * 1000 * 1000
        ..copiedBytes = 340 * 1000 * 1000 * 1000
        ..checkedBytes = 316 * 1000 * 1000 * 1000
        ..speed = 218 * 1000 * 1000
        ..currentFile = 'C0412.MP4'
        ..phase = waiting ? MigratePhase.waitingForDrive : MigratePhase.running
        ..waitingFor = waiting ? 'LaCie 2 TB' : '';
      state.migration = m;
      state.tool = 'migrate';
      await tester.pumpWidget(_app(state, const MigrateScreen()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(state.migrateBusy, isTrue);
      expect(find.text(waiting ? 'Waiting for LaCie 2 TB' : '62%'),
          findsOneWidget);
      // Students on room computers don't get Pause; this is a full-access computer.
      expect(find.text('Stop'), findsOneWidget);
      if (save) {
        await expectLater(
            find.byType(MigrateScreen),
            matchesGoldenFile(
                'shots/migrate_${waiting ? 'waiting' : 'running'}.png'));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
