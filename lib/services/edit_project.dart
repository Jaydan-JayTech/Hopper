import 'dart:io';

import 'package:path/path.dart' as p;

import 'system.dart';
import 'timecode.dart';

/// "Editing now?": makes a project file Premiere Pro or DaVinci Resolve can
/// open, with the footage already linked. It's a standard FCP 7 XML file
/// (both apps read it): one timeline per camera with that camera's clips in
/// order. No effects, export settings or project setup, so it doesn't get in
/// the way of how people like to edit.
///
/// Timecode (1.12): each clip keeps its camera's start timecode, and when two
/// or more cameras (or a timecoded WAV recorder) have timecode there is also
/// an "All cameras, synced by timecode" timeline with them lined up, one
/// track per camera.
///
/// Needs FFmpeg (Settings → Download FFmpeg) to read clip lengths.

/// One clip or recording going into the project.
class EditClip {
  EditClip(this.path, this.camera, {this.audioOnly = false});
  final String path;
  final String camera;
  final bool audioOnly;
  double seconds = 0;
  double fps = 25;
  int width = 1920;
  int height = 1080;
  int channels = 0; // 0 = no audio
  int sampleRate = 48000;
  Timecode? timecode; // start timecode of a video clip
  int? timeReference; // WAV: start, in samples since midnight

  /// Start time since midnight, from timecode, or null if it has none.
  double? get startSeconds {
    final tc = timecode;
    if (tc != null) return tc.toSeconds(fps);
    final tr = timeReference;
    if (tr != null && sampleRate > 0) return tr / sampleRate;
    return null;
  }
}

const _videoExt = {'.mp4', '.mov', '.mxf', '.avi', '.mts', '.m2ts', '.mkv', '.m4v', '.crm', '.braw'};
const _audioExt = {'.wav', '.bwf'};

/// Reads length, frame rate, size, audio and timecode from `ffmpeg -i`.
Future<bool> _probe(String ffmpeg, EditClip c) async {
  try {
    final r = await SystemTools.runWithTimeout(ffmpeg, ['-hide_banner', '-i', c.path], const Duration(seconds: 20));
    if (r == null) return false;
    return readProbe(c, '${r.stderr}');
  } catch (_) {
    return false;
  }
}

/// The parsing half of [_probe], kept apart so it can be tested.
bool readProbe(EditClip c, String err) {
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
  if (c.audioOnly) {
    c.timeReference = timeReferenceFromFfmpeg(err);
  } else {
    c.timecode = timecodeFromFfmpeg(err);
  }
  return c.seconds > 0;
}

/// Sony cameras also write the timecode into C0001M01.XML next to the clip.
void _sonyXmlTimecode(EditClip c) {
  if (c.timecode != null || c.audioOnly) return;
  final base = p.basenameWithoutExtension(c.path);
  for (final name in ['${base}M01.XML', '${base}M01.xml']) {
    final f = File(p.join(p.dirname(c.path), name));
    try {
      if (f.existsSync() && f.lengthSync() < 2 * 1024 * 1024) {
        c.timecode = timecodeFromSonyXml(f.readAsStringSync());
        if (c.timecode != null) return;
      }
    } catch (_) {}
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

String _timecodeXml(Timecode tc, double fps) {
  final (tb, _) = _timebase(fps);
  return '<timecode>${_rate(fps)}<string>$tc</string><frame>${tc.toFrames(tb)}</frame>'
      '<displayformat>${tc.dropFrame ? 'DF' : 'NDF'}</displayformat></timecode>';
}

/// What [writeEditProject] made.
typedef EditProjectResult = ({String? file, String? problem, List<String> notes});

/// Writes "<title> - Premiere.xml" or "<title> - Resolve.xml" into [folder].
/// [files] are (path, camera) pairs.
Future<EditProjectResult> writeEditProject({
  required String app, // 'premiere' or 'resolve'
  required String folder,
  required String title,
  required List<(String, String)> files,
}) async {
  final ffmpeg = SystemTools.ffmpeg;
  if (ffmpeg == null) return (file: null, problem: 'Download FFmpeg in Settings so Hopper can read the clips.', notes: <String>[]);
  final clips = [
    for (final (path, cam) in files)
      if (_videoExt.contains(p.extension(path).toLowerCase()))
        EditClip(path, cam)
      else if (_audioExt.contains(p.extension(path).toLowerCase()))
        EditClip(path, cam, audioOnly: true),
  ];
  if (!clips.any((c) => !c.audioOnly)) return (file: null, problem: 'No video clips to put in a project.', notes: <String>[]);
  final good = <EditClip>[];
  for (final c in clips) {
    if (await _probe(ffmpeg, c)) {
      _sonyXmlTimecode(c);
      good.add(c);
    }
  }
  if (!good.any((c) => !c.audioOnly)) return (file: null, problem: 'Couldn’t read the clips.', notes: <String>[]);
  final xml = buildEditProjectXml(title: title, clips: good);
  final name = '${title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')} - ${app == 'resolve' ? 'Resolve' : 'Premiere'}.xml';
  final out = File(p.join(folder, name));
  try {
    await out.parent.create(recursive: true);
    await out.writeAsString(xml.xml);
    return (file: out.path, problem: null, notes: xml.notes);
  } catch (e) {
    return (file: null, problem: 'Couldn’t save the project: $e', notes: <String>[]);
  }
}

