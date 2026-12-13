// Staff tools for one shoot on the server: fix its name or place, check every
// file again against Hopper's record, and put damaged files back from the
// backup. Nothing here ever deletes footage.
import 'dart:io';

import 'package:path/path.dart' as p;

import 'hashing.dart';
import 'library.dart';
import 'planner.dart';

/// A shoot folder's name with a new day number and/or title.
/// The date and shoot code never change, so students can still find it.
/// [day] 0 removes "Day N - "; null keeps whatever is there.
String renamedShootFolder(String name, {int? day, String? title}) {
  final m = shootFolderRe.firstMatch(name);
  if (m == null) return name;
  final date = '${m.group(1)}-${m.group(2)}-${m.group(3)}';
  final code = m.group(4)!;
  final oldDay = RegExp(r'^Day (\d+) - ').firstMatch(name)?.group(1);
  final d = day ?? (oldDay == null ? 0 : int.parse(oldDay));
  final raw = (title ?? m.group(5) ?? '').trim();
  final t = raw.isEmpty ? '' : safeName(raw).trim();
  return '${d > 0 ? 'Day $d - ' : ''}$date $code${t.isEmpty ? '' : ' - $t'}';
}

/// Moves (renames) a shoot on the server and, if it's there too, on the backup.
/// [toParentRel] is the folder it goes into, relative to the footage folder.
/// Returns null when done, or a plain-English reason it couldn't.
Future<String?> moveShoot({
  required String mainRoot,
  required String backupRoot,
  required String shootPath,
  required String toParentRel,
  required String newName,
}) async {
  final from = p.normalize(shootPath);
  if (!p.isWithin(mainRoot, from)) {
    return 'That shoot isn’t in the footage folder.';
  }
  final rel = p.relative(from, from: mainRoot);
  final toRel = p.normalize(p.join(toParentRel, newName));
  if (toRel.startsWith('..') || p.isAbsolute(toRel)) {
    return 'That isn’t a folder inside the footage folder.';
  }
  if (toRel == rel) return 'Nothing has changed.';

  Future<String?> moveOne(String root) async {
    final src = Directory(p.join(root, rel));
    if (!src.existsSync()) return null; // not on this drive: fine
    final dst = Directory(p.join(root, toRel));
    if (dst.existsSync()) {
      return 'There’s already a folder called “${p.basename(dst.path)}” there.';
    }
    try {
      dst.parent.createSync(recursive: true);
      await src.rename(dst.path);
      return null;
    } on FileSystemException catch (e) {
      return 'Couldn’t move it: ${e.osError?.message ?? e.message}. Is a file from it open?';
    }
  }

  final err = await moveOne(mainRoot);
  if (err != null) return err;
  if (backupRoot.isNotEmpty) {
    final b = await moveOne(backupRoot);
    if (b != null) return 'Moved on the server, but not on the backup: $b';
  }
  return null;
}

/// Folders shoots can be moved into: every folder that already holds a shoot,
/// relative to the footage folder (e.g. "L3 Media Y1/Interview").
List<String> shootParents(String mainRoot, Iterable<String> shootPaths) {
  final out = <String>{};
  for (final s in shootPaths) {
    final parent = p.relative(p.dirname(s), from: mainRoot);
    out.add(parent == '.' ? '' : parent);
  }
  return out.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

// ---------- check it again ----------

/// Splits CSV text into rows of cells (handles quotes and "" inside quotes).
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
  }
  return rows;
}

/// One file Hopper copied into a shoot, as written in its receipt.
class RecordedFile {
  RecordedFile(this.relPath, this.size, this.md5);
  final String relPath; // relative to the shoot folder
  final int size;
  final String md5; // empty if it wasn't checked
}

/// Reads every receipt CSV in the shoot's "_Hopper Reports" folder.
/// Later receipts win (e.g. a card added afterwards).
List<RecordedFile> readShootRecord(String shootPath) {
  final dir = Directory(p.join(shootPath, '_Hopper Reports'));
  if (!dir.existsSync()) return [];
  final csvs = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.csv'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final byPath = <String, RecordedFile>{};
  for (final f in csvs) {
    List<List<String>> rows;
    try {
      if (f.lengthSync() > 20 * 1024 * 1024) continue;
      rows = parseCsv(f.readAsStringSync());
    } catch (_) {
      continue;
    }
    if (rows.isEmpty) continue;
    final head = rows.first.map((h) => h.trim().toLowerCase()).toList();
    final iTo = head.indexOf('copied to'),
        iSize = head.indexOf('size (bytes)'),
        iMd5 = head.indexOf('md5'),
        iStatus = head.indexOf('status');
    if (iTo < 0 || iSize < 0) continue;
    for (final r in rows.skip(1)) {
      if (r.length <= iTo || r.length <= iSize) continue;
      final status =
          iStatus >= 0 && r.length > iStatus ? r[iStatus].toLowerCase() : '';
      if (status.contains('skip') || status.contains('fail')) continue;
      final rel = p.normalize(r[iTo].replaceAll('\\', '/'));
      if (rel.startsWith('..') || p.isAbsolute(rel)) {
        continue; // never look outside the shoot
      }
      byPath[rel] = RecordedFile(rel, int.tryParse(r[iSize]) ?? -1,
          iMd5 >= 0 && r.length > iMd5 ? r[iMd5].trim().toLowerCase() : '');
    }
  }
  return byPath.values.toList()..sort((a, b) => a.relPath.compareTo(b.relPath));
}

