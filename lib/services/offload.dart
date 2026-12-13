import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../models.dart';
import 'hashing.dart';
import 'system.dart';


const _chunk = 4 * 1024 * 1024;

/// Copies to every destination at once while hashing, then reads each copy
/// back and compares the hash. Writes to a hidden ".part" file first so a
/// half-copied file never looks finished.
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

  /// Waits (up to [cardWaitLimit]) for a card that was taken out to come back.
  Future<bool> _waitForCard(CopyJob job) async {
    final vol = volumeOf(job.file.path);
    if (_gaveUpOn.contains(vol)) return false;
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

  double get overall {
    if (totalBytes == 0) return 1;
    if (!verify) return bytesDone / totalBytes;
    return (bytesDone + checkBytesDone) / (totalBytes * 2);
  }

  Duration? get timeLeft {
    if (speed <= 1) return null;
    final remaining = (totalBytes - bytesDone) + (verify ? totalBytes - checkBytesDone : 0);
    return Duration(seconds: (remaining / speed).round());
  }

  void pause() {
    if (paused) return;
    paused = true;
    _resume = Completer<void>();
    onChange();
  }

  void resume() {
    paused = false;
    _resume?.complete();
    _resume = null;
    onChange();
  }

  void cancel() {
    cancelled = true;
    if (paused) resume();
    _proxyProcess?.kill();
    onChange();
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
    // Files already copied before (carrying on after a restart) count as done
    // for the copy bar; the checking step still reads them.
    for (final j in jobs) {
      if (j.status == FileStatus.copied) bytesDone += j.size;
    }
    // Copy, then check. Loops again if more cards were added meanwhile.
    while (!cancelled && jobs.any((j) => j.status == FileStatus.waiting || j.status == FileStatus.copied)) {
      // 1. Copy
      phase = OffloadPhase.copying;
      onChange();
      for (var i = 0; i < jobs.length; i++) {
        final job = jobs[i];
        if (cancelled) break;
        if (job.status != FileStatus.waiting) continue;
        await _waitIfPaused();
        if (cancelled) break;
        await _copy(job);
      }

      // 2. Check
      if (verify && !cancelled) {
        phase = OffloadPhase.checking;
        _samples.clear();
        onChange();
        for (var i = 0; i < jobs.length; i++) {
          final job = jobs[i];
          if (cancelled) break;
          if (job.status != FileStatus.copied) continue;
          await _waitIfPaused();
          await _check(job);
        }
      } else {
        for (final j in jobs) {
          if (j.status == FileStatus.copied) j.status = FileStatus.done;
        }
      }
    }

    // 3. Proxies (optional, needs FFmpeg)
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

    // Anything not started when cancelled stays "waiting"; mark it skipped-by-cancel.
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
    final outs = <RandomAccessFile>[];
    RandomAccessFile? src;
    var copiedForJob = 0;
    try {
      for (final t in targets) {
        final dir = Directory(p.dirname(t));
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final tmp = p.join(p.dirname(t), '.${p.basename(t)}.hopper-part');
        temps.add(tmp);
        outs.add(await File(tmp).open(mode: FileMode.write));
      }
      src = await File(job.file.path).open();
      final sink = DigestSink();
      final hasher = md5.startChunkedConversion(sink);
      while (true) {
        if (cancelled) throw const _Cancelled();
        await _waitIfPaused();
        final Uint8List bytes = await src.read(_chunk);
        if (bytes.isEmpty) break;
        hasher.add(bytes);
        for (final o in outs) {
          await o.writeFrom(bytes);
        }
        copiedForJob += bytes.length;
        job.progress = job.size == 0 ? 1 : copiedForJob / job.size;
        _tick(bytes.length);
      }
      hasher.close();
      for (final o in outs) {
        await o.flush();
        await o.close();
      }
      outs.clear();
      await src.close();
      src = null;
      if (copiedForJob != job.size) {
        throw FileSystemException('The card gave ${formatBytes(copiedForJob)} of ${formatBytes(job.size)}. Was it unplugged?');
      }
      for (var i = 0; i < targets.length; i++) {
        final finalFile = File(targets[i]);
        if (finalFile.existsSync()) {
          // Backup already had an identical-size file: keep it, drop the new copy.
          File(temps[i]).deleteSync();
        } else {
          File(temps[i]).renameSync(targets[i]);
        }
        try {
          finalFile.setLastModifiedSync(job.file.modified);
        } catch (_) {}
      }
      job.checksum = sink.value.toString();
      job.status = FileStatus.copied;
      job.progress = 1;
    } on _Cancelled {
      job.status = FileStatus.waiting;
      job.progress = 0;
      bytesDone -= copiedForJob;
      await _cleanup(src, outs, temps);
    } catch (e) {
      await _cleanup(src, outs, temps);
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
    try {
      // Already on the server from a copy that didn't finish: read the card
      // to know what the file should be.
      if (job.checksum == null) {
        try {
          job.checksum = await md5OfFile(job.file.path, cancelled: () => cancelled);
        } on FileSystemException {
          if (cancelled || File(job.file.path).existsSync()) rethrow;
          // Card taken out while reading it: wait for it, then check again.
          job.status = FileStatus.copied;
          if (await _waitForCard(job)) return await _check(job);
          throw Exception('The card was taken out before this file was checked.');
        }
      }
      for (var i = 0; i < projectRoots.length; i++) {
        final path = p.join(projectRoots[i], job.relativeTarget);
        final sink = DigestSink();
        final hasher = md5.startChunkedConversion(sink);
        final f = await File(path).open();
        try {
          while (true) {
            if (cancelled) return;
            final bytes = await f.read(_chunk);
            if (bytes.isEmpty) break;
            hasher.add(bytes);
            // Progress: each destination counts for a share of the file.
            _tick((bytes.length / projectRoots.length).round(), checking: true);
          }
        } finally {
          await f.close();
        }
        hasher.close();
        if (sink.value.toString() != job.checksum) {
          throw Exception('The copy on ${i == 0 ? 'the main drive' : 'the backup drive'} does not match the card.');
        }
      }
      job.status = FileStatus.done;
    } on CopyStopped {
      job.status = FileStatus.copied; // stopped part-way: not checked
    } catch (e) {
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
