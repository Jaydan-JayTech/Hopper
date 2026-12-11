import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';
import 'room.dart';
import 'settings.dart';

/// Where each kind of media goes inside a project (relative paths).
class ProjectLayout {
  ProjectLayout({
    required this.media,
    required this.video,
    required this.photos,
    required this.raw,
    required this.jpeg,
    required this.audio,
  });
  final String media;
  final String video;
  final String photos;
  final String raw;
  final String jpeg;
  final String audio;
}

/// Makes a name safe as one folder or file name on Windows and Mac.
/// Strips separators and control characters, names made only of dots
/// (so ".." can't step outside a folder), trailing dots/spaces (Windows
/// can't store them), Windows' reserved names, and caps the length.
String safeName(String s) {
  var t = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '-').replaceAll(RegExp(r'\s+'), ' ').trim();
  t = t.replaceAll(RegExp(r'[. ]+$'), '');
  if (t.length > 64) t = t.substring(0, 64).replaceAll(RegExp(r'[. ]+$'), '');
  if (RegExp(r'^(CON|PRN|AUX|NUL|COM\d|LPT\d)$', caseSensitive: false).hasMatch(t)) t = '_$t';
  return t;
}

String _compact(String s) => safeName(s).replaceAll(' ', '');

List<Directory> _dirs(String path) {
  try {
    return Directory(path).listSync(followLinks: false).whereType<Directory>().toList();
  } catch (_) {
    return [];
  }
}

String _findOr(String parent, bool Function(String lower) test, String fallback) {
  for (final d in _dirs(parent)) {
    final n = p.basename(d.path);
    if (n.startsWith('.')) continue;
    if (test(n.toLowerCase())) return n;
  }
  return fallback;
}

/// Works with the app's own template AND with projects that use a different
/// structure (e.g. "Media/Video/Blackmagic 4k/Day 3"): it looks for folders
/// with sensible names before falling back to the settings.
ProjectLayout resolveLayout(String projectRoot, Settings s) {
  final media = _findOr(projectRoot, (n) => n.contains('media'), s.mediaFolder);
  final mediaPath = p.join(projectRoot, media);
  final video = _findOr(mediaPath, (n) => n.contains('video') || n.contains('footage'), s.videoFolder);
  final photos = _findOr(mediaPath, (n) => n.contains('photo') || n.contains('stills'), s.photosFolder);
  final audio = _findOr(mediaPath, (n) => n.contains('audio') || n.contains('sound'), s.audioFolder);
  final photosPath = p.join(mediaPath, photos);
  final raw = _findOr(photosPath, (n) => n == 'raw' || n.endsWith(' raw') || n.startsWith('raw'), s.rawFolder);
  final jpeg = _findOr(photosPath, (n) => n.contains('jpg') || n.contains('jpeg'), s.jpegFolder);
  return ProjectLayout(
    media: media,
    video: p.join(media, video),
    photos: p.join(media, photos),
    raw: p.join(media, photos, raw),
    jpeg: p.join(media, photos, jpeg),
    audio: p.join(media, audio),
  );
}

final _dayRe = RegExp(r'^day\s*(\d+)$', caseSensitive: false);

/// Suggests the shoot day for an existing project: the last "Day N" if it was
/// used today, otherwise N + 1. New projects start at Day 1.
int suggestDay(String projectRoot, Settings s, String cameraName) {
  final layout = resolveLayout(projectRoot, s);
  final places = <String>[
    p.join(projectRoot, layout.video),
    p.join(projectRoot, layout.video, safeName(cameraName)),
    ..._dirs(p.join(projectRoot, layout.video)).map((d) => d.path),
    p.join(projectRoot, layout.raw),
    p.join(projectRoot, layout.audio),
  ];
  var best = 0;
  DateTime? bestModified;
  for (final place in places) {
    for (final d in _dirs(place)) {
      final m = _dayRe.firstMatch(p.basename(d.path));
      if (m == null) continue;
      final n = int.parse(m.group(1)!);
      if (n > best) {
        best = n;
        try {
          bestModified = d.statSync().modified;
        } catch (_) {}
      }
    }
  }
  if (best == 0) return 1;
  final now = DateTime.now();
  final m = bestModified;
  if (m != null && m.year == now.year && m.month == now.month && m.day == now.day) return best;
  return best + 1;
}

