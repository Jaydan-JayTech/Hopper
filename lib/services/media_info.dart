import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../models.dart';
import 'system.dart';

/// Thumbnails and clip details. Photos (JPEG) preview straight away; video
/// thumbnails and details need FFmpeg installed, otherwise tiles show an icon.
class MediaInfo {
  static Directory? _cache;

  static Future<Directory> _cacheDir() async {
    if (_cache != null) return _cache!;
    final d = Directory(p.join(Directory.systemTemp.path, 'hopper_thumbs'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return _cache = d;
  }

  /// Fills in thumbnails/details for a card. Calls [onUpdate] as it goes.
  static Future<void> enrich(SourceCard card, void Function() onUpdate, bool Function() stillWanted) async {
    // Pair RAW photos with their JPEG twin for a preview.
    final jpegByBase = {
      for (final f in card.files.where((f) => f.kind == MediaKind.jpeg)) '${p.dirname(f.path)}|${f.baseName}': f
    };
    for (final f in card.files) {
      if (f.kind == MediaKind.jpeg) {
        f.thumbnailPath = f.path;
        f.details ??= f.extension == 'JPG' || f.extension == 'JPEG' ? 'JPEG photo' : '${f.extension} photo';
      } else if (f.kind == MediaKind.raw) {
        f.thumbnailPath = jpegByBase['${p.dirname(f.path)}|${f.baseName}']?.path;
        f.details ??= '${f.extension} RAW photo';
      } else if (f.kind == MediaKind.audio) {
        f.details ??= '${f.extension} audio';
      } else if (f.kind == MediaKind.video) {
        f.details ??= '${f.extension} video';
      }
    }
    onUpdate();

    await SystemTools.findFfmpeg();
    final ffprobe = SystemTools.ffprobe;
    final ffmpeg = SystemTools.ffmpeg;
    if (ffprobe == null && ffmpeg == null) return;
    final cache = await _cacheDir();

    var sinceUpdate = 0;
    for (final f in card.files) {
      if (!stillWanted()) return;
      if (f.kind != MediaKind.video && f.kind != MediaKind.audio) continue;
      if (ffprobe != null) {
        await _probe(ffprobe, f);
      } else if (ffmpeg != null) {
        await _probeWithFfmpeg(ffmpeg, f);
      }
      if (ffmpeg != null && f.kind == MediaKind.video) {
        final key = md5.convert(utf8.encode('${f.path}|${f.size}')).toString();
        final out = p.join(cache.path, '$key.jpg');
        if (!File(out).existsSync()) {
          try {
            await SystemTools.runWithTimeout(ffmpeg, [
              '-hide_banner', '-loglevel', 'error', '-y',
              '-ss', '1', '-i', f.path, '-frames:v', '1', '-vf', 'scale=360:-2', out,
            ], const Duration(seconds: 20));
          } catch (_) {}
        }
        if (File(out).existsSync()) f.thumbnailPath = out;
      }
      if (++sinceUpdate >= 4) {
        sinceUpdate = 0;
        onUpdate();
      }
    }
    onUpdate();
  }

  /// A preview image for any file: JPEGs as they are, videos via FFmpeg.
  static Future<String?> thumbnailFor(String path) async {
    final ext = p.extension(path).toLowerCase();
    if (ext == '.jpg' || ext == '.jpeg' || ext == '.png') return path;
    await SystemTools.findFfmpeg();
    final ffmpeg = SystemTools.ffmpeg;
    if (ffmpeg == null) return null;
    int size = 0;
    try {
      size = File(path).lengthSync();
    } catch (_) {}
    final cache = await _cacheDir();
    final out = p.join(cache.path, '${md5.convert(utf8.encode('$path|$size')).toString()}_l.jpg');
    if (!File(out).existsSync()) {
      try {
        await SystemTools.runWithTimeout(
            ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', '-ss', '1', '-i', path, '-frames:v', '1', '-vf', 'scale=720:-2', out], const Duration(seconds: 25));
      } catch (_) {}
    }
    return File(out).existsSync() ? out : null;
  }

  /// Fallback when only ffmpeg is available: read "ffmpeg -i" output.
  static Future<void> _probeWithFfmpeg(String ffmpeg, MediaFile f) async {
    try {
      final r = await SystemTools.runWithTimeout(ffmpeg, ['-hide_banner', '-i', f.path], const Duration(seconds: 15));
      if (r == null) return;
      final err = r.stderr as String;
      final d = RegExp(r'Duration: (\d+):(\d+):(\d+(?:\.\d+)?)').firstMatch(err);
      if (d != null) {
        final secs = int.parse(d.group(1)!) * 3600 + int.parse(d.group(2)!) * 60 + double.parse(d.group(3)!);
        f.seconds = secs;
        final dur = Duration(milliseconds: (secs * 1000).round());
        f.duration = dur.inHours > 0
            ? '${dur.inHours}:${twoDigits(dur.inMinutes.remainder(60))}:${twoDigits(dur.inSeconds.remainder(60))}'
            : '${twoDigits(dur.inMinutes)}:${twoDigits(dur.inSeconds.remainder(60))}';
      }
      final v = RegExp(r'Video: (\w+).*?, (\d{2,5})x(\d{2,5}).*?(\d+(?:\.\d+)?) fps').firstMatch(err);
      if (v != null) {
        final h = int.parse(v.group(3)!);
        final res = h >= 2160 ? '4K' : h >= 1080 ? 'HD' : '${v.group(2)}x$h';
        final codec = v.group(1)!.toUpperCase().replaceAll('HEVC', 'H.265').replaceAll('H264', 'H.264');
        f.details = '$res · ${double.parse(v.group(4)!).round()}p · $codec';
      }
    } catch (_) {}
  }

  static Future<void> _probe(String ffprobe, MediaFile f) async {
    try {
      final r = await SystemTools.runWithTimeout(ffprobe, [
        '-v', 'error', '-print_format', 'json', '-show_format', '-show_streams', f.path,
      ], const Duration(seconds: 15));
      if (r == null) return;
      final j = jsonDecode(r.stdout as String) as Map<String, dynamic>;
      final fmt = j['format'] as Map<String, dynamic>?;
      final secs = double.tryParse('${fmt?['duration'] ?? ''}');
      if (secs != null) {
        f.seconds = secs;
        final d = Duration(milliseconds: (secs * 1000).round());
        f.duration = d.inHours > 0
            ? '${d.inHours}:${twoDigits(d.inMinutes.remainder(60))}:${twoDigits(d.inSeconds.remainder(60))}'
            : '${twoDigits(d.inMinutes)}:${twoDigits(d.inSeconds.remainder(60))}';
      }
      final streams = (j['streams'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final v = streams.where((s) => s['codec_type'] == 'video').firstOrNull;
      if (v != null) {
        final w = v['width'];
        final h = v['height'] as int?;
        final rate = '${v['avg_frame_rate'] ?? v['r_frame_rate'] ?? ''}'.split('/');
        double? fps;
        if (rate.length == 2) {
          final a = double.tryParse(rate[0]);
          final b = double.tryParse(rate[1]);
          if (a != null && b != null && b != 0) fps = a / b;
        }
        final res = h == null
            ? ''
            : h >= 2160
                ? '4K'
                : h >= 1080
                    ? 'HD'
                    : '${w}x$h';
        final codec = '${v['codec_name'] ?? ''}'.toUpperCase().replaceAll('HEVC', 'H.265').replaceAll('H264', 'H.264');
        final parts = [res, if (fps != null) '${fps.round()}p', codec].where((s) => s.isNotEmpty);
        f.details = parts.join(' · ');
      } else {
        final a = streams.where((s) => s['codec_type'] == 'audio').firstOrNull;
        if (a != null) {
          final rate = int.tryParse('${a['sample_rate'] ?? ''}');
          f.details = [f.extension, if (rate != null) '${(rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1)} kHz']
              .join(' · ');
        }
      }
    } catch (_) {}
  }
}
