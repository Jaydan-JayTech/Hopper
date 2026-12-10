import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';

const _video = {'MP4', 'MOV', 'MXF', 'MTS', 'M2TS', 'BRAW', 'CRM', 'AVI', 'MKV', 'INSV', 'R3D', 'ARI'};
const _raw = {'ARW', 'CR2', 'CR3', 'NEF', 'NRW', 'RAF', 'RW2', 'DNG', 'ORF', 'ORI', 'SRW', 'PEF', 'IIQ', '3FR', 'GPR'};
const _jpeg = {'JPG', 'JPEG', 'HEIC', 'HEIF', 'HIF'};
const _audio = {'WAV', 'MP3', 'M4A', 'AAC', 'AIF', 'AIFF', 'FLAC'};
const _sidecarExt = {'XML', 'XMP', 'SRT', 'LRF'};

// Folders that never hold footage worth copying.
const _skipDirs = {
  '.SPOTLIGHT-V100', '.TRASHES', '.FSEVENTSD', '.TEMPORARYITEMS', 'SYSTEM VOLUME INFORMATION',
  r'$RECYCLE.BIN', 'THMBNL', 'AVF_INFO', 'DATABASE', 'GENERAL', 'CANONMSC', 'MISC', 'SUB',
};

MediaKind? kindOf(String path) {
  final ext = p.extension(path).replaceFirst('.', '').toUpperCase();
  if (_video.contains(ext)) return MediaKind.video;
  if (_raw.contains(ext)) return MediaKind.raw;
  if (_jpeg.contains(ext)) return MediaKind.jpeg;
  if (_audio.contains(ext)) return MediaKind.audio;
  if (_sidecarExt.contains(ext)) return MediaKind.sidecar;
  return null;
}

/// True if a volume looks like it came out of a camera or recorder.
bool looksLikeCard(String root) {
  try {
    final dir = Directory(root);
    for (final e in dir.listSync(followLinks: false)) {
      final name = p.basename(e.path).toUpperCase();
      if (e is Directory) {
        if (const {'DCIM', 'PRIVATE', 'CLIP', 'XFVC', 'AVCHD', 'CONTENTS', 'MP_ROOT', 'BPAV'}.contains(name)) {
          return true;
        }
      } else if (e is File) {
        final k = kindOf(e.path);
        if (k == MediaKind.video || k == MediaKind.audio) return true;
      }
    }
  } catch (_) {}
  return false;
}

String detectBrand(String volumeName, List<String> relPaths) {
  final v = volumeName.toUpperCase();
  final joined = relPaths.take(400).join('|').toUpperCase();
  bool has(String s) => joined.contains(s);
  if (v.contains('EOS') || has('CANON') || has('.CR3') || has('.CR2') || has('.CRM') || has('XFVC')) return 'Canon';
  if (has('M4ROOT') || has('.ARW') || has('MSDCF') || has('BPAV')) return 'Sony';
  if (has('_PANA') || has('.RW2') || has('LUMIX')) return 'Panasonic';
  if (has('_FUJI') || has('.RAF')) return 'Fujifilm';
  if (has('NIKON') || has('.NEF') || has('.NRW')) return 'Nikon';
  if (has('.BRAW')) return 'Blackmagic';
  if (has('GOPRO') || has('/GX0') || has('/GH0')) return 'GoPro';
  if (has('DJI')) return 'DJI';
  if (has('.R3D')) return 'RED';
  if (has('.ORF')) return 'OM System';
  final onlyAudio = relPaths.isNotEmpty && relPaths.every((r) => kindOf(r) == MediaKind.audio);
  if (onlyAudio) return 'Audio';
  return 'Camera';
}

