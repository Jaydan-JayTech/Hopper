/// Timecode: reading it from clips, and lining cameras up by it.
///
/// Pure Dart, no files or FFmpeg, so it can all be tested.
library;

/// A start timecode like 10:04:12:05 (hours:minutes:seconds:frames).
/// [dropFrame] is the 29.97/59.94 "drop frame" kind, written with a ';'.
class Timecode {
  const Timecode(this.h, this.m, this.s, this.f, {this.dropFrame = false});

  final int h, m, s, f;
  final bool dropFrame;

  static final _re = RegExp(r'^(\d{1,2}):(\d{2}):(\d{2})([:;.])(\d{2,3})$');

  /// "10:04:12:05" or "10:04:12;05". Null when it isn't a timecode.
  static Timecode? parse(String text) {
    final m = _re.firstMatch(text.trim());
    if (m == null) return null;
    final tc = Timecode(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.parse(m.group(5)!),
      dropFrame: m.group(4) == ';',
    );
    if (tc.h > 23 || tc.m > 59 || tc.s > 59) return null;
    return tc;
  }

  /// Frames since midnight at [timebase] frames a second (25, 30, 50…).
  /// For drop frame, the labels that are skipped are taken out, so the
  /// number is the real count of frames.
  int toFrames(int timebase) {
    final ff = f.clamp(0, timebase - 1);
    final nominal = ((h * 60 + m) * 60 + s) * timebase + ff;
    if (!dropFrame || (timebase != 30 && timebase != 60)) return nominal;
    final drop = timebase == 30 ? 2 : 4;
    final totalMinutes = h * 60 + m;
    return nominal - drop * (totalMinutes - totalMinutes ~/ 10);
  }

  /// Seconds since midnight, for lining up clips with different frame rates.
  /// [fps] is the real rate (29.97 for drop frame 30).
  double toSeconds(double fps) {
    final tb = fps.round();
    return toFrames(tb) / (dropFrame ? tb * 1000 / 1001 : fps);
  }

  /// Back from frames since midnight (non drop frame).
  static Timecode fromFrames(int frames, int timebase) {
    final f = frames % timebase;
    final total = frames ~/ timebase;
    return Timecode((total ~/ 3600) % 24, (total ~/ 60) % 60, total % 60, f);
  }

  @override
  String toString() {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)}${dropFrame ? ';' : ':'}${two(f)}';
  }

  @override
  bool operator ==(Object other) =>
      other is Timecode &&
      other.h == h &&
      other.m == m &&
      other.s == s &&
      other.f == f &&
      other.dropFrame == dropFrame;

  @override
  int get hashCode => Object.hash(h, m, s, f, dropFrame);
}

/// The start timecode in `ffmpeg -i` output (MP4/MOV "tmcd", MXF, Sony XAVC…).
Timecode? timecodeFromFfmpeg(String stderr) {
  final m = RegExp(r'timecode\s*:\s*(\d{1,2}:\d{2}:\d{2}[:;.]\d{2,3})')
      .firstMatch(stderr);
  return m == null ? null : Timecode.parse(m.group(1)!);
}

/// A WAV recorder's start time (Broadcast WAV "time_reference"), in samples
/// since midnight. Zoom, Tascam, Sound Devices and Tentacle-synced recorders
/// write it.
int? timeReferenceFromFfmpeg(String stderr) {
  final m = RegExp(r'time_reference\s*:\s*(\d+)').firstMatch(stderr);
  final v = m == null ? null : int.tryParse(m.group(1)!);
  return v == null || v <= 0 ? null : v;
}

/// The start timecode from a Sony camera's clip XML (C0001M01.XML), e.g.
/// `<LtcChange frameCount="0" value="05120410" status="increment"/>`.
/// Sony writes it backwards in pairs: frames, seconds, minutes, hours.
/// The top bits of the frames pair can carry flags, so they are masked off.
Timecode? timecodeFromSonyXml(String xml) {
  final m =
      RegExp(r'<LtcChange[^>]*frameCount="0"[^>]*value="([0-9A-Fa-f]{8})"')
              .firstMatch(xml) ??
          RegExp(r'<LtcChange[^>]*value="([0-9A-Fa-f]{8})"[^>]*frameCount="0"')
              .firstMatch(xml);
  if (m == null) return null;
  final v = m.group(1)!;
  int bcd(String pair, int mask) {
    final b = int.parse(pair, radix: 16) & mask;
    return (b >> 4) * 10 + (b & 0x0F);
  }

  final f = bcd(v.substring(0, 2), 0x3F);
  final s = bcd(v.substring(2, 4), 0x7F);
  final min = bcd(v.substring(4, 6), 0x7F);
  final h = bcd(v.substring(6, 8), 0x3F);
  final drop = (int.parse(v.substring(0, 2), radix: 16) & 0x40) != 0;
  if (h > 23 || min > 59 || s > 59) return null;
  return Timecode(h, min, s, f, dropFrame: drop);
}

