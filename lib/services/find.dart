import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../models.dart';
import 'library.dart';
import 'scanner.dart';

/// One file in a found shoot, for the "find my footage" grid.
class FoundFile {
  FoundFile(this.path, this.kind, this.camera, this.size);
  final String path;
  final MediaKind kind;
  final String camera; // "Cam A - Sony FX30", or '' if loose
  final int size;
  String get name => p.basename(path);
}

/// How long students can find a shoot by its code.
const findDays = 30;

/// Looks for a shoot with this code in the footage folder (then the backup).
/// Only shoots from the last [findDays] days count.
Future<Shoot?> findShootByCode(String code, List<String> roots) async {
  final cutoff = DateTime.now().subtract(const Duration(days: findDays));
  final today = DateTime.now();
  for (final root in roots) {
    if (root.isEmpty) continue;
    final all = await findShoots(root, const []);
    for (final s in all) {
      if (s.code == code && !s.date.isBefore(DateTime(cutoff.year, cutoff.month, cutoff.day)) && !s.date.isAfter(today)) {
        return s;
      }
    }
  }
  return null;
}

/// Lists the media files in a shoot (skips Hopper's reports and hidden files).
Future<List<FoundFile>> listShootFiles(Shoot s) async {
  final out = <FoundFile>[];
  try {
    await for (final e in Directory(s.path).list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: s.path);
      final parts = p.split(rel);
      if (parts.first.startsWith('_') || p.basename(e.path).startsWith('.')) continue;
      final k = kindOf(e.path);
      if (k == null || k == MediaKind.sidecar) continue;
      var size = 0;
      try {
        size = await e.length();
      } catch (_) {}
      out.add(FoundFile(e.path, k, cameraOf(parts), size));
    }
  } catch (_) {}
  out.sort((a, b) {
    final c = a.camera.compareTo(b.camera);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return out;
}

// =====================================================================
// Take it to my computer: server → this computer / SSD, every file checked
// =====================================================================

/// Somewhere to take footage to: this computer, a drive, or a chosen folder.
class TakePlace {
  TakePlace(this.name, this.sub, this.path, this.free, this.total, this.volumePath);
  final String name;
  final String sub;
  final String path;
  final int? free;
  final int? total;
  final String? volumePath; // set for removable drives (can be ejected)
  bool fits(int bytes) => free == null || free! > bytes + 200 * 1024 * 1024;
  double get used => (total == null || free == null || total == 0) ? 0 : (1 - free! / total!).clamp(0.0, 1.0).toDouble();
}

/// One file to take home.
class TakeFile {
  TakeFile(this.source, this.target, this.size, this.camera);
  final String source;
  final String target; // relative to the destination shoot folder
  final int size;
  final String camera; // '' = loose files
  bool problem = false;
  String get name => p.basename(source);
}

const _typeTop = {'video', 'photos', 'audio', '01 footage', '02 audio', '03 photos'};

/// Lists everything in the shoot (not Hopper's reports) and works out where
/// each file goes. With [editorFolders] it's laid out for editing:
/// 01 Footage / 02 Audio / 03 Photos, each with the camera folders inside.
Future<List<TakeFile>> planTakeHome(Shoot s, {required bool editorFolders}) async {
  final out = <TakeFile>[];
  try {
    await for (final e in Directory(s.path).list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: s.path);
      final parts = p.split(rel);
      if (parts.first.startsWith('_') || p.basename(e.path).startsWith('.')) continue;
      if (p.basename(e.path).endsWith('.part')) continue;
      var size = 0;
      try {
        size = await e.length();
      } catch (_) {}
      final cam = cameraOf(parts);
      var target = rel;
      if (editorFolders) {
        final kind = kindOf(e.path);
        final top = switch (kind) {
          MediaKind.audio => '02 Audio',
          MediaKind.raw || MediaKind.jpeg => '03 Photos',
          _ => '01 Footage',
        };
        // What's left after the type folder and camera folder.
        final skip = parts.length > 2 && _typeTop.contains(parts.first.toLowerCase()) ? 2 : (cam.isEmpty ? 0 : 1);
        final rest = parts.sublist(skip);
        target = p.joinAll([top, if (cam.isNotEmpty) cam, ...rest]);
      }
      out.add(TakeFile(e.path, target, size, cam));
    }
  } catch (_) {}
  out.sort((a, b) => a.target.compareTo(b.target));
  return out;
}

/// The folder name on the student's drive.
String takeHomeFolderName(Shoot s, {required bool editorFolders}) =>
    editorFolders ? '${safeFolder(s.title.isEmpty ? s.code : s.title)} (${s.code})' : s.name;

String safeFolder(String n) => n.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').trim();

class _Sink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

Future<String> _md5(String path, void Function(int) onBytes, bool Function() cancelled) async {
  final sink = _Sink();
  final hasher = md5.startChunkedConversion(sink);
  final f = await File(path).open();
  try {
    while (true) {
      if (cancelled()) throw const _Stopped();
      final bytes = await f.read(4 * 1024 * 1024);
      if (bytes.isEmpty) break;
      hasher.add(bytes);
      onBytes(bytes.length);
    }
  } finally {
    await f.close();
  }
  hasher.close();
  return sink.value.toString();
}

class _Stopped implements Exception {
  const _Stopped();
}