/// Walks a card and returns its media files, with sidecars attached to clips.
Future<void> scanCard(SourceCard card) async {
  final found = <MediaFile>[];
  final sidecars = <MediaFile>[];

  Future<void> walk(Directory dir, int depth) async {
    if (depth > 8) return;
    List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (name.startsWith('.') || name.startsWith('._')) continue;
      if (e is Directory) {
        if (_skipDirs.contains(name.toUpperCase())) continue;
        await walk(e, depth + 1);
      } else if (e is File) {
        final kind = kindOf(e.path);
        if (kind == null) continue;
        FileStat st;
        try {
          st = await e.stat();
        } catch (_) {
          continue;
        }
        if (st.size == 0) continue;
        final mf = MediaFile(
          path: e.path,
          relativePath: p.relative(e.path, from: card.path),
          size: st.size,
          modified: st.modified,
          kind: kind,
        );
        (kind == MediaKind.sidecar ? sidecars : found).add(mf);
      }
    }
  }

  await walk(Directory(card.path), 0);

  // Attach sidecars (C0001M01.XML -> C0001.MP4, MVI_0001.XMP -> MVI_0001.CR3 ...).
  final byBase = <String, MediaFile>{};
  for (final f in found) {
    byBase.putIfAbsent('${p.dirname(f.path)}|${f.baseName}', () => f);
  }
  for (final s in sidecars) {
    final dir = p.dirname(s.path);
    MediaFile? owner = byBase['$dir|${s.baseName}'];
    if (owner == null) {
      // Sony puts XML next to the clip with an "M01" suffix.
      final b = s.baseName.replaceFirst(RegExp(r'M\d\d$'), '');
      owner = byBase['$dir|$b'];
    }
    owner?.sidecars.add(s);
  }

  found.sort((a, b) {
    final c = a.modified.compareTo(b.modified);
    return c != 0 ? c : a.name.compareTo(b.name);
  });

  card.files = found;
  card.model = await detectModel(card.volumeName, found, sidecars);
  card.brand = detectBrand(card.volumeName, found.map((f) => '/${f.relativePath.replaceAll('\\', '/')}').toList());
  if (card.cameraName == 'Camera') card.cameraName = card.brand;
  if (found.isNotEmpty) {
    card.firstShot = found.first.modified;
    card.lastShot = found.last.modified;
  }
  card.scanning = false;
}

const _sonyModels = {
  'ILME-FX30': 'Sony FX30', 'ILME-FX3': 'Sony FX3', 'ILME-FX3A': 'Sony FX3', 'ILME-FX6V': 'Sony FX6', 'ILME-FX6': 'Sony FX6',
  'ILCE-7M4': 'Sony A7 IV', 'ILCE-7M3': 'Sony A7 III', 'ILCE-7CM2': 'Sony A7C II', 'ILCE-7C': 'Sony A7C',
  'ILCE-7SM3': 'Sony A7S III', 'ILCE-6700': 'Sony A6700', 'ILCE-6400': 'Sony A6400', 'ZV-E10': 'Sony ZV-E10',
  'ZV-E10M2': 'Sony ZV-E10 II', 'ZV-E1': 'Sony ZV-E1', 'ILCE-1': 'Sony A1', 'ILCE-9M3': 'Sony A9 III',
};

/// Works out what made the card: camera model from Sony's XML files, or the
/// kind of audio recorder from its folder and file names.
Future<String> detectModel(String volumeName, List<MediaFile> files, List<MediaFile> sidecars) async {
  final names = files.take(300).map((f) => f.relativePath.replaceAll('\\', '/').toUpperCase()).toList();
  bool any(bool Function(String) t) => names.any(t);
  final audioOnly = files.isNotEmpty && files.every((f) => f.kind == MediaKind.audio);
  if (audioOnly) {
    if (any((n) => n.contains('ZOOM'))) return 'Zoom recorder';
    if (any((n) => n.contains('TASCAM') || n.contains('DR-'))) return 'Tascam recorder';
    if (any((n) => n.contains('RODE') || n.contains('RØDE'))) return 'RØDE recorder';
    if (any((n) => n.contains('DJI'))) return 'DJI Mic';
    if (volumeName.toUpperCase().contains('H6') || volumeName.toUpperCase().contains('H5')) return 'Zoom recorder';
    return 'Audio recorder';
  }
  // Sony: <Device manufacturer="Sony" modelName="ILME-FX30" .../> in the clip XML
  for (final x in sidecars.where((s) => s.extension == 'XML').take(3)) {
    try {
      final text = await File(x.path).readAsString();
      final m = RegExp(r'modelName="([^"]+)"').firstMatch(text);
      if (m != null) {
        final code = m.group(1)!.trim();
        return _sonyModels[code] ?? 'Sony $code';
      }
    } catch (_) {}
  }
  final v = volumeName.toUpperCase();
  if (v.contains('EOS')) return 'Canon EOS';
  if (any((n) => n.contains('GOPRO'))) return 'GoPro';
  if (any((n) => n.contains('DJI'))) return 'DJI';
  return '';
}
