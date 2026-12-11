import 'dart:io';

import 'package:path/path.dart' as p;

import 'system.dart';

/// "Editing now?": makes a project file Premiere Pro or DaVinci Resolve can
/// open, with the footage already linked. It's a standard FCP 7 XML file
/// (both apps read it): one timeline per camera with that camera's clips in
/// order, and nothing else. No effects, export settings or project setup,
/// so it doesn't get in the way of how people like to edit.
///
/// Needs FFmpeg (Settings → Download FFmpeg) to read clip lengths.

class _Clip {
  _Clip(this.path, this.camera);
  final String path;
  final String camera;
  double seconds = 0;
  double fps = 25;
  int width = 1920;
  int height = 1080;
  int channels = 0; // 0 = no audio
  int sampleRate = 48000;
}

const _videoExt = {'.mp4', '.mov', '.mxf', '.avi', '.mts', '.m2ts', '.mkv', '.m4v', '.crm', '.braw'};

/// Reads length, frame rate, size and audio from `ffmpeg -i`.
Future<bool> _probe(String ffmpeg, _Clip c) async {
  try {
    final r = await SystemTools.runWithTimeout(ffmpeg, ['-hide_banner', '-i', c.path], const Duration(seconds: 20));
    if (r == null) return false;
    final err = '${r.stderr}';
    final d = RegExp(r'Duration: (\d+):(\d+):(\d+(?:\.\d+)?)').firstMatch(err);
    if (d == null) return false;
    c.seconds = int.parse(d.group(1)!) * 3600 + int.parse(d.group(2)!) * 60 + double.parse(d.group(3)!);
    final v = RegExp(r'Video: .*?, (\d{2,5})x(\d{2,5})').firstMatch(err);
    if (v != null) {
      c.width = int.parse(v.group(1)!);
      c.height = int.parse(v.group(2)!);
    }
    final f = RegExp(r'(\d+(?:\.\d+)?) fps').firstMatch(err);
    if (f != null) c.fps = double.parse(f.group(1)!);
    final a = RegExp(r'Audio: .*?(\d{4,6}) Hz, (mono|stereo|(\d+) channels|5\.1|7\.1)').firstMatch(err);
    if (a != null) {
      c.sampleRate = int.parse(a.group(1)!);
      final ch = a.group(2)!;
      c.channels = ch == 'mono' ? 1 : ch == 'stereo' ? 2 : ch == '5.1' ? 6 : ch == '7.1' ? 8 : int.tryParse(a.group(3) ?? '') ?? 2;
    }
    return c.seconds > 0;
  } catch (_) {
    return false;
  }
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A file URL in the form Premiere and Resolve expect.
String _url(String path) {
  final u = Uri.file(path, windows: Platform.isWindows).toString(); // file:///…
  return u.replaceFirst('file://', 'file://localhost');
}

(int, bool) _timebase(double fps) {
  // 23.976 / 29.97 / 59.94 are "NTSC" rates with a whole-number timebase.
  for (final (n, base) in [(23.976, 24), (29.97, 30), (59.94, 60), (47.952, 48), (119.88, 120)]) {
    if ((fps - n).abs() < 0.01) return (base, true);
  }
  return (fps.round(), false);
}

String _rate(double fps) {
  final (tb, ntsc) = _timebase(fps);
  return '<rate><timebase>$tb</timebase><ntsc>${ntsc ? 'TRUE' : 'FALSE'}</ntsc></rate>';
}

/// Writes "<title> - Premiere.xml" or "<title> - Resolve.xml" into [folder].
/// [files] are (path, camera) pairs. Returns the file path, or a problem.
Future<(String?, String?)> writeEditProject({
  required String app, // 'premiere' or 'resolve'
  required String folder,
  required String title,
  required List<(String, String)> files,
}) async {
  final ffmpeg = SystemTools.ffmpeg;
  if (ffmpeg == null) return (null, 'Download FFmpeg in Settings so Hopper can read the clips.');
  final clips = [
    for (final (path, cam) in files)
      if (_videoExt.contains(p.extension(path).toLowerCase())) _Clip(path, cam),
  ];
  if (clips.isEmpty) return (null, 'No video clips to put in a project.');
  final good = <_Clip>[];
  for (final c in clips) {
    if (await _probe(ffmpeg, c)) good.add(c);
  }
  if (good.isEmpty) return (null, 'Couldn’t read the clips.');

  // One timeline per camera, in camera order.
  final byCam = <String, List<_Clip>>{};
  for (final c in good) {
    byCam.putIfAbsent(c.camera.isEmpty ? 'Other clips' : c.camera, () => []).add(c);
  }

  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<!DOCTYPE xmeml>')
    ..writeln('<xmeml version="4">')
    ..writeln('<project><name>${_esc(title)}</name><children>');
  var id = 0;
  final fileIds = <String, String>{};
  for (final entry in byCam.entries) {
    final cam = entry.key;
    final list = entry.value;
    final seqFps = list.first.fps;
    final (seqTb, _) = _timebase(seqFps);
    var pos = 0;
    final video = StringBuffer();
    final audio = StringBuffer();
    final maxCh = list.fold<int>(0, (a, c) => c.channels > a ? c.channels : a).clamp(0, 2);
    final audioTracks = List.generate(maxCh, (_) => StringBuffer());
    for (final c in list) {
      final frames = (c.seconds * seqTb).round();
      final srcFrames = (c.seconds * _timebase(c.fps).$1).round();
      final name = _esc(p.basename(c.path));
      final fileKnown = fileIds.containsKey(c.path);
      final fid = fileIds.putIfAbsent(c.path, () => 'file-${++id}');
      final fileXml = fileKnown
          ? '<file id="$fid"/>'
          : '<file id="$fid"><name>$name</name><pathurl>${_esc(_url(c.path))}</pathurl>${_rate(c.fps)}'
              '<duration>$srcFrames</duration><media><video><samplecharacteristics>${_rate(c.fps)}'
              '<width>${c.width}</width><height>${c.height}</height></samplecharacteristics></video>'
              '${c.channels > 0 ? '<audio><samplecharacteristics><depth>16</depth><samplerate>${c.sampleRate}</samplerate></samplecharacteristics><channelcount>${c.channels}</channelcount></audio>' : ''}'
              '</media></file>';
      video.write('<clipitem id="clipitem-${++id}"><name>$name</name><enabled>TRUE</enabled>'
          '<duration>$srcFrames</duration>${_rate(c.fps)}<start>$pos</start><end>${pos + frames}</end>'
          '<in>0</in><out>$srcFrames</out>$fileXml</clipitem>');
      for (var t = 0; t < audioTracks.length && t < c.channels; t++) {
        audioTracks[t].write('<clipitem id="clipitem-${++id}"><name>$name</name><enabled>TRUE</enabled>'
            '<duration>$srcFrames</duration>${_rate(c.fps)}<start>$pos</start><end>${pos + frames}</end>'
            '<in>0</in><out>$srcFrames</out><file id="$fid"/>'
            '<sourcetrack><mediatype>audio</mediatype><trackindex>${t + 1}</trackindex></sourcetrack></clipitem>');
      }
      pos += frames;
    }
    for (final t in audioTracks) {
      audio.write('<track>$t</track>');
    }
    final first = list.first;
    b
      ..write('<sequence id="sequence-${++id}"><name>${_esc(cam)}</name><duration>$pos</duration>${_rate(seqFps)}')
      ..write('<media><video><format><samplecharacteristics>${_rate(seqFps)}<width>${first.width}</width>'
          '<height>${first.height}</height><pixelaspectratio>square</pixelaspectratio></samplecharacteristics></format>')
      ..write('<track>$video</track></video>')
      ..write('<audio>${audio.isEmpty ? '<track></track>' : audio}</audio></media></sequence>\n');
  }
  b
    ..writeln('</children></project>')
    ..writeln('</xmeml>');

  final name = '${title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')} - ${app == 'resolve' ? 'Resolve' : 'Premiere'}.xml';
  final out = File(p.join(folder, name));
  try {
    await out.parent.create(recursive: true);
    await out.writeAsString(b.toString());
    return (out.path, null);
  } catch (e) {
    return (null, 'Couldn’t save the project: $e');
  }
}

