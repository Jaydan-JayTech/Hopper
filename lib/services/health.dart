import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';
import 'room.dart';
import 'system.dart';

/// After copying, Hopper takes a quick look and listen:
/// clipped or silent audio, accidental tiny clips, mismatched frame rates.
/// Sound checks need FFmpeg; everything else works without it.
Future<List<HealthItem>> runHealthChecks(OffloadResult r) async {
  final items = <HealthItem>[];
  final done = r.jobs.where((j) => j.sidecarOf == null && (j.status == FileStatus.done || j.status == FileStatus.copied)).toList();
  final failed = r.jobs.where((j) => j.status == FileStatus.failed).toList();

  if (r.cancelled) {
    items.add(HealthItem(false, 'Copying was stopped', 'Some files were not copied. Keep the cards.'));
  }
  if (failed.isEmpty && !r.cancelled) {
    items.add(HealthItem(
      true,
      '${done.length} files on ${r.destinations.length} ${r.destinations.length == 1 ? 'drive' : 'drives'}${r.verified ? ', all checked' : ''}',
      r.verified ? 'Every file matches the card' : 'Checking was turned off, so keep the cards for now',
    ));
  } else if (failed.isNotEmpty) {
    items.add(HealthItem(false, '${failed.length} file${failed.length == 1 ? '' : 's'} had a problem',
        '${failed.first.file.name}: ${failed.first.error ?? 'unknown problem'}'));
  }

  // Tiny clips (probably pressed record by mistake)
  final tiny = done.where((j) => j.file.kind == MediaKind.video && (j.file.seconds ?? 99) < 2).toList();
  if (tiny.isNotEmpty) {
    items.add(HealthItem(true, '${tiny.length} tiny clip${tiny.length == 1 ? '' : 's'} under 2 seconds',
        'Probably record pressed by mistake. Still copied: ${tiny.take(3).map((j) => j.file.name).join(', ')}'));
  }

  // Frame rates across cameras
  final rates = <String, Set<String>>{};
  for (final j in done.where((j) => j.file.kind == MediaKind.video)) {
    final m = RegExp(r'(\d+)p').firstMatch(j.file.details ?? '');
    if (m == null) continue;
    final parts = p.split(j.relativeTarget);
    final ci = cameraIndexFor(r.layout);
    final cam = parts.length > ci + 1 ? parts[ci] : 'camera';
    rates.putIfAbsent('${m.group(1)}p', () => {}).add(cam);
  }
  if (rates.length > 1) {
    final parts = rates.entries.map((e) => '${e.value.join(' + ')} ${e.key}').join(', ');
    items.add(HealthItem(false, 'Frame rates don’t match', '$parts. Worth checking camera settings next time.'));
  }

  // Sound checks
  await SystemTools.findFfmpeg();
  final ffmpeg = SystemTools.ffmpeg;
  if (ffmpeg == null) {
    items.add(HealthItem(true, 'Sound not checked', 'Staff can download FFmpeg in Settings → Extras to check for clipping and silent clips.'));
    return items;
  }
  final toListen = done.where((j) => j.file.kind == MediaKind.audio || j.file.kind == MediaKind.video).take(40).toList();
  final clipped = <String>[];
  final silent = <String>[];
  for (final j in toListen) {
    final path = p.join(r.destinations.first, j.relativeTarget);
    final v = await _volume(ffmpeg, path);
    if (v == null) continue;
    final (mean, max) = v;
    if (max >= -0.1) clipped.add(j.file.name);
    if (mean < -60) silent.add(j.file.name);
  }
  if (clipped.isNotEmpty) {
    items.add(HealthItem(false, 'Sound clipped in ${clipped.length} file${clipped.length == 1 ? '' : 's'}',
        '${clipped.take(3).join(', ')}. Turn the gain down a little next time.'));
  }
  if (silent.isNotEmpty) {
    items.add(HealthItem(false, '${silent.length} file${silent.length == 1 ? ' has' : 's have'} no sound',
        '${silent.take(3).join(', ')}. Was the mic plugged in or turned on?'));
  }
  if (clipped.isEmpty && silent.isEmpty && toListen.isNotEmpty) {
    items.add(HealthItem(true, 'Sound looks good', 'No clipping and no silent clips'));
  }
  return items;
}

/// (mean dB, max dB) of the audio in a file, using FFmpeg's volumedetect.
Future<(double, double)?> _volume(String ffmpeg, String path) async {
  if (!File(path).existsSync()) return null;
  try {
    final r = await SystemTools.runWithTimeout(
        ffmpeg, ['-hide_banner', '-nostats', '-i', path, '-vn', '-af', 'volumedetect', '-f', 'null', '-'], const Duration(seconds: 90));
    if (r == null) return null;
    final err = r.stderr as String;
    final mean = RegExp(r'mean_volume:\s*(-?[\d.]+) dB').firstMatch(err);
    final max = RegExp(r'max_volume:\s*(-?[\d.]+) dB').firstMatch(err);
    if (mean == null || max == null) return null; // no audio track
    return (double.parse(mean.group(1)!), double.parse(max.group(1)!));
  } catch (_) {
    return null;
  }
}