enum CheckState { same, missing, changed, sizeOnly }

class CheckedFile {
  CheckedFile(this.file, this.state);
  final RecordedFile file;
  final CheckState state;
  bool get problem =>
      state == CheckState.missing || state == CheckState.changed;
}

/// Reads every recorded file again and compares it with the receipt.
/// [onProgress] gets (files done, bytes done). [cancelled] stops early.
Future<List<CheckedFile>> checkShoot(
  String shootPath,
  List<RecordedFile> files, {
  void Function(int files, int bytes)? onProgress,
  bool Function()? cancelled,
}) async {
  final out = <CheckedFile>[];
  var bytes = 0;
  for (final f in files) {
    if (cancelled?.call() ?? false) break;
    final file = File(p.join(shootPath, f.relPath));
    CheckState st;
    if (!file.existsSync()) {
      st = CheckState.missing;
    } else if (f.size >= 0 && file.lengthSync() != f.size) {
      st = CheckState.changed;
    } else if (f.md5.isEmpty) {
      st = CheckState.sizeOnly;
    } else {
      try {
        final got = await md5OfFile(file.path, cancelled: cancelled);
        st = got.toLowerCase() == f.md5 ? CheckState.same : CheckState.changed;
      } on CopyStopped {
        break;
      } catch (_) {
        st = CheckState.changed;
      }
    }
    bytes += f.size < 0 ? 0 : f.size;
    out.add(CheckedFile(f, st));
    onProgress?.call(out.length, bytes);
  }
  return out;
}

/// Copies good copies back from the backup for every missing or changed file.
/// Only uses a backup file whose checksum matches the receipt. Returns how
/// many files were put back.
Future<int> restoreFromBackup(
    String shootPath, String backupShootPath, List<CheckedFile> checked) async {
  var restored = 0;
  for (final c in checked.where((c) => c.problem && c.file.md5.isNotEmpty)) {
    final src = File(p.join(backupShootPath, c.file.relPath));
    if (!src.existsSync()) continue;
    try {
      if ((await md5OfFile(src.path)).toLowerCase() != c.file.md5) continue;
      final dst = File(p.join(shootPath, c.file.relPath));
      dst.parent.createSync(recursive: true);
      final part = File('${dst.path}.part');
      await src.copy(part.path);
      if ((await md5OfFile(part.path)).toLowerCase() != c.file.md5) {
        part.deleteSync();
        continue;
      }
      // Keep a changed file aside rather than overwrite it.
      if (dst.existsSync()) {
        dst.renameSync(
            '${dst.path}.changed-${DateTime.now().millisecondsSinceEpoch}');
      }
      part.renameSync(dst.path);
      restored++;
    } catch (_) {}
  }
  return restored;
}

/// Writes the result of a check as a CSV next to the receipts.
String? saveCheckReport(String shootPath, List<CheckedFile> checked) {
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name =
      'Check ${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}.${two(now.minute)}.csv';
  String cell(String s) => '"${s.replaceAll('"', '""')}"';
  final b = StringBuffer()
    ..writeln(['File', 'Size (bytes)', 'Result'].map(cell).join(','));
  for (final c in checked) {
    final word = switch (c.state) {
      CheckState.same => 'Same',
      CheckState.missing => 'Missing',
      CheckState.changed => 'Changed',
      CheckState.sizeOnly => 'Same size (no checksum recorded)',
    };
    b.writeln([c.file.relPath, '${c.file.size}', word].map(cell).join(','));
  }
  try {
    final dir = Directory(p.join(shootPath, '_Hopper Reports'))
      ..createSync(recursive: true);
    final f = File(p.join(dir.path, name))..writeAsStringSync(b.toString());
    return f.path;
  } catch (_) {
    return null;
  }
}
