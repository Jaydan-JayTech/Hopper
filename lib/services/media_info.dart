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
      if (ffprobe != null) await _probe(ffprobe, f);
      if (ffmpeg != null && f.kind == MediaKind.video) {
        final key = md5.convert(utf8.encode('${f.path}|${f.size}')).toString();
        final out = p.join(cache.path, '$key.jpg');
        if (!File(out).existsSync()) {
          try {
            await Process.run(ffmpeg, [
              '-hide_banner', '-loglevel', 'error', '-y',
              '-ss', '1', '-i', f.path, '-frames:v', '1', '-vf', 'scale=360:-2', out,
            ]).timeout(const Duration(seconds: 20));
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

  static Future<void> _probe(String ffprobe, MediaFile f) async {
    try {
      final r = await Process.run(ffprobe, [
        '-v', 'error', '-print_format', 'json', '-show_format', '-show_streams', f.path,
      ]).timeout(const Duration(seconds: 15));
      final j = jsonDecode(r.stdout as String) as Map<String, dynamic>;
      final fmt = j['format'] as Map<String, dynamic>?;
      final secs = double.tryParse('${fmt?['duration'] ?? ''}');
      if (secs != null) {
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
