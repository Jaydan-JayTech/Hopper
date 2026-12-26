import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';
import 'fast_copy.dart';
import 'hashing.dart';
import 'stay_awake.dart';
import 'system.dart';

/// Files smaller than this are "small" (photos, audio, sidecars) and copy a
/// few at a time; bigger ones copy one at a time.
const _smallFile = 64 * 1024 * 1024;
const _maxSmallAtOnce = 4;

/// Copies to every destination at once while working out the MD5, then reads
/// each copy back and compares it. Writes to a hidden ".part" file first so a
/// half-copied file never looks finished.
///
/// 1.13: the reading, writing and checking happen in background workers with
/// big blocks, so the screen can't slow a copy down. Checking runs alongside
/// copying (a file is checked while the next ones copy), small files copy a
/// few at a time, and the computer is kept awake until it's all done.
class OffloadRunner {
  OffloadRunner({
    required this.jobs,
    required this.projectRoots,
    required this.verify,
    required this.makeProxies,
    required this.onChange,
    this.cardWait = const Duration(minutes: 10),
    this.cardPoll = const Duration(seconds: 2),
  });

  final List<CopyJob> jobs;
  final List<String> projectRoots; // [main, backup?]
  final bool verify;
  final bool makeProxies;
  final void Function() onChange;

  OffloadPhase phase = OffloadPhase.copying;
  int bytesDone = 0; // bytes copied (per source byte)
  int checkBytesDone = 0;
  int get totalBytes => jobs.where((j) => j.status != FileStatus.skipped).fold(0, (a, j) => a + j.size);

  /// Room mode: a card put in while copying joins the end of the queue.
  void addJobs(List<CopyJob> more) {
    jobs.addAll(more);
    onChange();
  }

  /// "Not this shoot": drop jobs that haven't started yet.
  void removeWaiting(bool Function(CopyJob) test) {
    jobs.removeWhere((j) => j.status == FileStatus.waiting && test(j));
    onChange();
  }
  double speed = 0; // bytes per second
  bool paused = false;
  bool cancelled = false;
  int proxiesDone = 0;
  int proxiesTotal = 0;
  String? currentFile;
  final DateTime started = DateTime.now();

  /// How long Hopper waits for a card that was taken out mid-copy, and how
  /// often it looks for it.
  final Duration cardWait;
  final Duration cardPoll;

  /// Set while waiting for a card that was taken out: when it went, and a
  /// file from it (so the screen can say which card).
  DateTime? cardOutSince;
  String? cardOutPath;
  bool _stopWaiting = false;
  final Set<String> _gaveUpOn = {};

  /// "Finish without it": stop waiting for the card that was taken out.
  void finishWithoutCard() {
    _stopWaiting = true;
    onChange();
  }

  /// The card (volume) a file lives on: /Volumes/NAME on a Mac, E:\ on Windows.
  static String volumeOf(String path) {
    final parts = p.split(path);
    if (parts.length >= 3 && parts[0] == '/' && parts[1] == 'Volumes') return p.joinAll(parts.take(3));
    if (RegExp(r'^[A-Za-z]:').hasMatch(path)) return '${path.substring(0, 2)}\\';
    return p.dirname(path);
  }

  final Map<String, Future<bool>> _waiting = {};

  /// Waits (up to [cardWait]) for a card that was taken out to come back.
  /// Files from the same card that were copying at the same time share one wait.
  Future<bool> _waitForCard(CopyJob job) {
    final vol = volumeOf(job.file.path);
    if (_gaveUpOn.contains(vol)) return Future.value(false);
    // (A block body: returning the removed Future here would make it wait on itself.)
    return _waiting[vol] ??= _waitForCardOnce(job, vol).whenComplete(() {
      _waiting.remove(vol);
    });
  }

  Future<bool> _waitForCardOnce(CopyJob job, String vol) async {
    cardOutSince = DateTime.now();
    cardOutPath = job.file.path;
    _stopWaiting = false;
    onChange();
    var back = false;
    while (!cancelled && !_stopWaiting && DateTime.now().difference(cardOutSince!) < cardWait) {
      await Future<void>.delayed(cardPoll);
      if (File(job.file.path).existsSync()) {
        await Future<void>.delayed(cardPoll ~/ 2); // let it finish mounting
        back = true;
        break;
      }
    }
    if (!back) _gaveUpOn.add(vol);
    cardOutSince = null;
    cardOutPath = null;
    onChange();
    return back;
  }

