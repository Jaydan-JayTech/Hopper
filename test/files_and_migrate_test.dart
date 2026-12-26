// Files and Migrate (1.15).
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/services/file_ops.dart';
import 'package:hopper/services/migrate.dart';
import 'package:hopper/services/system.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late String home, server, drive;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hopper_files_');
    home = p.join(tmp.path, 'home');
    server = p.join(tmp.path, 'server', 'Hopper');
    drive = p.join(tmp.path, 'Volumes', 'SAMSUNG T7');
    for (final d in ['Movies', 'Documents', 'Downloads', 'Desktop']) {
      Directory(p.join(home, d)).createSync(recursive: true);
    }
    Directory(server).createSync(recursive: true);
    Directory(drive).createSync(recursive: true);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  FileOps ops(FileAccess a) => FileOps(
      access: a,
      serverFolder: server,
      home: home,
      drives: [Volume(drive, 'SAMSUNG T7')]);

  group('who sees what', () {
    test(
        'students: drives, Movies, Documents, Downloads; never the server, Desktop or home',
        () {
      final o = ops(FileAccess.student);
      final names = o.places().map((e) => e.name).toList();
      expect(
          names,
          containsAll([
            'SAMSUNG T7',
            Platform.isWindows ? 'Videos' : 'Movies',
            'Documents',
            'Downloads'
          ]));
      expect(names, isNot(contains('Server')));
      expect(names, isNot(contains('Desktop')));
      expect(names, isNot(contains('Home')));
      expect(o.allowed(p.join(drive, 'a', 'b')), isTrue);
      expect(o.allowed(p.join(home, 'Documents', 'x')), isTrue);
      expect(o.allowed(p.join(home, 'Desktop')), isFalse);
      expect(o.allowed(home), isFalse);
      expect(o.allowed(server), isFalse);
      expect(o.allowed(p.join(server, 'L3 Media')), isFalse);
      expect(() => o.list(server), throwsA(isA<FileOpError>()));
      expect(o.canDelete, isFalse);
    });

    test('full access: everything, with Delete', () {
      final o = ops(FileAccess.full);
      final names = o.places().map((e) => e.name).toList();
      expect(
          names, containsAll(['Server', 'Desktop', 'Home', 'This computer']));
      expect(o.allowed(server), isTrue);
      expect(o.canDelete, isTrue);
    });

    test('lists folders first, hides hidden files and the server’s _Deleted',
        () {
      final o = ops(FileAccess.full);
      File(p.join(server, 'b.mp4')).writeAsStringSync('x');
      File(p.join(server, '.hidden')).writeAsStringSync('x');
      Directory(p.join(server, 'a folder')).createSync();
      Directory(p.join(server, '_Deleted')).createSync();
      final names = o.list(server).map((e) => e.name).toList();
      expect(names, ['a folder', 'b.mp4']);
    });
  });

  group('rename and new folder', () {
    test('bad names are refused, good ones work, nothing is overwritten', () {
      final o = ops(FileAccess.student);
      expect(FileOps.nameProblem(''), isNotNull);
      expect(FileOps.nameProblem('a/b'), isNotNull);
      expect(FileOps.nameProblem('.secret'), isNotNull);
      expect(FileOps.nameProblem('Day 2 rushes'), isNull);
      final made = o.newFolder(drive, 'Day 2');
      expect(Directory(made).existsSync(), isTrue);
      expect(() => o.newFolder(drive, 'Day 2'), throwsA(isA<FileOpError>()));
      File(p.join(drive, 'clip.mp4')).writeAsStringSync('x');
      File(p.join(drive, 'other.mp4')).writeAsStringSync('y');
      expect(() => o.rename(p.join(drive, 'clip.mp4'), 'other.mp4'),
          throwsA(isA<FileOpError>()));
      final renamed = o.rename(p.join(drive, 'clip.mp4'), 'interview.mp4');
      expect(File(renamed).readAsStringSync(), 'x');
      expect(() => o.rename(drive, 'Nope'), throwsA(isA<FileOpError>()),
          reason: 'can’t rename a whole drive');
      expect(() => o.newFolder(p.join(home, 'Desktop'), 'x'),
          throwsA(isA<FileOpError>()),
          reason: 'students can’t use the Desktop');
    });
  });

  group('delete', () {
    test('students can’t delete', () {
      File(p.join(drive, 'a.mp4')).writeAsStringSync('x');
      expect(ops(FileAccess.student).delete(p.join(drive, 'a.mp4')),
          throwsA(isA<FileOpError>()));
      expect(File(p.join(drive, 'a.mp4')).existsSync(), isTrue);
    });

    test(
        'on the server it goes to _Deleted/<day>/ keeping its folders, never gone for good',
        () async {
      final o = ops(FileAccess.full);
      final f = File(p.join(server, 'L3 Media', 'shoot', 'Music', 'a.wav'))
        ..createSync(recursive: true);
      f.writeAsStringSync('audio');
      final where = await o.delete(p.join(server, 'L3 Media', 'shoot', 'Music'),
          now: DateTime(2026, 12, 26));
      expect(where, '_Deleted');
      expect(
          Directory(p.join(server, 'L3 Media', 'shoot', 'Music')).existsSync(),
          isFalse);
      expect(
          File(p.join(server, '_Deleted', '2026-12-26', 'L3 Media', 'shoot',
                  'Music', 'a.wav'))
              .readAsStringSync(),
          'audio');
      // The same name again the same day is kept too.
      File(p.join(server, 'L3 Media', 'shoot', 'Music', 'b.wav'))
          .createSync(recursive: true);
      await o.delete(p.join(server, 'L3 Media', 'shoot', 'Music'),
          now: DateTime(2026, 12, 26));
      expect(
          Directory(p.join(server, '_Deleted', '2026-12-26', 'L3 Media',
                  'shoot', 'Music (2)'))
              .existsSync(),
          isTrue);
      expect(() => o.delete(server), throwsA(isA<FileOpError>()),
          reason: 'not the whole server folder');
    });

    test('_Deleted keeps 30 days, then clears only Hopper’s dated folders', () {
      for (final d in ['2026-11-01', '2026-12-20', 'keep me']) {
        Directory(p.join(server, '_Deleted', d)).createSync(recursive: true);
      }
      final cleared =
          FileOps.clearOldDeleted(server, now: DateTime(2026, 12, 26));
      expect(cleared, 1);
      expect(Directory(p.join(server, '_Deleted', '2026-11-01')).existsSync(),
          isFalse);
      expect(Directory(p.join(server, '_Deleted', '2026-12-20')).existsSync(),
          isTrue);
      expect(Directory(p.join(server, '_Deleted', 'keep me')).existsSync(),
          isTrue);
    });
  });

  group('migrate', () {
    final rnd = Random(7);
    String md5Of(String path) =>
        md5.convert(File(path).readAsBytesSync()).toString();

    void makeShoot(String root) {
      for (final (rel, size) in [
        ('Cam A/C0001.MP4', 9 * 1024 * 1024 + 13),
        ('Cam A/C0002.MP4', 300 * 1024),
        ('Audio/ZOOM0001.WAV', 2 * 1024 * 1024),
        ('Photos/RAW/DSC1.ARW', 700 * 1024),
        ('Photos/JPEG/DSC1.JPG', 90 * 1024),
        ('notes.txt', 12),
      ]) {
        final f = File(p.join(root, rel))..createSync(recursive: true);
        f.writeAsBytesSync(List.generate(size, (_) => rnd.nextInt(256)));
      }
      File(p.join(root, '.DS_Store')).writeAsStringSync('mac');
    }

    test('copies a whole folder, keeps every folder, checks every file',
        () async {
      final src = p.join(drive, 'Love is Love');
      makeShoot(src);
      final dest = p.join(tmp.path, 'LaCie');
      Directory(dest).createSync();
      var last = 0.0;
      var backwards = false;
      late Migration mm;
      mm = Migration(MigrateJob(sources: [src], dest: dest), smallFile: 1024 * 1024, onChange: () {
        final now = (mm.copiedBytes + mm.checkedBytes) / (mm.totalBytes == 0 ? 1 : mm.totalBytes * 2);
        if (now + 1e-9 < last) backwards = true;
        last = now;
      });
      await mm.run();
      expect(mm.problems, 0);
      expect(mm.overall, 1.0);
      expect(backwards, isFalse);
      for (final f
          in Directory(src).listSync(recursive: true).whereType<File>()) {
        final rel = p.relative(f.path, from: src);
        if (rel.startsWith('.')) continue;
        final copy = p.join(dest, 'Love is Love', rel);
        expect(md5Of(copy), md5Of(f.path), reason: rel);
      }
      expect(File(p.join(dest, 'Love is Love', '.DS_Store')).existsSync(),
          isFalse);
      expect(
          Directory(dest)
              .listSync(recursive: true)
              .any((e) => e.path.endsWith('.hopper-part')),
          isFalse);
      expect(File(p.join(src, 'notes.txt')).existsSync(), isTrue,
          reason: 'copy keeps the originals');
    });

    test('carrying on: checked files are kept, half-done parts are redone',
        () async {
      final src = p.join(drive, 'Shoot');
      makeShoot(src);
      final dest = p.join(tmp.path, 'Server');
      // From an earlier run: two files done, one half-written part.
      for (final rel in ['Cam A/C0002.MP4', 'notes.txt']) {
        File(p.join(dest, 'Shoot', rel))
          ..createSync(recursive: true)
          ..writeAsBytesSync(File(p.join(src, rel)).readAsBytesSync());
      }
      File(p.join(dest, 'Shoot', 'Cam A', '.C0001.MP4.hopper-part'))
          .writeAsBytesSync([1, 2, 3]);
      final m =
          Migration(MigrateJob(sources: [src], dest: dest), onChange: () {});
      await m.run();
      expect(m.problems, 0);
      expect(
          m.files.where((f) => f.status == MigrateStatus.alreadyThere).length,
          2);
      expect(md5Of(p.join(dest, 'Shoot', 'Cam A', 'C0001.MP4')),
          md5Of(p.join(src, 'Cam A', 'C0001.MP4')));
    });

    test('never overwrites a different file with the same name: keeps both',
        () async {
      final src = p.join(drive, 'S');
      File(p.join(src, 'a.mp4'))
        ..createSync(recursive: true)
        ..writeAsStringSync('new footage');
      final dest = p.join(tmp.path, 'D');
      File(p.join(dest, 'S', 'a.mp4'))
        ..createSync(recursive: true)
        ..writeAsStringSync('older, different length');
      final m =
          Migration(MigrateJob(sources: [src], dest: dest), onChange: () {});
      await m.run();
      expect(File(p.join(dest, 'S', 'a.mp4')).readAsStringSync(),
          'older, different length');
      expect(File(p.join(dest, 'S', 'a (2).mp4')).readAsStringSync(),
          'new footage');
    });

    test('move: originals removed only after everything is checked', () async {
      final src = p.join(drive, 'Day 2');
      makeShoot(src);
      final dest = p.join(tmp.path, 'Archive');
      Directory(dest).createSync();
      final sums = {
        for (final f
            in Directory(src).listSync(recursive: true).whereType<File>())
          if (!p.basename(f.path).startsWith('.'))
            p.relative(f.path, from: src): md5Of(f.path),
      };
      var removedEarly = false;
      late Migration m;
      m = Migration(MigrateJob(sources: [src], dest: dest, move: true),
          onChange: () {
        if (m.phase == MigratePhase.running &&
            m.files.any((f) => !File(f.src).existsSync())) {
          removedEarly = true;
        }
      });
      await m.run();
      expect(removedEarly, isFalse);
      expect(m.problems, 0);
      expect(Directory(src).existsSync(), isFalse,
          reason: 'empty folders tidied away');
      sums.forEach(
          (rel, sum) => expect(md5Of(p.join(dest, 'Day 2', rel)), sum));
    });

    test('waits for an unplugged drive, then carries on', () async {
      final src = p.join(drive, 'W');
      makeShoot(src);
      final dest = p.join(tmp.path, 'LaCie');
      final m =
          Migration(MigrateJob(sources: [src], dest: dest), onChange: () {});
      m.plan();
      // The destination isn't plugged in yet.
      final done = m.run();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(m.phase, MigratePhase.waitingForDrive);
      expect(m.waitingFor, 'LaCie');
      Directory(dest).createSync();
      await done;
      expect(m.problems, 0);
      expect(m.checkedFiles, m.files.length);
    });

    test('won’t copy a folder into itself', () {
      final src = p.join(drive, 'X');
      Directory(p.join(src, 'inside')).createSync(recursive: true);
      expect(
          Migration.problemWith(
              MigrateJob(sources: [src], dest: p.join(src, 'inside'))),
          isNotNull);
      expect(Migration.problemWith(MigrateJob(sources: [src], dest: drive)),
          isNotNull);
      expect(Migration.problemWith(MigrateJob(sources: [src], dest: tmp.path)),
          isNull);
    });

    test('stop keeps what was checked and leaves no part files', () async {
      final src = p.join(drive, 'Big');
      File(p.join(src, 'huge.mov'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(80 * 1024 * 1024, 7));
      final dest = p.join(tmp.path, 'T');
      Directory(dest).createSync();
      final m =
          Migration(MigrateJob(sources: [src], dest: dest), onChange: () {});
      final run = m.run();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      m.cancel();
      await run;
      expect(m.cancelled, isTrue);
      expect(File(p.join(dest, 'Big', 'huge.mov')).existsSync(), isFalse);
      expect(
          Directory(dest)
              .listSync(recursive: true)
              .any((e) => e.path.endsWith('.hopper-part')),
          isFalse);
      expect(File(p.join(src, 'huge.mov')).existsSync(), isTrue);
    });
  });
}
