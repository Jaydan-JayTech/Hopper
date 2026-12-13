import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'hashing.dart';

/// A shoot copied to the holding folder because the server (footage folder)
/// wasn't there. Hopper moves it to the server when it comes back.
class HeldShoot {
  HeldShoot(
      {required this.code, required this.projectName, required this.since});

  final String code;
  final String
      projectName; // shoot folder, relative to the footage / holding folder
  final DateTime since;
  String? problem; // last thing that went wrong moving it, for staff

  Map<String, dynamic> toJson() => {
        'code': code,
        'projectName': projectName,
        'since': since.toIso8601String(),
        if (problem != null) 'problem': problem,
      };

  static HeldShoot? fromJson(Map<String, dynamic> j) {
    try {
      final rel = j['projectName'] as String;
      if (p.isAbsolute(rel) ||
          p.split(rel).contains('..') ||
          rel.trim().isEmpty) {
        return null;
      }
      return HeldShoot(
        code: j['code'] as String,
        projectName: rel,
        since: DateTime.tryParse(j['since'] as String? ?? '') ?? DateTime.now(),
      )..problem = j['problem'] as String?;
    } catch (_) {
      return null;
    }
  }
}

File heldListFile(String dataDir) => File(p.join(dataDir, 'held-shoots.json'));

List<HeldShoot> loadHeld(String dataDir) {
  try {
    final f = heldListFile(dataDir);
    if (!f.existsSync()) return [];
    final list = jsonDecode(f.readAsStringSync()) as List;
    return [
      for (final e in list)
        if (HeldShoot.fromJson(e as Map<String, dynamic>) case final h?) h,
    ];
  } catch (_) {
    return [];
  }
}

void saveHeld(String dataDir, List<HeldShoot> held) {
  try {
    final f = heldListFile(dataDir);
    f.parent.createSync(recursive: true);
    if (held.isEmpty) {
      if (f.existsSync()) f.deleteSync();
      return;
    }
    f.writeAsStringSync(jsonEncode([for (final h in held) h.toJson()]));
  } catch (_) {}
}

/// Is a folder there and can Hopper write in it right now?
bool folderReachable(String folder) {
  if (folder.isEmpty) return false;
  try {
    final d = Directory(folder);
    if (!d.existsSync()) return false;
    final probe = File(p.join(
        folder, '.hopper-probe-${DateTime.now().microsecondsSinceEpoch}'));
    probe.writeAsStringSync('');
    probe.deleteSync();
    return true;
  } catch (_) {
    return false;
  }
}

/// Copies a held shoot from [holdingRoot] to [mainRoot], checking every file
/// with MD5 against the held copy. Only when every file matches is the held
/// copy deleted. A file already on the server with the same contents is left
/// as it is; one with different contents is never overwritten (the held file
/// goes next to it as "name (held).ext").
///
/// Returns null when done, or a short reason it stopped.
Future<String?> moveHeldShoot(HeldShoot h,
    {required String holdingRoot, required String mainRoot}) async {
  final from = Directory(p.join(holdingRoot, h.projectName));
  final to = p.join(mainRoot, h.projectName);
  if (!from.existsSync()) return null; // nothing left to move
  try {
    final files = from
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .toList();
    for (final f in files) {
      final rel = p.relative(f.path, from: from.path);
      if (p.basename(rel).endsWith('.hopper-part')) continue;
      final want = await md5OfFile(f.path);
      var dest = p.join(to, rel);
      final existing = File(dest);
      if (existing.existsSync()) {
        if (existing.lengthSync() == f.lengthSync() &&
            await md5OfFile(dest) == want) {
          continue; // already on the server, identical
        }
        dest = p.join(p.dirname(dest),
            '${p.basenameWithoutExtension(dest)} (held)${p.extension(dest)}');
      }
      await Directory(p.dirname(dest)).create(recursive: true);
      final tmp = p.join(p.dirname(dest), '.${p.basename(dest)}.hopper-part');
      await f.copy(tmp);
      if (await md5OfFile(tmp) != want) {
        try {
          File(tmp).deleteSync();
        } catch (_) {}
        return 'A file didn’t match after copying (${p.basename(rel)}). It will try again.';
      }
      await File(tmp).rename(dest);
      try {
        File(dest).setLastModifiedSync(f.lastModifiedSync());
      } catch (_) {}
    }
    await from.delete(recursive: true);
    _removeEmptyParents(from.parent, Directory(holdingRoot));
    return null;
  } on FileSystemException catch (e) {
    return e.osError?.message ?? e.message;
  }
}

void _removeEmptyParents(Directory d, Directory stopAt) {
  var dir = d;
  while (p.isWithin(stopAt.path, dir.path)) {
    try {
      if (dir.listSync().isNotEmpty) return;
      dir.deleteSync();
    } catch (_) {
      return;
    }
    dir = dir.parent;
  }
}