  Completer<void>? _resume;
  Process? _proxyProcess;
  final _samples = <(DateTime, int)>[];
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  int get filesToCopy => jobs.where((j) => j.sidecarOf == null && j.status != FileStatus.skipped).length;
  int get filesFinished => jobs
      .where((j) => j.sidecarOf == null && (j.status == FileStatus.copied || j.status == FileStatus.done || j.status == FileStatus.failed || j.status == FileStatus.verifying))
      .length;

  /// The one bar, 0 to 1. It never goes backwards on screen: if a card is
  /// pulled out and a file starts again, the bar waits until it's caught up.
  double get overall {
    final v = totalBytes == 0
        ? 1.0
        : (!verify ? bytesDone / totalBytes : (bytesDone + checkBytesDone) / (totalBytes * 2)).clamp(0.0, 1.0);
    if (v > _shown) _shown = v;
    return _shown;
  }

  double _shown = 0;

  Duration? get timeLeft {
    if (speed <= 1) return null;
    final remaining = (totalBytes - bytesDone) + (verify ? totalBytes - checkBytesDone : 0);
    return Duration(seconds: (remaining / speed).round());
  }

  /// Workers running right now (so pause / stop reach them straight away).
  final Set<FastTask> _tasks = {};

  void pause() {
    if (paused) return;
    paused = true;
    _resume = Completer<void>();
    for (final t in _tasks) {
      t.pause();
    }
    onChange();
  }

  void resume() {
    paused = false;
    _resume?.complete();
    _resume = null;
    for (final t in _tasks) {
      t.resume();
    }
    onChange();
  }

  void cancel() {
    cancelled = true;
    if (paused) resume();
    for (final t in _tasks) {
      t.cancel();
    }
    _proxyProcess?.kill();
    onChange();
  }

  Future<WorkerResult> _runTask(FastTask t, void Function(int) onBytes) async {
    _tasks.add(t);
    if (paused) t.pause();
    if (cancelled) t.cancel();
    try {
      return await t.run(onBytes: onBytes);
    } finally {
      _tasks.remove(t);
    }
  }

  Future<void> _waitIfPaused() async {
    final r = _resume;
    if (r != null) await r.future;
  }

  void _tick(int addBytes, {bool checking = false}) {
    if (checking) {
      checkBytesDone += addBytes;
    } else {
      bytesDone += addBytes;
    }
    final now = DateTime.now();
    final total = bytesDone + checkBytesDone;
    _samples.add((now, total));
    while (_samples.length > 2 && now.difference(_samples.first.$1).inMilliseconds > 5000) {
      _samples.removeAt(0);
    }
    if (_samples.length >= 2) {
      final dt = now.difference(_samples.first.$1).inMilliseconds / 1000;
      if (dt > 0.3) speed = (total - _samples.first.$2) / dt;
    }
    if (now.difference(_lastNotify).inMilliseconds > 120) {
      _lastNotify = now;
      onChange();
    }
  }

  Future<void> run() async {
    await StayAwake.hold();
    try {
      await _run();
    } finally {
      await StayAwake.release();
    }
  }

  final Set<CopyJob> _active = {};
  final Set<CopyJob> _checkingNow = {};
  bool _copyLoopDone = false;

  bool _canStart(CopyJob job) {
    if (_active.isEmpty) return true;
    if (job.size >= _smallFile) return false;
    return _active.length < _maxSmallAtOnce && _active.every((j) => j.size < _smallFile);
  }

  CopyJob? _nextWaiting() {
    for (final j in jobs) {
      if (j.status == FileStatus.waiting && !_active.contains(j)) return j;
    }
    return null;
  }

  Future<void> _copyLoop() async {
    final running = <Future<void>>[];
    while (!cancelled) {
      await _waitIfPaused();
      if (cancelled) break;
      final next = _nextWaiting();
      if (next == null || !_canStart(next)) {
        if (running.isEmpty) break;
        await Future.any(running);
        continue;
      }
      _active.add(next);
      late final Future<void> f;
      f = _copy(next).whenComplete(() {
        _active.remove(next);
        running.remove(f);
        if (!verify && next.status == FileStatus.copied) next.status = FileStatus.done;
      });
      running.add(f);
    }
    await Future.wait(running.toList());
  }