/// One clip (or recording) to put on the synced timeline.
class SyncSource {
  SyncSource(
      {required this.id,
      required this.camera,
      required this.startSeconds,
      required this.seconds});

  final String id; // the file path
  final String camera; // "Cam A", "Audio"…
  final double startSeconds; // since midnight, from timecode
  final double seconds; // length
  double get endSeconds => startSeconds + seconds;
}

/// Where a clip goes on the synced timeline.
class SyncPlacement {
  SyncPlacement(this.source, this.track, this.offsetSeconds);
  final SyncSource source;
  final int track; // 0-based, one or more per camera
  final double offsetSeconds; // from the start of the timeline
}

class SyncLayout {
  SyncLayout(this.placements, this.trackNames, this.startSeconds,
      this.lengthSeconds, this.notes);
  final List<SyncPlacement> placements;
  final List<String> trackNames; // track index → camera
  final double startSeconds; // the timeline's start, since midnight
  final double lengthSeconds;
  final List<String> notes; // things the editor should know
}

/// Lines clips up by timecode: each camera gets its own track (a second one if
/// its clips overlap, which happens when timecode was set wrong), cameras in
/// the order given. Adds a note for any camera whose recordings never overlap
/// another camera's, as that usually means its timecode wasn't synced.
SyncLayout layOutByTimecode(List<SyncSource> sources,
    {List<String> cameraOrder = const []}) {
  final cams = <String>[
    for (final c in cameraOrder)
      if (sources.any((s) => s.camera == c)) c,
    for (final s in sources)
      if (!cameraOrder.contains(s.camera)) s.camera,
  ];
  final camList = <String>[];
  for (final c in cams) {
    if (!camList.contains(c)) camList.add(c);
  }
  if (sources.isEmpty) return SyncLayout(const [], const [], 0, 0, const []);

  final start =
      sources.map((s) => s.startSeconds).reduce((a, b) => a < b ? a : b);
  final end = sources.map((s) => s.endSeconds).reduce((a, b) => a > b ? a : b);
  final placements = <SyncPlacement>[];
  final trackNames = <String>[];
  final notes = <String>[];

  for (final cam in camList) {
    final list = sources.where((s) => s.camera == cam).toList()
      ..sort((a, b) => a.startSeconds.compareTo(b.startSeconds));
    // Fill this camera's tracks: a clip goes on the first one it fits on.
    final trackEnds = <double>[];
    final firstTrack = trackNames.length;
    for (final s in list) {
      var t = trackEnds.indexWhere((e) => s.startSeconds >= e - 0.001);
      if (t == -1) {
        trackEnds.add(0);
        t = trackEnds.length - 1;
      }
      trackEnds[t] = s.endSeconds;
      placements.add(SyncPlacement(s, firstTrack + t, s.startSeconds - start));
    }
    for (var i = 0; i < trackEnds.length; i++) {
      trackNames.add(i == 0 ? cam : '$cam (${i + 1})');
    }
    if (trackEnds.length > 1) {
      notes.add(
          '$cam has clips with overlapping timecode, so some are on a second track. '
          'Its timecode may have been reset during the shoot.');
    }
  }

  if (camList.length > 1) {
    for (final cam in camList) {
      final mine = sources.where((s) => s.camera == cam);
      final others = sources.where((s) => s.camera != cam);
      final overlaps = mine.any((a) => others.any((b) =>
          a.startSeconds < b.endSeconds && b.startSeconds < a.endSeconds));
      if (!overlaps) {
        notes.add(
            '$cam never overlaps the other cameras by timecode. If they were filming at the same time, '
            'its timecode probably wasn’t synced, so line it up by sound instead.');
      }
    }
  }

  return SyncLayout(placements, trackNames, start, end - start, notes);
}
