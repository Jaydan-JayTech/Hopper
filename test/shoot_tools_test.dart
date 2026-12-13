// Checks for 1.10: the staff shoot tools (fix, check again, put back from the
// backup) and the server space forecast. These touch real files in a temp folder.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/services/server_space.dart';
import 'package:hopper/services/shoot_tools.dart';
import 'package:hopper/services/stats_store.dart';
import 'package:path/path.dart' as p;

String md5Of(List<int> bytes) => md5.convert(bytes).toString();

/// Makes a fake shoot with two clips and a Hopper receipt, like a real copy.
({String shoot, Map<String, List<int>> files}) makeShoot(String root, {String rel = 'L3 Media Y1/Interview/2026-12-10 BLUE-PANDA-73 - Interviews'}) {
  final shoot = p.join(root, rel);
  final files = {
    'Cam A - Sony A7 IV/C0001.MP4': List<int>.generate(5000, (i) => i % 251),
    'Cam A - Sony A7 IV/C0002.MP4': List<int>.generate(7000, (i) => (i * 7) % 253),
  };
  final csv = StringBuffer('"File on card","Copied to","Type","Size (bytes)","Shot","Status","MD5"\n');
  files.forEach((rel, bytes) {
    final f = File(p.join(shoot, rel))..createSync(recursive: true);
    f.writeAsBytesSync(bytes);
    csv.writeln('"PRIVATE/${p.basename(rel)}","$rel","Video","${bytes.length}","2026-12-10T10:00:00","Checked","${md5Of(bytes)}"');
  });
  File(p.join(shoot, '_Hopper Reports', '2026-12-10 10.00 Cam A.csv'))
    ..createSync(recursive: true)
    ..writeAsStringSync(csv.toString());
  return (shoot: shoot, files: files);
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('hopper_test_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('fix this shoot: new names', () {
    test('keeps the date and code, changes the title', () {
      expect(renamedShootFolder('2026-12-10 BLUE-PANDA-73 - Intervews', title: 'Interviews'), '2026-12-10 BLUE-PANDA-73 - Interviews');
    });
    test('adds, changes and removes the day', () {
      expect(renamedShootFolder('2026-12-10 BLUE-PANDA-73', day: 3), 'Day 3 - 2026-12-10 BLUE-PANDA-73');
      expect(renamedShootFolder('Day 2 - 2026-12-10 BLUE-PANDA-73 - Vox', day: 3), 'Day 3 - 2026-12-10 BLUE-PANDA-73 - Vox');
      expect(renamedShootFolder('Day 2 - 2026-12-10 BLUE-PANDA-73', day: 0), '2026-12-10 BLUE-PANDA-73');
    });
    test('an empty title just drops it, and unsafe titles are cleaned', () {
      expect(renamedShootFolder('2026-12-10 BLUE-PANDA-73 - Old', title: '  '), '2026-12-10 BLUE-PANDA-73');
      expect(renamedShootFolder('2026-12-10 BLUE-PANDA-73', title: '../../etc'), isNot(contains('/')));
    });
  });

  group('fix this shoot: moving', () {
    test('moves on the server and the backup, with nothing copied or lost', () async {
      final main = p.join(tmp.path, 'main'), backup = p.join(tmp.path, 'backup');
      final s = makeShoot(main);
      makeShoot(backup);
      final err = await moveShoot(
        mainRoot: main,
        backupRoot: backup,
        shootPath: s.shoot,
        toParentRel: 'Apprenticeships/Open Day 2027',
        newName: 'Day 1 - 2026-12-10 BLUE-PANDA-73 - Interviews',
      );
      expect(err, isNull);
      for (final root in [main, backup]) {
        final moved = p.join(root, 'Apprenticeships/Open Day 2027/Day 1 - 2026-12-10 BLUE-PANDA-73 - Interviews');
        expect(File(p.join(moved, 'Cam A - Sony A7 IV/C0001.MP4')).existsSync(), isTrue);
        expect(Directory(p.join(root, 'L3 Media Y1/Interview/2026-12-10 BLUE-PANDA-73 - Interviews')).existsSync(), isFalse);
      }
    });

    test('never moves outside the footage folder', () async {
      final main = p.join(tmp.path, 'main');
      final s = makeShoot(main);
      final err = await moveShoot(mainRoot: main, backupRoot: '', shootPath: s.shoot, toParentRel: '../../somewhere', newName: 'x');
      expect(err, isNotNull);
      expect(Directory(s.shoot).existsSync(), isTrue);
    });

    test('won’t overwrite a folder that’s already there', () async {
      final main = p.join(tmp.path, 'main');
      final s = makeShoot(main);
      Directory(p.join(main, 'Other/2026-12-10 BLUE-PANDA-73 - Interviews')).createSync(recursive: true);
      final err = await moveShoot(mainRoot: main, backupRoot: '', shootPath: s.shoot, toParentRel: 'Other', newName: '2026-12-10 BLUE-PANDA-73 - Interviews');
      expect(err, contains('already'));
      expect(Directory(s.shoot).existsSync(), isTrue);
    });

    test('the move list is every folder that holds a shoot', () {
      final parents = shootParents('/f', ['/f/L3 Media Y1/Interview/a', '/f/Apprenticeships/BCT/b', '/f/L3 Media Y1/Interview/c']);
      expect(parents, ['Apprenticeships/BCT', 'L3 Media Y1/Interview']);
    });
  });

  group('check it again', () {
    test('reads quoted CSV cells, including commas and quotes', () {
      final rows = parseCsv('"a","b, c","say ""hi"""\r\n"1","2","3"\n');
      expect(rows, [
        ['a', 'b, c', 'say "hi"'],
        ['1', '2', '3'],
      ]);
    });

    test('all files match when nothing has changed', () async {
      final s = makeShoot(tmp.path);
      final rec = readShootRecord(s.shoot);
      expect(rec.length, 2);
      final res = await checkShoot(s.shoot, rec);
      expect(res.every((r) => r.state == CheckState.same), isTrue);
    });

    test('spots a missing file and a changed file', () async {
      final s = makeShoot(tmp.path);
      File(p.join(s.shoot, 'Cam A - Sony A7 IV/C0001.MP4')).deleteSync();
      final changed = File(p.join(s.shoot, 'Cam A - Sony A7 IV/C0002.MP4'));
      final bytes = changed.readAsBytesSync()..[10] ^= 0xFF; // same size, one byte flipped
      changed.writeAsBytesSync(bytes);
      final res = await checkShoot(s.shoot, readShootRecord(s.shoot));
      final byName = {for (final r in res) p.basename(r.file.relPath): r.state};
      expect(byName['C0001.MP4'], CheckState.missing);
      expect(byName['C0002.MP4'], CheckState.changed);
    });

    test('a receipt can never point outside the shoot folder', () {
      final s = makeShoot(tmp.path);
      File(p.join(s.shoot, '_Hopper Reports', 'evil.csv')).writeAsStringSync('"File on card","Copied to","Type","Size (bytes)","Shot","Status","MD5"\n"x","../../../etc/passwd","Video","1","","Checked",""\n');
      expect(readShootRecord(s.shoot).any((r) => r.relPath.contains('..')), isFalse);
    });

    test('puts files back from the backup, keeping the changed one aside', () async {
      final main = p.join(tmp.path, 'main'), backup = p.join(tmp.path, 'backup');
      final s = makeShoot(main);
      final b = makeShoot(backup);
      File(p.join(s.shoot, 'Cam A - Sony A7 IV/C0001.MP4')).deleteSync();
      final changed = File(p.join(s.shoot, 'Cam A - Sony A7 IV/C0002.MP4'));
      changed.writeAsBytesSync(changed.readAsBytesSync()..[0] ^= 1);
      final res = await checkShoot(s.shoot, readShootRecord(s.shoot));
      final n = await restoreFromBackup(s.shoot, b.shoot, res);
      expect(n, 2);
      final again = await checkShoot(s.shoot, readShootRecord(s.shoot));
      expect(again.every((r) => r.state == CheckState.same), isTrue);
      final aside = Directory(p.join(s.shoot, 'Cam A - Sony A7 IV')).listSync().where((e) => e.path.contains('.changed-'));
      expect(aside.length, 1);
    });

    test('won’t put back a backup copy that is damaged too', () async {
      final main = p.join(tmp.path, 'main'), backup = p.join(tmp.path, 'backup');
      final s = makeShoot(main);
      final b = makeShoot(backup);
      File(p.join(s.shoot, 'Cam A - Sony A7 IV/C0001.MP4')).deleteSync();
      final bad = File(p.join(b.shoot, 'Cam A - Sony A7 IV/C0001.MP4'));
      bad.writeAsBytesSync(bad.readAsBytesSync()..[3] ^= 1);
      final res = await checkShoot(s.shoot, readShootRecord(s.shoot));
      expect(await restoreFromBackup(s.shoot, b.shoot, res), 0);
    });

    test('saves the result as a report next to the receipts', () async {
      final s = makeShoot(tmp.path);
      final res = await checkShoot(s.shoot, readShootRecord(s.shoot));
      final path = saveCheckReport(s.shoot, res);
      expect(path, isNotNull);
      expect(File(path!).readAsStringSync(), contains('Same'));
    });
  });

  group('server space', () {
    OffloadRecord rec(int daysAgo, int gb, String course) => OffloadRecord(
          id: '$daysAgo$course',
          room: 'Media Room 2',
          time: DateTime(2026, 12, 13).subtract(Duration(days: daysAgo)),
          code: 'RED-FOX-10',
          course: course,
          preset: 'Interview',
          cards: 1,
          files: 10,
          bytes: gb * 1000 * 1000 * 1000,
          seconds: 60,
          failed: 0,
          safe: true,
          warnings: const [],
        );

    test('warns students from 85% used', () {
      expect(spaceIsGettingFull(200, 1000), isFalse); // 80%
      expect(spaceIsGettingFull(150, 1000), isTrue); // 85%
      expect(spaceIsGettingFull(0, 0), isFalse); // unknown
    });

    test('works out the weekly rate, weeks left and biggest courses', () {
      final f = spaceForecast(
        free: 1600 * 1000 * 1000 * 1000,
        total: 8000 * 1000 * 1000 * 1000,
        records: [rec(2, 400, 'BCT Showreel'), rec(10, 300, 'L3 Media Y2'), rec(20, 540, 'BCT Showreel'), rec(40, 999, 'Old')],
        now: DateTime(2026, 12, 13),
      );
      expect(f.used, closeTo(0.8, 0.001));
      expect(f.weeklyBytes, 310 * 1000 * 1000 * 1000); // (400+300+540)/4, the 40-day-old one is ignored
      expect(f.weeksLeft, 5);
      expect(f.biggest.first.$1, 'BCT Showreel');
    });
  });
}