/// Finds Premiere Pro or DaVinci Resolve on this computer.
String? findEditApp(String app) {
  try {
    if (Platform.isMacOS) {
      if (app == 'resolve') {
        const r = '/Applications/DaVinci Resolve/DaVinci Resolve.app';
        return Directory(r).existsSync() ? r : null;
      }
      final apps = Directory('/Applications')
          .listSync()
          .whereType<Directory>()
          .where((d) => p.basename(d.path).startsWith('Adobe Premiere Pro'))
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path)); // newest year first
      for (final d in apps) {
        final inner = d.listSync().whereType<Directory>().where((x) => x.path.endsWith('.app')).firstOrNull;
        if (inner != null) return inner.path;
      }
    } else if (Platform.isWindows) {
      final pf = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
      if (app == 'resolve') {
        final r = p.join(pf, 'Blackmagic Design', 'DaVinci Resolve', 'Resolve.exe');
        return File(r).existsSync() ? r : null;
      }
      final adobe = Directory(p.join(pf, 'Adobe'));
      if (!adobe.existsSync()) return null;
      final dirs = adobe.listSync().whereType<Directory>().where((d) => p.basename(d.path).startsWith('Adobe Premiere Pro')).toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final d in dirs) {
        final exe = File(p.join(d.path, 'Adobe Premiere Pro.exe'));
        if (exe.existsSync()) return exe.path;
      }
    }
  } catch (_) {}
  return null;
}

/// Opens the editing app (with the project file for Premiere).
Future<bool> openInEditApp(String app, String projectFile) async {
  final path = findEditApp(app);
  if (path == null) return false;
  try {
    if (Platform.isMacOS) {
      await Process.run('open', ['-a', path, if (app == 'premiere') projectFile]);
    } else {
      await Process.start(path, [if (app == 'premiere') projectFile], mode: ProcessStartMode.detached);
    }
    return true;
  } catch (_) {
    return false;
  }
}
