// Migrate (1.15): move a lot of footage, like Offload's migration.
//
// Copies files or whole folders (keeping every folder inside), using the
// same fast worker as cards. Each file goes to a hidden ".hopper-part" first,
// is read back and compared with the original, and only then gets its real
// name. So any file with its real name at the destination has been checked,
// which is how carrying on after an interruption works: those are kept, and
// the file it was on is copied again from the start.
//
// Move copies and checks everything first, and only then removes the
// originals that were checked.
//
// Also used for "Copy to…" and "Move to…" in Files.
import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'fast_copy.dart';
import 'stay_awake.dart';

class MigrateJob {
  MigrateJob({required this.sources, required this.dest, this.move = false});
  final List<String> sources;
  final String dest;
  final bool move;

  Map<String, dynamic> toJson() =>
      {'sources': sources, 'dest': dest, 'move': move};
  static MigrateJob? fromJson(Object? j) {
    if (j is! Map) return null;
    final s = j['sources'], d = j['dest'];
    if (s is! List || d is! String || d.isEmpty) return null;
    return MigrateJob(
        sources: s.whereType<String>().toList(),
        dest: d,
        move: j['move'] == true);
  }

  /// "Server → LaCie 2 TB"
  String get label {
    final from = sources.length == 1
        ? p.basename(sources.first)
        : '${sources.length} items';
    return '$from → ${p.basename(dest)}';
  }
}

enum MigrateStatus { waiting, copying, checking, done, alreadyThere, failed }

class MigrateFile {
  MigrateFile(this.src, this.rel, this.size);
  final String src;
  final String rel;
  final int size;
  MigrateStatus status = MigrateStatus.waiting;
  String? error;
  String? target;
}

enum MigratePhase {
  planning,
  running,
  waitingForDrive,
  removingOriginals,
  finished
}

class Migration {
  Migration(this.job,
      {required this.onChange, this.smallFile = 64 * 1024 * 1024});
  final MigrateJob job;
  final void Function() onChange;
  final int smallFile;

  MigratePhase phase = MigratePhase.planning;
  final files = <MigrateFile>[];
  int totalBytes = 0;
  int copiedBytes = 0;
  int checkedBytes = 0;
  double speed = 0; // bytes per second, copy + check together
  String currentFile = '';
  String waitingFor = '';
  bool cancelled = false;
  bool paused = false;
  DateTime? started;
  DateTime? finished;
  int originalsRemoved = 0;
  final _tasks = <FastTask>{};
  final _samples = <(DateTime, int)>[];
  double _shown = 0;

  int get problems =>
      files.where((f) => f.status == MigrateStatus.failed).length;
  int get checkedFiles => files
      .where((f) =>
          f.status == MigrateStatus.done ||
          f.status == MigrateStatus.alreadyThere)
      .length;
  bool get running => phase != MigratePhase.finished && !cancelled;

  /// The one bar: copying is the first half of each file, checking the second.
  /// It never goes backwards on screen.
  double get overall {
    final v = totalBytes == 0
        ? (phase == MigratePhase.finished ? 1.0 : 0.0)
        : ((copiedBytes + checkedBytes) / (totalBytes * 2)).clamp(0.0, 1.0);
    if (v > _shown) _shown = v;
    return _shown;
  }

  Duration? get timeLeft {
    if (speed <= 0 || totalBytes == 0) return null;
    final left = totalBytes * 2 - copiedBytes - checkedBytes;
    return Duration(seconds: (left / speed).ceil());
  }

  /// Simple problems before starting. Null if it's fine to go.
  static String? problemWith(MigrateJob job) {
    if (job.sources.isEmpty) return 'Pick what to copy.';
    if (!Directory(job.dest).existsSync()) {
      return 'The place to copy to isn’t there.';
    }
    for (final s in job.sources) {
      if (FileSystemEntity.typeSync(s) == FileSystemEntityType.notFound) {
        return '“${p.basename(s)}” isn’t there any more.';
      }
      if (p.equals(s, job.dest) || p.isWithin(s, job.dest)) {
        return 'You can’t copy a folder into itself.';
      }
      if (p.equals(p.dirname(s), job.dest)) {
        return '“${p.basename(s)}” is already in that folder.';
      }
    }
    return null;
  }