int _existingMaxNumber(String dir, String prefix) {
  var max = 0;
  final re = RegExp('^${RegExp.escape(prefix)}(\\d+)', caseSensitive: false);
  try {
    for (final f in Directory(dir).listSync().whereType<File>()) {
      final m = re.firstMatch(p.basename(f.path));
      if (m != null) {
        final n = int.parse(m.group(1)!);
        if (n > max) max = n;
      }
    }
  } catch (_) {}
  return max;
}

/// Turns the selected files into copy jobs with their destination paths
/// (relative to the project folder). Never plans an overwrite: if a different
/// file with the same name exists, the new one gets " (2)" added.
List<CopyJob> planJobs({
  required SourceCard card,
  required String projectRootMain,
  required String projectName,
  required int day,
  required Settings s,
  required Set<String> history,
}) {
  final layout = resolveLayout(projectRootMain, s);
  final camera = safeName(card.cameraName.isEmpty ? card.brand : card.cameraName);
  final dayFolder = 'Day $day';

  String folderFor(MediaKind k) {
    final base = switch (k) {
      MediaKind.video => layout.video,
      MediaKind.raw => layout.raw,
      MediaKind.jpeg => layout.jpeg,
      MediaKind.audio => layout.audio,
      MediaKind.sidecar => layout.video,
    };
    var out = base;
    if (s.splitByCamera) out = p.join(out, camera);
    if (s.splitByDay) out = p.join(out, dayFolder);
    return out;
  }

  final prefix = '${_compact(projectName)}_D${day}_';
  final numbers = <String, int>{}; // shared number for RAW+JPEG pairs
  var counter = 0;
  if (s.renameClips) {
    for (final k in [MediaKind.video, MediaKind.raw, MediaKind.jpeg, MediaKind.audio]) {
      final c = _existingMaxNumber(p.join(projectRootMain, folderFor(k)), prefix);
      if (c > counter) counter = c;
    }
  }

  final usedTargets = <String>{};
  final jobs = <CopyJob>[];

  String uniqueTarget(String folder, String fileName, int size, void Function(bool dup) dupOut) {
    var name = fileName;
    var n = 2;
    while (true) {
      final rel = p.join(folder, name);
      final full = File(p.join(projectRootMain, rel));
      final key = rel.toLowerCase();
      if (!usedTargets.contains(key)) {
        if (!full.existsSync()) {
          usedTargets.add(key);
          dupOut(false);
          return rel;
        }
        int existing = -1;
        try {
          existing = full.lengthSync();
        } catch (_) {}
        if (existing == size) {
          usedTargets.add(key);
          dupOut(true);
          return rel;
        }
      }
      name = '${p.basenameWithoutExtension(fileName)} ($n)${p.extension(fileName)}';
      n++;
    }
  }

  for (final f in card.files) {
    f.alreadyCopied = false;
    final folder = folderFor(f.kind);
    var fileName = f.name;
    String? newBase;
    if (s.renameClips) {
      final pairKey = '${p.dirname(f.path)}|${f.baseName}';
      final number = numbers.putIfAbsent(pairKey, () => ++counter);
      newBase = '$prefix${number.toString().padLeft(3, '0')}';
      fileName = '$newBase${p.extension(f.name)}';
    }
    var dup = false;
    final rel = uniqueTarget(folder, fileName, f.size, (d) => dup = d);
    if (dup || (s.renameClips && history.contains(f.signature(card.volumeName)))) {
      f.alreadyCopied = true;
    }
    if (!f.selected) continue;
    final job = CopyJob(file: f, relativeTarget: rel);
    jobs.add(job);
    for (final sc in f.sidecars) {
      var scName = sc.name;
      if (newBase != null) {
        final rest = sc.baseName.startsWith(f.baseName)
            ? p.basenameWithoutExtension(sc.name).substring(f.baseName.length)
            : '';
        scName = '$newBase$rest${p.extension(sc.name)}';
      }
      final scRel = uniqueTarget(p.dirname(rel), scName, sc.size, (_) {});
      jobs.add(CopyJob(file: sc, relativeTarget: scRel, sidecarOf: job));
    }
  }
  return jobs;
}

/// A short tree of where things will go, for the preview box.
List<(String, int)> previewFolders(List<CopyJob> jobs) {
  final counts = <String, int>{};
  for (final j in jobs) {
    if (j.sidecarOf != null) continue;
    final d = p.dirname(j.relativeTarget);
    counts[d] = (counts[d] ?? 0) + 1;
  }
  final keys = counts.keys.toList()..sort();
  return [for (final k in keys) (k, counts[k]!)];
}