  CopyJob? _nextToCheck() {
    for (final j in jobs) {
      if (j.status == FileStatus.copied && !_checkingNow.contains(j)) return j;
    }
    return null;
  }

  /// Checks files as soon as they're copied, while the next ones copy.
  Future<void> _checkLoop() async {
    while (!cancelled) {
      final next = _nextToCheck();
      if (next == null) {
        if (_copyLoopDone) break;
        await Future<void>.delayed(const Duration(milliseconds: 60));
        continue;
      }
      await _waitIfPaused();
      if (cancelled) break;
      _checkingNow.add(next);
      try {
        await _check(next);
      } finally {
        _checkingNow.remove(next);
      }
      if (_copyLoopDone && phase == OffloadPhase.copying) {
        phase = OffloadPhase.checking;
        onChange();
      }
    }
  }

  Future<void> _run() async {
    // Files already copied before (carrying on after a restart) count as done
    // for the copy bar; the checking step still reads them.
    for (final j in jobs) {
      if (j.status == FileStatus.copied) bytesDone += j.size;
    }
    // Copy and check side by side. Loops again if more cards were added at the
    // very end.
    while (!cancelled && jobs.any((j) => j.status == FileStatus.waiting || j.status == FileStatus.copied)) {
      phase = OffloadPhase.copying;
      _copyLoopDone = false;
      onChange();
      if (verify) {
        await Future.wait([
          _copyLoop().whenComplete(() {
            _copyLoopDone = true;
            if (!cancelled && jobs.any((j) => j.status == FileStatus.copied || _checkingNow.contains(j))) {
              phase = OffloadPhase.checking;
              onChange();
            }
          }),
          _checkLoop(),
        ]);
      } else {
        await _copyLoop();
        _copyLoopDone = true;
        for (final j in jobs) {
          if (j.status == FileStatus.copied) j.status = FileStatus.done;
        }
      }
    }

    // Proxies (optional, needs FFmpeg), after everything is copied and checked.
    if (makeProxies && !cancelled) {
      await SystemTools.findFfmpeg();
      final ffmpeg = SystemTools.ffmpeg;
      final videos = jobs.where((j) => j.status == FileStatus.done && j.file.kind == MediaKind.video).toList();
      if (ffmpeg != null && videos.isNotEmpty) {
        phase = OffloadPhase.proxies;
        proxiesTotal = videos.length;
        onChange();
        for (final j in videos) {
          if (cancelled) break;
          await _proxy(ffmpeg, j);
          proxiesDone++;
          onChange();
        }
      }
    }

    phase = OffloadPhase.finished;
    currentFile = null;
    onChange();
  }

  Future<void> _copy(CopyJob job) async {
    job.status = FileStatus.copying;
    currentFile = job.file.name;
    onChange();
    final targets = projectRoots.map((r) => p.join(r, job.relativeTarget)).toList();
    final temps = <String>[];
    var copiedForJob = 0;
    try {
      for (final t in targets) {
        final dir = Directory(p.dirname(t));
        if (!dir.existsSync()) dir.createSync(recursive: true);
        temps.add(p.join(p.dirname(t), '.${p.basename(t)}.hopper-part'));
      }
      final r = await _runTask(FastTask.copy(job.file.path, temps), (n) {
        copiedForJob += n;
        job.progress = job.size == 0 ? 1 : copiedForJob / job.size;
        _tick(n);
      });
      if (r.stopped || cancelled) throw const _Cancelled();
      if (r.error != null) throw FileSystemException(r.error!, job.file.path);
      if (r.bytes != job.size) {
        throw FileSystemException('The card gave ${formatBytes(r.bytes)} of ${formatBytes(job.size)}. Was it unplugged?');
      }
      for (var i = 0; i < targets.length; i++) {
        final finalFile = File(targets[i]);
        if (finalFile.existsSync()) {
          // Already had an identical-size file (carrying on): keep it, drop the new copy.
          File(temps[i]).deleteSync();
        } else {
          File(temps[i]).renameSync(targets[i]);
        }
        try {
          finalFile.setLastModifiedSync(job.file.modified);
        } catch (_) {}
      }
      job.checksum = r.md5;
      job.status = FileStatus.copied;
      job.progress = 1;
    } on _Cancelled {
      job.status = FileStatus.waiting;
      job.progress = 0;
      bytesDone -= copiedForJob;
      await _cleanup(null, const [], temps);
    } catch (e) {
      await _cleanup(null, const [], temps);
      if (!cancelled && !File(job.file.path).existsSync()) {
        // The card was taken out. Wait for it, then copy this file again from the start.
        bytesDone -= copiedForJob;
        job.progress = 0;
        job.status = FileStatus.waiting;
        if (await _waitForCard(job)) return _copy(job);
        job.status = FileStatus.failed;
        job.error = 'The card was taken out before this file was copied.';
        bytesDone += job.size;
      } else {
        job.status = FileStatus.failed;
        job.error = e is FileSystemException ? (e.osError?.message ?? e.message) : e.toString();
        bytesDone += job.size - copiedForJob; // keep the bar honest
      }
    }
    onChange();
  }