/// Progress for the take-home screen.
class TakeProgress {
  int done = 0; // bytes copied + bytes checked
  int total = 0; // 3 × size: copy, then check both sides
  String camera = '';
  String phase = 'copying'; // copying · checking
  final Map<String, String> cameraState = {}; // camera -> waiting/copying/checked/problem
  final Map<String, int> cameraBytes = {}; // camera -> total bytes
  final Map<String, int> cameraDone = {}; // camera -> bytes finished (copied + checked)
  List<TakeFile> files = [];
  int current = 0; // index of the file being worked on
  int filesDone = 0;
  int copiedBytes = 0; // real bytes written to the drive
  int sizeTotal = 0;
  DateTime started = DateTime.now();

  double get fraction => total == 0 ? 0 : (done / total).clamp(0.0, 1.0).toDouble();

  double camFraction(String cam) {
    final t = cameraBytes[cam] ?? 0;
    return t == 0 ? 1 : ((cameraDone[cam] ?? 0) / t).clamp(0.0, 1.0).toDouble();
  }

  /// Bytes per second actually written.
  double get speed {
    final s = DateTime.now().difference(started).inMilliseconds / 1000;
    return s <= 0.5 ? 0 : copiedBytes / s;
  }

  Duration? get timeLeft {
    final s = DateTime.now().difference(started).inMilliseconds / 1000;
    final f = fraction;
    if (s < 3 || f <= 0.01) return null;
    return Duration(seconds: (s / f * (1 - f)).round());
  }

  /// "waiting", "copying", "checking", "done" or "problem" for file [i].
  String fileState(int i) {
    if (i < current) return files[i].problem ? 'problem' : 'done';
    if (i == current && filesDone < files.length) return phase;
    if (i == current && filesDone == files.length) return files[i].problem ? 'problem' : 'done';
    return 'waiting';
  }
}

/// Copies [files] into [destRoot]/[folder] and checks every one with MD5.
/// Copies, never moves. A file already there at the same size isn't copied
/// again (so a pulled-out drive carries on), but it is still checked.
/// Returns null when every file matches, or a short problem message.
Future<String?> copyTakeHome({
  required List<TakeFile> files,
  required String destRoot,
  required String folder,
  required TakeProgress progress,
  required void Function() onChange,
  required bool Function() cancelled,
  List<String> emptyFolders = const [],
}) async {
  final base = p.join(destRoot, folder);
  final total = files.fold<int>(0, (a, f) => a + f.size);
  progress
    ..total = total * 3
    ..done = 0
    ..files = files
    ..current = 0
    ..filesDone = 0
    ..copiedBytes = 0
    ..sizeTotal = total
    ..started = DateTime.now();
  for (final f in files) {
    progress.cameraState[f.camera] = 'waiting';
    progress.cameraBytes[f.camera] = (progress.cameraBytes[f.camera] ?? 0) + f.size * 3;
  }
  var camKey = '';
  var last = DateTime.now();
  void tick(int n) {
    progress.done += n;
    progress.cameraDone[camKey] = (progress.cameraDone[camKey] ?? 0) + n;
    final now = DateTime.now();
    if (now.difference(last).inMilliseconds > 150) {
      last = now;
      onChange();
    }
  }

  final problems = <String>[];
  try {
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      if (cancelled()) return 'Stopped';
      camKey = f.camera;
      progress
        ..current = i
        ..camera = f.camera
        ..phase = 'copying';
      progress.cameraState[f.camera] = 'copying';
      onChange();
      final target = File(p.join(base, f.target));
      var ok = false;
      for (var attempt = 0; attempt < 2 && !ok; attempt++) {
        final have = await target.exists() ? await target.length() : -1;
        if (have != f.size || attempt > 0) {
          await target.parent.create(recursive: true);
          final part = File('${target.path}.part');
          final out = part.openWrite();
          try {
            await for (final chunk in File(f.source).openRead()) {
              if (cancelled()) throw const _Stopped();
              out.add(chunk);
              progress.copiedBytes += chunk.length;
              tick(chunk.length);
            }
          } finally {
            await out.close();
          }
          if (await target.exists()) await target.delete();
          await part.rename(target.path);
        } else {
          tick(f.size); // already there from last time
        }
        progress.phase = 'checking';
        final a = await _md5(f.source, tick, cancelled);
        final b = await _md5(target.path, tick, cancelled);
        ok = a == b;
        if (!ok && attempt == 0) {
          progress.done -= f.size * 3; // try once more
          progress.cameraDone[camKey] = (progress.cameraDone[camKey] ?? 0) - f.size * 3;
        }
      }
      progress.filesDone++;
      if (!ok) {
        f.problem = true;
        problems.add(p.basename(f.source));
        progress.cameraState[f.camera] = 'problem';
      }
      // A camera is "checked" once all of its files are done.
      final camFiles = files.where((x) => x.camera == f.camera);
      if (identical(camFiles.last, f) && progress.cameraState[f.camera] != 'problem') {
        progress.cameraState[f.camera] = 'checked';
      }
    }
    for (final e in emptyFolders) {
      await Directory(p.join(base, e)).create(recursive: true);
    }
  } on _Stopped {
    return 'Stopped';
  } catch (e) {
    return '$e';
  }
  onChange();
  if (problems.isNotEmpty) {
    return '${problems.length} file${problems.length == 1 ? '' : 's'} didn’t match: ${problems.take(3).join(', ')}';
  }
  return null;
}