/// Builds the project XML from clips that have been read.
({String xml, List<String> notes}) buildEditProjectXml({required String title, required List<EditClip> clips}) {
  final good = clips;
  final video = good.where((c) => !c.audioOnly).toList();
  final notes = <String>[];

  // One timeline per camera, in camera order.
  final byCam = <String, List<EditClip>>{};
  for (final c in video) {
    byCam.putIfAbsent(c.camera.isEmpty ? 'Other clips' : c.camera, () => []).add(c);
  }

  var id = 0;
  final fileIds = <String, String>{};
  // WAV recordings only go on the synced timeline, at its frame rate.
  var audioFps = video.first.fps;

  String fileXml(EditClip c) {
    final known = fileIds.containsKey(c.path);
    final fid = fileIds.putIfAbsent(c.path, () => 'file-${++id}');
    if (known) return '<file id="$fid"/>';
    final name = _esc(p.basename(c.path));
    final rateFps = c.audioOnly ? audioFps : c.fps;
    final srcFrames = (c.seconds * _timebase(rateFps).$1).round();
    final audioXml = c.channels > 0
        ? '<audio><samplecharacteristics><depth>16</depth><samplerate>${c.sampleRate}</samplerate></samplecharacteristics>'
            '<channelcount>${c.channels}</channelcount></audio>'
        : '';
    final videoXml = c.audioOnly
        ? ''
        : '<video><samplecharacteristics>${_rate(c.fps)}<width>${c.width}</width><height>${c.height}</height>'
            '</samplecharacteristics></video>';
    final tr = c.timeReference;
    final (tb, _) = _timebase(rateFps);
    final tc = c.timecode ??
        (tr == null || c.sampleRate <= 0 ? null : Timecode.fromFrames((tr / c.sampleRate * rateFps).round(), tb));
    return '<file id="$fid"><name>$name</name><pathurl>${_esc(_url(c.path))}</pathurl>${_rate(rateFps)}'
        '<duration>$srcFrames</duration>${tc == null ? '' : _timecodeXml(tc, rateFps)}'
        '<media>$videoXml$audioXml</media></file>';
  }

  String clipItem(EditClip c, int start, int end, int srcFrames, double rateFps, {int? audioTrack}) {
    final name = _esc(p.basename(c.path));
    return '<clipitem id="clipitem-${++id}"><name>$name</name><enabled>TRUE</enabled>'
        '<duration>$srcFrames</duration>${_rate(rateFps)}<start>$start</start><end>$end</end>'
        '<in>0</in><out>$srcFrames</out>${fileXml(c)}'
        '${audioTrack == null ? '' : '<sourcetrack><mediatype>audio</mediatype><trackindex>$audioTrack</trackindex></sourcetrack>'}'
        '</clipitem>';
  }

  String sequence(String name, double seqFps, int width, int height, int length, String videoTracks, String audioTracks,
      {Timecode? startTc}) {
    return '<sequence id="sequence-${++id}"><name>${_esc(name)}</name><duration>$length</duration>${_rate(seqFps)}'
        '${startTc == null ? '' : _timecodeXml(startTc, seqFps)}'
        '<media><video><format><samplecharacteristics>${_rate(seqFps)}<width>$width</width>'
        '<height>$height</height><pixelaspectratio>square</pixelaspectratio></samplecharacteristics></format>'
        '$videoTracks</video>'
        '<audio>${audioTracks.isEmpty ? '<track></track>' : audioTracks}</audio></media></sequence>\n';
  }

  final sequences = StringBuffer();

  // ---- Synced by timecode --------------------------------------------------
  final timed = good.where((c) => c.startSeconds != null).toList();
  final timedSources = <String>{for (final c in timed) c.camera.isEmpty ? 'Other clips' : c.camera};
  if (timedSources.length >= 2 && video.any((c) => c.startSeconds != null)) {
    final camOrder = [...byCam.keys, for (final c in good.where((c) => c.audioOnly)) c.camera];
    final layout = layOutByTimecode(
      [
        for (final c in timed)
          SyncSource(id: c.path, camera: c.camera.isEmpty ? 'Other clips' : c.camera, startSeconds: c.startSeconds!, seconds: c.seconds),
      ],
      cameraOrder: camOrder,
    );
    notes.addAll(layout.notes);
    final first = timed.firstWhere((c) => !c.audioOnly);
    final seqFps = first.fps;
    audioFps = seqFps;
    final (seqTb, _) = _timebase(seqFps);
    final byPath = {for (final c in timed) c.path: c};
    final vTracks = <int, StringBuffer>{};
    final aTracks = <String, StringBuffer>{}; // "track:channel"
    final aOrder = <String>[];
    for (final pl in layout.placements) {
      final c = byPath[pl.source.id]!;
      final start = (pl.offsetSeconds * seqTb).round();
      final end = start + (c.seconds * seqTb).round();
      final rateFps = c.audioOnly ? seqFps : c.fps;
      final srcFrames = (c.seconds * _timebase(rateFps).$1).round();
      if (!c.audioOnly) {
        vTracks.putIfAbsent(pl.track, StringBuffer.new).write(clipItem(c, start, end, srcFrames, rateFps));
      }
      for (var ch = 0; ch < c.channels.clamp(0, 2); ch++) {
        final key = '${pl.track}:$ch';
        if (!aTracks.containsKey(key)) aOrder.add(key);
        aTracks.putIfAbsent(key, StringBuffer.new).write(clipItem(c, start, end, srcFrames, rateFps, audioTrack: ch + 1));
      }
    }
    aOrder.sort((a, b) {
      final ta = int.parse(a.split(':')[0]), tb = int.parse(b.split(':')[0]);
      return ta != tb ? ta.compareTo(tb) : a.compareTo(b);
    });
    final vXml = StringBuffer();
    for (final t in (vTracks.keys.toList()..sort())) {
      vXml.write('<track>${vTracks[t]}</track>');
    }
    final aXml = StringBuffer();
    for (final k in aOrder) {
      aXml.write('<track>${aTracks[k]}</track>');
    }
    final startTc = Timecode.fromFrames((layout.startSeconds * seqFps).round(), seqTb);
    sequences.write(sequence('All cameras, synced by timecode', seqFps, first.width, first.height,
        (layout.lengthSeconds * seqTb).round(), vXml.toString(), aXml.toString(),
        startTc: startTc));
    final untimed = {
      for (final c in good.where((c) => c.startSeconds == null)) c.camera.isEmpty ? 'Other clips' : c.camera,
    }..removeAll(timedSources);
    if (untimed.isNotEmpty) {
      notes.add('${untimed.join(', ')} had no timecode, so ${untimed.length == 1 ? 'it isn’t' : 'they aren’t'} '
          'on the synced timeline. ${untimed.length == 1 ? 'It has' : 'They have'} its own timeline.');
    }
    notes.insert(0, 'Lined up by timecode: ${layout.trackNames.where((t) => !t.contains(' (')).join(', ')}.');
  }

  // ---- One timeline per camera ---------------------------------------------
  for (final entry in byCam.entries) {
    final cam = entry.key;
    final list = entry.value;
    final seqFps = list.first.fps;
    final (seqTb, _) = _timebase(seqFps);
    var pos = 0;
    final vTrack = StringBuffer();
    final maxCh = list.fold<int>(0, (a, c) => c.channels > a ? c.channels : a).clamp(0, 2);
    final audioTracks = List.generate(maxCh, (_) => StringBuffer());
    for (final c in list) {
      final frames = (c.seconds * seqTb).round();
      final srcFrames = (c.seconds * _timebase(c.fps).$1).round();
      vTrack.write(clipItem(c, pos, pos + frames, srcFrames, c.fps));
      for (var t = 0; t < audioTracks.length && t < c.channels; t++) {
        audioTracks[t].write(clipItem(c, pos, pos + frames, srcFrames, c.fps, audioTrack: t + 1));
      }
      pos += frames;
    }
    final audio = StringBuffer();
    for (final t in audioTracks) {
      audio.write('<track>$t</track>');
    }
    final first = list.first;
    // Clips here are end to end, so this timeline has no start timecode of
    // its own; each clip still shows its camera timecode.
    sequences.write(sequence(cam, seqFps, first.width, first.height, pos, '<track>$vTrack</track>', audio.toString()));
  }

  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<!DOCTYPE xmeml>')
    ..writeln('<xmeml version="4">')
    ..writeln('<project><name>${_esc(title)}</name><children>')
    ..write(sequences)
    ..writeln('</children></project>')
    ..writeln('</xmeml>');
  return (xml: b.toString(), notes: notes);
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
