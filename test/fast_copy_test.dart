import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/models.dart';
import 'package:hopper/services/fast_copy.dart';
import 'package:hopper/services/find.dart';
import 'package:hopper/services/hashing.dart';
import 'package:hopper/services/offload.dart';
import 'package:hopper/services/stay_awake.dart';
import 'package:path/path.dart' as p;

late Directory tmp;

File writeFile(String path, int size, [int seed = 7]) {
  final f = File(path)..createSync(recursive: true);
  final r = Random(seed);
  f.writeAsBytesSync(List.generate(size, (_) => r.nextInt(256)));
  return f;
}

MediaFile media(String path, int size) => MediaFile(
      path: path,
      relativePath: p.basename(path),
      size: size,
      modified: DateTime(2026, 12, 26, 10),
      kind: MediaKind.video,
    );

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('hopper-113-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('background worker copy', () {
    test('copies to two places at once, exact, across many big blocks',
        () async {
      final src = writeFile(
          p.join(tmp.path, 'C0001.MP4'), 21 * 1024 * 1024 + 123); // 3 blocks
      final a = p.join(tmp.path, 'a.part'), b = p.join(tmp.path, 'b.part');
      var reported = 0;
      final r = await FastTask.copy(src.path, [a, b])
          .run(onBytes: (n) => reported += n);
      expect(r.ok, isTrue);
      expect(r.bytes, src.lengthSync());
      expect(reported, src.lengthSync());
      final want = await md5OfFile(src.path);
      expect(r.md5, want);
      expect(await md5OfFile(a), want);
      expect(await md5OfFile(b), want);
    });

    test('hash matches the old way', () async {
      final f = writeFile(p.join(tmp.path, 'x.bin'), 9 * 1024 * 1024);
      expect(await md5InWorker(f.path), await md5OfFile(f.path));
    });

    test('Stop part-way stops it', () async {
      final src = writeFile(p.join(tmp.path, 'big.mp4'), 40 * 1024 * 1024);
      final t = FastTask.copy(src.path, [p.join(tmp.path, 'out.part')]);
      final run = t.run(onBytes: (_) => t.cancel());
      final r = await run.timeout(const Duration(seconds: 10));
      expect(r.stopped || r.bytes == src.lengthSync(), isTrue);
      if (r.stopped) expect(r.bytes, lessThan(src.lengthSync()));
    });

    test('Pause holds it, Resume finishes it', () async {
      final src = writeFile(p.join(tmp.path, 'big.mp4'), 40 * 1024 * 1024);
      final t = FastTask.copy(src.path, [p.join(tmp.path, 'out.part')]);
      t.pause();
      var bytes = 0;
      final run = t.run(onBytes: (n) => bytes += n);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(bytes, lessThan(src.lengthSync()));
      t.resume();
      final r = await run.timeout(const Duration(seconds: 10));
      expect(r.ok, isTrue);
      expect(r.bytes, src.lengthSync());
    });

    test('a missing file is an error, not a hang', () async {
      final r =
          await FastTask.copy(p.join(tmp.path, 'nope'), [p.join(tmp.path, 'o')])
              .run()
              .timeout(const Duration(seconds: 5));
      expect(r.ok, isFalse);
      expect(r.error, isNotNull);
    });
  });

  group('card copy engine', () {
    test(
        'small files copy together, checks happen alongside, one bar only moves forward',
        () async {
      final card = p.join(tmp.path, 'card');
      final jobs = <CopyJob>[
        for (var i = 0; i < 12; i++)
          CopyJob(
            file: media(
                writeFile(p.join(card, 'DSC$i.ARW'), 3 * 1024 * 1024 + i, i)
                    .path,
                3 * 1024 * 1024 + i),
            relativeTarget: 'Photos/DSC$i.ARW',
          ),
        CopyJob(
            file: media(
                writeFile(p.join(card, 'C0001.MP4'), 70 * 1024 * 1024, 99).path,
                70 * 1024 * 1024),
            relativeTarget: 'Video/C0001.MP4'),
      ];
      final main = p.join(tmp.path, 'server'),
          backup = p.join(tmp.path, 'backup');
      var maxAtOnce = 0;
      var checkedWhileCopying = false;
      var lastOverall = 0.0;
      var wentBackwards = false;
      late OffloadRunner r;
      r = OffloadRunner(
        jobs: jobs,
        projectRoots: [main, backup],
        verify: true,
        makeProxies: false,
        onChange: () {
          final copying =
              jobs.where((j) => j.status == FileStatus.copying).length;
          maxAtOnce = max(maxAtOnce, copying);
          if (jobs.any((j) => j.status == FileStatus.done) &&
              jobs.any((j) =>
                  j.status == FileStatus.waiting ||
                  j.status == FileStatus.copying)) {
            checkedWhileCopying = true;
          }
          if (r.overall + 1e-9 < lastOverall) wentBackwards = true;
          lastOverall = r.overall;
        },
      );
      await r.run().timeout(const Duration(seconds: 60));
      for (final j in jobs) {
        expect(j.status, FileStatus.done, reason: j.relativeTarget);
        final want = await md5OfFile(j.file.path);
        expect(await md5OfFile(p.join(main, j.relativeTarget)), want);
        expect(await md5OfFile(p.join(backup, j.relativeTarget)), want);
      }
      expect(maxAtOnce, greaterThan(1),
          reason: 'small files should copy a few at a time');
      expect(maxAtOnce, lessThanOrEqualTo(4));
      expect(checkedWhileCopying, isTrue,
          reason: 'checks should start before copying ends');
      expect(wentBackwards, isFalse,
          reason: 'the one bar never goes backwards');
      expect(r.overall, closeTo(1, 1e-9));
      final leftovers = Directory(main)
          .listSync(recursive: true)
          .where((e) => e.path.endsWith('.hopper-part'));
      expect(leftovers, isEmpty);
    });

    test('big files go one at a time', () async {
      final card = p.join(tmp.path, 'card');
      final jobs = [
        for (var i = 0; i < 3; i++)
          CopyJob(
              file: media(
                  writeFile(p.join(card, 'C$i.MP4'), 66 * 1024 * 1024, i).path,
                  66 * 1024 * 1024),
              relativeTarget: 'C$i.MP4'),
      ];
      var maxAtOnce = 0;
      final r = OffloadRunner(
        jobs: jobs,
        projectRoots: [p.join(tmp.path, 'server')],
        verify: true,
        makeProxies: false,
        onChange: () => maxAtOnce = max(maxAtOnce,
            jobs.where((j) => j.status == FileStatus.copying).length),
      );
      await r.run().timeout(const Duration(seconds: 60));
      expect(jobs.every((j) => j.status == FileStatus.done), isTrue);
      expect(maxAtOnce, 1);
    });

    test('a changed copy is caught by the check', () async {
      final card = p.join(tmp.path, 'card');
      final f = writeFile(p.join(card, 'C0001.MP4'), 2 * 1024 * 1024);
      final job = CopyJob(
          file: media(f.path, f.lengthSync()), relativeTarget: 'C0001.MP4');
      final main = p.join(tmp.path, 'server');
      late OffloadRunner r;
      r = OffloadRunner(
        jobs: [job],
        projectRoots: [main],
        verify: true,
        makeProxies: false,
        onChange: () {
          // Corrupt the copy the moment it lands, before it's checked.
          if (job.status == FileStatus.copied) {
            final out = File(p.join(main, 'C0001.MP4'));
            if (out.existsSync()) {
              out.writeAsBytesSync(List.filled(out.lengthSync(), 0));
            }
          }
        },
      );
      await r.run().timeout(const Duration(seconds: 30));
      expect(job.status, FileStatus.failed);
      expect(job.error, contains('does not match'));
    });
  });

  group('take it home', () {
    test('copies and checks, the bar ends at 100%', () async {
      final shoot = p.join(tmp.path, 'server', 'shoot');
      final files = [
        for (var i = 0; i < 5; i++)
          (() {
            final f = writeFile(p.join(shoot, 'Cam A', 'C$i.MP4'),
                (i + 1) * 3 * 1024 * 1024, i);
            return TakeFile(f.path, p.join('01 Footage', 'Cam A', 'C$i.MP4'),
                f.lengthSync(), 'Cam A');
          })(),
      ];
      final prog = TakeProgress();
      final problem = await copyTakeHome(
        files: files,
        destRoot: p.join(tmp.path, 'ssd'),
        folder: 'Home copy',
        progress: prog,
        onChange: () {},
        cancelled: () => false,
      ).timeout(const Duration(seconds: 60));
      expect(problem, isNull);
      expect(prog.fraction, closeTo(1, 1e-9));
      for (final f in files) {
        expect(await md5OfFile(p.join(tmp.path, 'ssd', 'Home copy', f.target)),
            await md5OfFile(f.source));
      }
    });
  });

  test('stay awake counts holds', () async {
    expect(StayAwake.on, isFalse);
    await StayAwake.hold();
    await StayAwake.hold();
    expect(StayAwake.on, isTrue);
    await StayAwake.release();
    expect(StayAwake.on, isTrue);
    await StayAwake.release();
    expect(StayAwake.on, isFalse);
    await StayAwake.release(); // extra release is harmless
    expect(StayAwake.on, isFalse);
  });
}