/// Room mode: every card goes into one shoot folder, sorted by kind and camera:
///   Video/<camera>/…, Photos/<camera>/RAW|JPEG/…, Audio/<recorder>/…
/// Two cards from the same kind of camera get "Sony", "Sony 2" and so on.
List<CopyJob> planShootJobs({
  required List<SourceCard> cards,
  required String shootRoot,
  Iterable<String> reserved = const [],
  String layout = 'organised',
}) {
  // Camera folders already used by this shoot
  final ci = cameraIndexFor(layout);
  final usedCams = <String>{
    for (final r in reserved)
      if (p.split(r).length > ci + 1) p.split(r)[ci].toLowerCase(),
  };
  final usedTargets = <String>{for (final r in reserved) r.toLowerCase()};
  final jobs = <CopyJob>[];

  String uniqueCam(String base) {
    var name = base;
    var n = 2;
    while (usedCams.contains(name.toLowerCase())) {
      name = '$base $n';
      n++;
    }
    usedCams.add(name.toLowerCase());
    return name;
  }

  String unique(String folder, String fileName) {
    // Belt and braces: nothing may land outside this shoot's folder.
    if (!p.isWithin(shootRoot, p.join(shootRoot, folder, fileName))) folder = 'Other';
    var name = fileName;
    var n = 2;
    while (true) {
      final rel = p.join(folder, name);
      if (!usedTargets.contains(rel.toLowerCase()) && !File(p.join(shootRoot, rel)).existsSync()) {
        usedTargets.add(rel.toLowerCase());
        return rel;
      }
      name = '${p.basenameWithoutExtension(fileName)} ($n)${p.extension(fileName)}';
      n++;
    }
  }

  for (final card in cards) {
    final camName = safeName(card.label.isNotEmpty ? card.folderName : (card.cameraName.isEmpty ? card.brand : card.cameraName));
    final cam = uniqueCam(camName.isEmpty ? 'Camera' : camName);
    for (final f in card.files) {
      if (!f.selected) continue;
      final folder = switch (layout) {
        // Simple / By day: everything for a camera in one folder (takes kept together)
        'simple' || 'days' => switch (f.kind) {
            MediaKind.audio => _audioFolder(cam, f.relativePath, top: ''),
            _ => cam,
          },
        'editor' => switch (f.kind) {
            MediaKind.video || MediaKind.sidecar => p.join('01 Footage', cam),
            MediaKind.raw => p.join('03 Photos', cam, 'RAW'),
            MediaKind.jpeg => p.join('03 Photos', cam, 'JPEG'),
            MediaKind.audio => _audioFolder(cam, f.relativePath, top: '02 Audio'),
          },
        _ => switch (f.kind) {
            MediaKind.video || MediaKind.sidecar => p.join('Video', cam),
            MediaKind.raw => p.join('Photos', cam, 'RAW'),
            MediaKind.jpeg => p.join('Photos', cam, 'JPEG'),
            MediaKind.audio => _audioFolder(cam, f.relativePath),
          },
      };
      final job = CopyJob(file: f, relativeTarget: unique(folder, f.name));
      jobs.add(job);
      for (final sc in f.sidecars) {
        jobs.add(CopyJob(file: sc, relativeTarget: unique(folder, sc.name), sidecarOf: job));
      }
    }
  }
  return jobs;
}

/// Keeps each recorder take together: a Zoom file at ZOOM0004/ZOOM0004_Tr1.WAV
/// goes to Audio/<recorder>/ZOOM0004/. Files at the card root go straight in.
String _audioFolder(String cam, String relativePath, {String top = 'Audio'}) {
  final base = top.isEmpty ? cam : p.join(top, cam);
  final parts = p.split(relativePath);
  if (parts.length >= 2) {
    final parent = parts[parts.length - 2];
    final generic = {'MUSIC', 'SOUND', 'AUDIO', 'RECORD', 'REC', 'FOLDER01', 'DCIM', 'PRIVATE', 'STEREO', 'MONO'};
    if (!generic.contains(parent.toUpperCase())) return p.join(base, safeName(parent));
  }
  return base;
}

/// Empty folders made for the Editor-ready layout, ready for the edit.
const editorEmptyFolders = ['04 Graphics', '05 Project', '06 Exports'];