  Future<void> _cleanup(RandomAccessFile? src, List<RandomAccessFile> outs, List<String> temps) async {
    try {
      await src?.close();
    } catch (_) {}
    for (final o in outs) {
      try {
        await o.close();
      } catch (_) {}
    }
    for (final t in temps) {
      try {
        final f = File(t);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _check(CopyJob job) async {
    job.status = FileStatus.verifying;
    currentFile = job.file.name;
    onChange();
    var counted = 0;
    try {
      // Already on the server from a copy that didn't finish: read the card
      // to know what the file should be.
      if (job.checksum == null) {
        final r = await _runTask(FastTask.hash(job.file.path), (_) {});
        if (r.stopped || cancelled) throw const CopyStopped();
        if (r.error != null) {
          if (File(job.file.path).existsSync()) throw Exception(r.error);
          // Card taken out while reading it: wait for it, then check again.
          job.status = FileStatus.copied;
          if (await _waitForCard(job)) return await _check(job);
          throw Exception('The card was taken out before this file was checked.');
        }
        job.checksum = r.md5;
      }
      // Read every copy back at the same time. Each one counts for a share of the file.
      // Whole bytes only (no rounding up), so the count never passes the
      // file's size and the bar never has to step back.
      final share = projectRoots.length;
      var raw = 0;
      final results = await Future.wait([
        for (final root in projectRoots)
          _runTask(FastTask.hash(p.join(root, job.relativeTarget)), (n) {
            raw += n;
            final now = (raw ~/ share).clamp(0, job.size);
            final add = now - counted;
            counted = now;
            if (add > 0) _tick(add, checking: true);
          }),
      ]);
      if (cancelled || results.any((r) => r.stopped)) throw const CopyStopped();
      for (var i = 0; i < results.length; i++) {
        final r = results[i];
        final where = i == 0 ? 'the main drive' : 'the backup drive';
        if (r.error != null) throw Exception('Couldn’t read the copy on $where: ${r.error}');
        if (r.md5 != job.checksum) throw Exception('The copy on $where does not match the card.');
      }
      // Fill in the last few bytes so the bar is exact.
      if (job.size > counted) _tick(job.size - counted, checking: true);
      job.status = FileStatus.done;
    } on CopyStopped {
      checkBytesDone -= counted;
      job.status = FileStatus.copied; // stopped part-way: not checked
    } catch (e) {
      if (job.size > counted) _tick(job.size - counted, checking: true);
      job.status = FileStatus.failed;
      job.error = e.toString().replaceFirst('Exception: ', '');
    }
    onChange();
  }

  Future<void> _proxy(String ffmpeg, CopyJob job) async {
    final src = p.join(projectRoots.first, job.relativeTarget);
    final dir = p.join(p.dirname(src), 'Proxies');
    final out = p.join(dir, '${p.basenameWithoutExtension(src)}_proxy.mp4');
    if (File(out).existsSync()) return;
    currentFile = job.file.name;
    onChange();
    try {
      Directory(dir).createSync(recursive: true);
      _proxyProcess = await Process.start(ffmpeg, [
        '-hide_banner', '-loglevel', 'error', '-y', '-i', src,
        '-vf', 'scale=-2:540', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '26',
        '-c:a', 'aac', '-b:a', '128k', out,
      ]);
      final code = await _proxyProcess!.exitCode;
      if (code != 0 && File(out).existsSync()) File(out).deleteSync();
    } catch (_) {
    } finally {
      _proxyProcess = null;
    }
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
