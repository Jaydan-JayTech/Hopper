import 'dart:async';
import 'dart:io';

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
      out.add(FoundFile(e.path, k, parts.length > 2 ? parts[1] : '', size));
    }
  } catch (_) {}
  out.sort((a, b) {
    final c = a.camera.compareTo(b.camera);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return out;
}

/// Copies a whole shoot folder into [dest] (as dest/<shoot folder name>).
/// Files already there at the same size are skipped. Reports 0..1 progress.
Future<String?> copyShootTo(
  Shoot s,
  String dest, {
  required void Function(double) onProgress,
  required bool Function() cancelled,
}) async {
  try {
    final files = await Directory(s.path).list(recursive: true, followLinks: false).where((e) => e is File).cast<File>().toList();
    var total = 0;
    final sizes = <int>[];
    for (final f in files) {
      final n = await f.length();
      sizes.add(n);
      total += n;
    }
    var done = 0;
    for (var i = 0; i < files.length; i++) {
      if (cancelled()) return 'Stopped';
      final f = files[i];
      if (p.basename(f.path).startsWith('.')) {
        done += sizes[i];
        continue;
      }
      final target = File(p.join(dest, s.name, p.relative(f.path, from: s.path)));
      if (await target.exists() && await target.length() == sizes[i]) {
        done += sizes[i];
        onProgress(total == 0 ? 1 : done / total);
        continue;
      }
      await target.parent.create(recursive: true);
      final part = File('${target.path}.part');
      final input = f.openRead();
      final sink = part.openWrite();
      await for (final chunk in input) {
        if (cancelled()) {
          await sink.close();
          try {
            await part.delete();
          } catch (_) {}
          return 'Stopped';
        }
        sink.add(chunk);
        done += chunk.length;
        onProgress(total == 0 ? 1 : done / total);
      }
      await sink.close();
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
    }
    onProgress(1);
    return null;
  } catch (e) {
    return '$e';
  }
}
