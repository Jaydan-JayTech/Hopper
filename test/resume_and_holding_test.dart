import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/models.dart';
import 'package:hopper/services/hashing.dart';
import 'package:hopper/services/holding.dart';
import 'package:hopper/services/offload.dart';
import 'package:hopper/services/resume_journal.dart';
import 'package:path/path.dart' as p;

late Directory tmp;

File writeFile(String path, int size, [int seed = 1]) {
  final f = File(path)..createSync(recursive: true);
  f.writeAsBytesSync(List.generate(size, (i) => (i * seed + seed) % 251));
  return f;
}

MediaFile media(String cardRoot, String rel, int size) => MediaFile(
      path: p.join(cardRoot, rel),
      relativePath: rel,
      size: size,
      modified: DateTime(2026, 12, 1, 10),
      kind: MediaKind.video,
    );

OffloadRunner runner(List<CopyJob> jobs, List<String> roots,
        {Duration wait = const Duration(seconds: 5)}) =>
    OffloadRunner(
      jobs: jobs,
      projectRoots: roots,
      verify: true,
      makeProxies: false,
      onChange: () {},
      cardWait: wait,
      cardPoll: const Duration(milliseconds: 100),
    );

SourceCard cardWith(String root, List<MediaFile> files) =>
    SourceCard(path: root, volumeName: 'Untitled')..files = files;

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('hopper-111-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('card taken out mid-copy', () {
    test('waits for the card to come back, then copies the file in full',
        () async {
      final card = p.join(tmp.path, 'card');
      final m = media(card, 'C0001.MP4', 300000);
      // The card isn't there (as if it was just pulled out).
      final job = CopyJob(file: m, relativeTarget: 'Cam A/C0001.MP4');
      final r = runner([job], [p.join(tmp.path, 'shoot')]);
      var sawWaiting = false;
      final run = r.run();
      for (var i = 0; i < 40 && !sawWaiting; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        sawWaiting = r.cardOutSince != null;
      }
      expect(sawWaiting, isTrue, reason: 'should show "put the card back in"');
      writeFile(m.path, m.size); // card goes back in
      await run;
      expect(job.status, FileStatus.done);
      expect(r.cardOutSince, isNull);
      final out = File(p.join(tmp.path, 'shoot', 'Cam A', 'C0001.MP4'));
      expect(out.lengthSync(), m.size);
      expect(await md5OfFile(out.path), await md5OfFile(m.path));
      // No half-copied leftovers.
      expect(
          Directory(p.join(tmp.path, 'shoot', 'Cam A')).listSync().length, 1);
    });

    test('gives up after the wait and finishes the rest without that card',
        () async {
      final cardA = p.join(tmp.path, 'A');
      final cardB = p.join(tmp.path, 'B');
      final gone1 = media(cardA, 'one.mp4', 1000);
      final gone2 = media(cardA, 'two.mp4', 1000);
      final ok = media(cardB, 'three.mp4', 2000);
      writeFile(ok.path, ok.size);
      final jobs = [
        CopyJob(file: gone1, relativeTarget: 'A/one.mp4'),
        CopyJob(file: gone2, relativeTarget: 'A/two.mp4'),
        CopyJob(file: ok, relativeTarget: 'B/three.mp4'),
      ];
      final sw = Stopwatch()..start();
      await runner(jobs, [p.join(tmp.path, 'shoot')],
              wait: const Duration(milliseconds: 400))
          .run();
      expect(jobs[0].status, FileStatus.failed);
      expect(jobs[0].error, contains('taken out'));
      // Doesn't wait a second time for the same card.
      expect(jobs[1].status, FileStatus.failed);
      expect(sw.elapsedMilliseconds, lessThan(2500));
      expect(jobs[2].status, FileStatus.done);
    });

    test('"Finish without it" stops waiting straight away', () async {
      final m = media(p.join(tmp.path, 'card'), 'x.mp4', 1000);
      final job = CopyJob(file: m, relativeTarget: 'x.mp4');
      final r = runner([job], [p.join(tmp.path, 'shoot')],
          wait: const Duration(minutes: 10));
      final run = r.run();
      while (r.cardOutSince == null) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      r.finishWithoutCard();
      await run.timeout(const Duration(seconds: 3));
      expect(job.status, FileStatus.failed);
    });

    test('a copy broken for another reason fails without waiting', () async {
      final m = media(p.join(tmp.path, 'card'), 'short.mp4', 5000);
      writeFile(m.path, 100); // card gives fewer bytes than expected
      final job = CopyJob(file: m, relativeTarget: 'short.mp4');
      final r = runner([job], [p.join(tmp.path, 'shoot')]);
      await r.run().timeout(const Duration(seconds: 3));
      expect(job.status, FileStatus.failed);
      expect(r.cardOutSince, isNull);
    });

    test('volumeOf finds the card from a file path', () {
      expect(OffloadRunner.volumeOf('/Volumes/Untitled/DCIM/100/C1.MP4'),
          '/Volumes/Untitled');
      expect(OffloadRunner.volumeOf(r'E:\PRIVATE\M4ROOT\CLIP\C1.MP4'), r'E:\');
    });
  });

  group('carrying on after a restart', () {
    test('the note saves, loads and refuses paths that climb out', () async {
      final card = p.join(tmp.path, 'card');
      final f = media(card, 'C1.MP4', 10);
      final c = cardWith(card, [f]);
      final j = ResumeJournal.fromJobs(
        shootCode: 'K7Q2',
        projectName: 'Media/Shoot',
        destinations: ['/srv/Media/Shoot'],
        layout: 'organised',
        preset: 'Interview',
        course: 'Media L3',
        cards: [c],
        jobs: [CopyJob(file: f, relativeTarget: 'Cam A/C1.MP4')],
      );
      final data = p.join(tmp.path, 'data');
      await j.save(data);
      final back = ResumeJournal.load(data)!;
      expect(back.shootCode, 'K7Q2');
      expect(back.targets.values.single, 'Cam A/C1.MP4');
      ResumeJournal.clear(data);
      expect(ResumeJournal.load(data), isNull);

      final bad = j.toJson()..['projectName'] = '../../etc';
      expect(ResumeJournal.fromJson(bad), isNull);
      final badTarget = j.toJson()..['targets'] = {'k': '../outside.mp4'};
      expect(ResumeJournal.fromJson(badTarget)!.targets, isEmpty);
    });

    test('skips finished files, re-copies the half-copied one, checks them all',
        () async {
      final card = p.join(tmp.path, 'card');
      final done = media(card, 'C1.MP4', 40000);
      final half = media(card, 'C2.MP4', 60000);
      final fresh = media(card, 'C3.MP4', 20000);
      for (final m in [done, half, fresh]) {
        writeFile(m.path, m.size, m.size % 7 + 1);
      }
      final c = cardWith(card, [done, half, fresh]);
      final shoot = p.join(tmp.path, 'shoot');
      // Last time: C1 finished, C2 got half way (only a .hopper-part file).
      Directory(p.join(shoot, 'Cam A')).createSync(recursive: true);
      File(done.path).copySync(p.join(shoot, 'Cam A', 'C1.MP4'));
      writeFile(p.join(shoot, 'Cam A', '.C2.MP4.hopper-part'), 1000);
      final journal = ResumeJournal(
        shootCode: 'K7Q2',
        projectName: 'shoot',
        destinations: [shoot],
        layout: 'organised',
        preset: '',
        course: '',
        started: DateTime.now(),
        targets: {
          ResumeJournal.keyFor(c, done): 'Cam A/C1.MP4',
          ResumeJournal.keyFor(c, half): 'Cam A/C2.MP4',
        },
      );
      // Planned again after the restart, the names would have changed.
      final jobs = [
        CopyJob(file: done, relativeTarget: 'Cam A/C1 (2).MP4'),
        CopyJob(file: half, relativeTarget: 'Cam A/C2 (2).MP4'),
        CopyJob(file: fresh, relativeTarget: 'Cam A/C3.MP4'),
      ];
      expect(journal.applyTo(jobs, [c], [shoot]), 1);
      expect(jobs[0].relativeTarget, 'Cam A/C1.MP4');
      expect(jobs[0].status, FileStatus.copied);
      expect(jobs[1].relativeTarget, 'Cam A/C2.MP4');
      expect(jobs[1].status, FileStatus.waiting);

      await runner(jobs, [shoot]).run();
      for (final j in jobs) {
        expect(j.status, FileStatus.done, reason: j.relativeTarget);
        expect(await md5OfFile(p.join(shoot, j.relativeTarget)),
            await md5OfFile(j.file.path));
      }
      final names = Directory(p.join(shoot, 'Cam A'))
          .listSync()
          .map((e) => p.basename(e.path))
          .toSet();
      expect(names, {'C1.MP4', 'C2.MP4', 'C3.MP4'});
    });

    test('all files already copied: still checks them', () async {
      final card = p.join(tmp.path, 'card');
      final m = media(card, 'C1.MP4', 5000);
      writeFile(m.path, m.size, 3);
      final c = cardWith(card, [m]);
      final shoot = p.join(tmp.path, 'shoot');
      Directory(shoot).createSync();
      File(m.path).copySync(p.join(shoot, 'C1.MP4'));
      final journal = ResumeJournal(
        shootCode: 'X',
        projectName: 'shoot',
        destinations: [shoot],
        layout: 'simple',
        preset: '',
        course: '',
        started: DateTime.now(),
        targets: {ResumeJournal.keyFor(c, m): 'C1.MP4'},
      );
      final jobs = [CopyJob(file: m, relativeTarget: 'C1.MP4')];
      journal.applyTo(jobs, [c], [shoot]);
      await runner(jobs, [shoot]).run();
      expect(jobs.single.status, FileStatus.done);
      expect(jobs.single.checksum, await md5OfFile(m.path));
    });

    test('a finished file that was changed since is caught by the check',
        () async {
      final card = p.join(tmp.path, 'card');
      final m = media(card, 'C1.MP4', 5000);
      writeFile(m.path, m.size, 3);
      final c = cardWith(card, [m]);
      final shoot = p.join(tmp.path, 'shoot');
      writeFile(
          p.join(shoot, 'C1.MP4'), m.size, 5); // same size, different bytes
      final journal = ResumeJournal(
        shootCode: 'X',
        projectName: 'shoot',
        destinations: [shoot],
        layout: 'simple',
        preset: '',
        course: '',
        started: DateTime.now(),
        targets: {ResumeJournal.keyFor(c, m): 'C1.MP4'},
      );
      final jobs = [CopyJob(file: m, relativeTarget: 'C1.MP4')];
      journal.applyTo(jobs, [c], [shoot]);
      await runner(jobs, [shoot]).run();
      expect(jobs.single.status, FileStatus.failed);
    });
  });

  group('holding folder', () {
    test('moves a held shoot to the server, checked, then tidies up', () async {
      final hold = p.join(tmp.path, 'hold');
      final server = p.join(tmp.path, 'server');
      Directory(server).createSync();
      writeFile(p.join(hold, 'Media', 'Shoot', 'Cam A', 'C1.MP4'), 30000, 2);
      writeFile(p.join(hold, 'Media', 'Shoot', 'Cam B', 'C9.MP4'), 20000, 3);
      final h = HeldShoot(
          code: 'K7Q2',
          projectName: p.join('Media', 'Shoot'),
          since: DateTime.now());
      expect(
          await moveHeldShoot(h, holdingRoot: hold, mainRoot: server), isNull);
      expect(
          File(p.join(server, 'Media', 'Shoot', 'Cam A', 'C1.MP4'))
              .lengthSync(),
          30000);
      expect(
          File(p.join(server, 'Media', 'Shoot', 'Cam B', 'C9.MP4'))
              .existsSync(),
          isTrue);
      expect(Directory(p.join(hold, 'Media')).existsSync(), isFalse);
      expect(Directory(hold).existsSync(), isTrue);
    });

    test('never overwrites a different file already on the server', () async {
      final hold = p.join(tmp.path, 'hold');
      final server = p.join(tmp.path, 'server');
      writeFile(p.join(hold, 'S', 'a.mp4'), 1000, 2);
      writeFile(p.join(hold, 'S', 'same.mp4'), 1000, 4);
      writeFile(p.join(server, 'S', 'a.mp4'), 1000, 9);
      File(p.join(hold, 'S', 'same.mp4'))
          .copySync(p.join(server, 'S', 'same.mp4'));
      final h = HeldShoot(code: 'Z', projectName: 'S', since: DateTime.now());
      expect(
          await moveHeldShoot(h, holdingRoot: hold, mainRoot: server), isNull);
      final names = Directory(p.join(server, 'S'))
          .listSync()
          .map((e) => p.basename(e.path))
          .toSet();
      expect(names, {'a.mp4', 'a (held).mp4', 'same.mp4'});
      expect(
        await md5OfFile(p.join(server, 'S', 'a (held).mp4')),
        isNot(await md5OfFile(p.join(server, 'S', 'a.mp4'))),
      );
    });

    test('the held list saves and loads, and rejects bad paths', () {
      final data = p.join(tmp.path, 'data');
      saveHeld(data, [
        HeldShoot(code: 'A1', projectName: 'S', since: DateTime(2026, 12, 13))
      ]);
      expect(loadHeld(data).single.code, 'A1');
      expect(
          HeldShoot.fromJson({'code': 'B', 'projectName': '../x', 'since': ''}),
          isNull);
      saveHeld(data, []);
      expect(heldListFile(data).existsSync(), isFalse);
    });

    test('folderReachable', () {
      expect(folderReachable(tmp.path), isTrue);
      expect(folderReachable(p.join(tmp.path, 'nope')), isFalse);
      expect(folderReachable(''), isFalse);
    });
  });
}