  /// Every file, with its path inside the destination. Hidden files and
  /// Hopper's own part-files are left out.
  void plan() {
    files.clear();
    totalBytes = 0;
    for (final s in job.sources) {
      if (FileSystemEntity.isDirectorySync(s)) {
        final top = p.basename(s);
        for (final e
            in Directory(s).listSync(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final rel = p.relative(e.path, from: s);
          if (p.split(rel).any((part) => part.startsWith('.'))) continue;
          _add(e.path, p.join(top, rel));
        }
      } else if (FileSystemEntity.isFileSync(s)) {
        _add(s, p.basename(s));
      }
    }
  }

  void _add(String path, String rel) {
    final size = File(path).lengthSync();
    files.add(MigrateFile(path, rel, size));
    totalBytes += size;
  }

  void pause() {
    paused = true;
    for (final t in _tasks) {
      t.pause();
    }
    onChange();
  }

  void resume() {
    paused = false;
    for (final t in _tasks) {
      t.resume();
    }
    onChange();
  }

  void cancel() {
    cancelled = true;
    paused = false;
    for (final t in _tasks) {
      t.cancel();
    }
    onChange();
  }

  Future<void> run() async {
    StayAwake.hold();
    try {
      started = DateTime.now();
      if (files.isEmpty) plan();
      phase = MigratePhase.running;
      onChange();
      var i = 0;
      while (i < files.length && !cancelled) {
        await _whilePaused();
        // Small files go up to 4 at a time; big ones on their own.
        final batch = <MigrateFile>[files[i++]];
        if (batch.first.size < smallFile) {
          while (batch.length < 4 &&
              i < files.length &&
              files[i].size < smallFile) {
            batch.add(files[i++]);
          }
        }
        await Future.wait(batch.map(_one));
      }
      if (job.move && !cancelled) await _removeOriginals();
    } finally {
      StayAwake.release();
      finished = DateTime.now();
      phase = MigratePhase.finished;
      onChange();
    }
  }

  Future<void> _whilePaused() async {
    while (paused && !cancelled) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Waits for the drive (or the server) to come back. False if stopped.
  Future<bool> _waitForPlaces(MigrateFile f) async {
    bool there() =>
        File(f.src).existsSync() && Directory(job.dest).existsSync();
    if (there()) return true;
    waitingFor = !Directory(job.dest).existsSync()
        ? p.basename(job.dest)
        : _topOf(f.src);
    phase = MigratePhase.waitingForDrive;
    onChange();
    while (!cancelled && !there()) {
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    phase = MigratePhase.running;
    waitingFor = '';
    onChange();
    return !cancelled;
  }

  String _topOf(String path) {
    for (final s in job.sources) {
      if (p.equals(s, path) || p.isWithin(s, path)) {
        return p.basename(p.dirname(s)).isEmpty ? p.basename(s) : p.basename(s);
      }
    }
    return p.basename(path);
  }

  void _tick({int copied = 0, int checked = 0}) {
    copiedBytes += copied;
    checkedBytes += checked;
    final now = DateTime.now();
    _samples.add((now, copiedBytes + checkedBytes));
    while (_samples.length > 2 &&
        now.difference(_samples.first.$1).inMilliseconds > 5000) {
      _samples.removeAt(0);
    }
    if (_samples.length >= 2) {
      final dt = now.difference(_samples.first.$1).inMilliseconds / 1000;
      if (dt > 0.3) speed = (_samples.last.$2 - _samples.first.$2) / dt;
    }
    onChange();
  }

  Future<WorkerResult> _task(FastTask t, void Function(int) onBytes) async {
    _tasks.add(t);
    if (paused) t.pause();
    try {
      return await t.run(onBytes: onBytes);
    } finally {
      _tasks.remove(t);
    }
  }

  Future<void> _one(MigrateFile f) async {
    if (cancelled) return;
    if (!await _waitForPlaces(f)) return;
    final target = p.join(job.dest, f.rel);
    f.target = target;
    currentFile = p.basename(f.rel);
    // Already there from before (carrying on): keep it.
    final existing = File(target);
    if (existing.existsSync() && existing.lengthSync() == f.size) {
      // For a move, the original is only removed if the two really match.
      if (job.move) {
        f.status = MigrateStatus.checking;
        onChange();
        final a = await _task(FastTask.hash(f.src), (_) {});
        final b = await _task(FastTask.hash(target), (_) {});
        if (cancelled || a.stopped || b.stopped) return;
        if (a.error != null || b.error != null || a.md5 != b.md5) {
          f.status = MigrateStatus.failed;
          f.error =
              'A different file with the same name is already there. The original was kept.';
          _tick(copied: f.size, checked: f.size);
          return;
        }
      }
      f.status = MigrateStatus.alreadyThere;
      _tick(copied: f.size, checked: f.size);
      return;
    }
    var finalTarget = target;
    if (existing.existsSync()) {
      // Never overwrite a different file: keep both.
      var n = 2;
      while (File(finalTarget).existsSync()) {
        finalTarget = p.join(p.dirname(target),
            '${p.basenameWithoutExtension(target)} ($n)${p.extension(target)}');
        n++;
      }
      f.target = finalTarget;
    }
    final temp = p.join(
        p.dirname(finalTarget), '.${p.basename(finalTarget)}.hopper-part');
    var copied = 0, checked = 0;
    void undo() {
      copiedBytes -= copied;
      checkedBytes -= checked;
      copied = 0;
      checked = 0;
      try {
        if (File(temp).existsSync()) File(temp).deleteSync();
      } catch (_) {}
    }

    try {
      Directory(p.dirname(finalTarget)).createSync(recursive: true);
      f.status = MigrateStatus.copying;
      onChange();
      final c = await _task(FastTask.copy(f.src, [temp]), (n) {
        copied += n;
        _tick(copied: n);
      });
      if (cancelled || c.stopped) {
        undo();
        f.status = MigrateStatus.waiting;
        return;
      }
      if (c.error != null) throw FileSystemException(c.error!, f.src);
      if (c.bytes != f.size) {
        throw FileSystemException(
            'Only ${c.bytes} of ${f.size} bytes could be read', f.src);
      }
      f.status = MigrateStatus.checking;
      onChange();
      final h = await _task(FastTask.hash(temp), (n) {
        final add = (checked + n).clamp(0, f.size) - checked;
        checked += add;
        if (add > 0) _tick(checked: add);
      });
      if (cancelled || h.stopped) {
        undo();
        f.status = MigrateStatus.waiting;
        return;
      }
      if (h.error != null) throw FileSystemException(h.error!, temp);
      if (h.md5 != c.md5) {
        throw const FileSystemException('The copy doesn’t match the original');
      }
      File(temp).renameSync(finalTarget);
      try {
        File(finalTarget).setLastModifiedSync(File(f.src).lastModifiedSync());
      } catch (_) {}
      if (f.size > checked) _tick(checked: f.size - checked);
      f.status = MigrateStatus.done;
    } catch (e) {
      final gone =
          !File(f.src).existsSync() || !Directory(job.dest).existsSync();
      undo();
      if (gone && !cancelled) {
        // A drive or the server dropped out: wait for it, then this file again.
        f.status = MigrateStatus.waiting;
        return _one(f);
      }
      f.status = MigrateStatus.failed;
      f.error =
          e is FileSystemException ? (e.osError?.message ?? e.message) : '$e';
      _tick(copied: f.size, checked: f.size); // the bar still reaches the end
    }
    onChange();
  }

  /// Move: remove each original that was copied and checked, then any
  /// folders left empty. Anything with a problem stays where it was.
  Future<void> _removeOriginals() async {
    phase = MigratePhase.removingOriginals;
    onChange();
    for (final f in files) {
      if (f.status != MigrateStatus.done &&
          f.status != MigrateStatus.alreadyThere) {
        continue;
      }
      try {
        File(f.src).deleteSync();
        originalsRemoved++;
      } catch (_) {
        f.error = 'Copied and checked, but the original couldn’t be removed.';
      }
    }
    for (final s in job.sources) {
      if (!FileSystemEntity.isDirectorySync(s)) continue;
      _removeEmpty(Directory(s));
    }
  }

  void _removeEmpty(Directory d) {
    try {
      for (final e in d.listSync(followLinks: false)) {
        if (e is Directory) _removeEmpty(e);
      }
      final left = d.listSync(followLinks: false).where((e) {
        final n = p.basename(e.path);
        return n != '.DS_Store' && n != 'Thumbs.db' && n != 'desktop.ini';
      }).toList();
      if (left.isEmpty) d.deleteSync(recursive: true);
    } catch (_) {}
  }
}
