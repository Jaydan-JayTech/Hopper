import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/services/edit_project.dart';
import 'package:hopper/services/timecode.dart';
import 'package:xml/xml.dart';

// Real `ffmpeg -i` output (cut down) from a Sony XAVC clip and a Zoom WAV.
const sonyFfmpeg = '''
Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'C0001.MP4':
  Metadata:
    major_brand     : XAVC
    creation_time   : 2026-12-13T10:04:12.000000Z
  Duration: 00:01:05.04, start: 0.000000, bitrate: 101234 kb/s
  Stream #0:0[0x1](und): Video: h264 (High 4:2:2 Intra) (avc1 / 0x31637661), yuv422p10le(tv, bt709/bt709/arib-std-b67, progressive), 3840x2160 [SAR 1:1 DAR 16:9], 99830 kb/s, 25 fps, 25 tbr, 25k tbn (default)
  Stream #0:1[0x2](und): Audio: pcm_s16be (twos / 0x736F7774), 48000 Hz, stereo, s16, 1536 kb/s (default)
  Stream #0:2[0x3](und): Data: none (tmcd / 0x64636D74) (default)
    Metadata:
      handler_name    : Timed Metadata Media Handler
      timecode        : 10:04:12:05
''';

const zoomFfmpeg = '''
Input #0, wav, from 'ZOOM0001.WAV':
  Metadata:
    encoded_by      : ZOOM H5
    time_reference  : 1741440000
  Duration: 00:20:00.00, bitrate: 2304 kb/s
  Stream #0:0: Audio: pcm_s24le ([1][0][0][0] / 0x0001), 48000 Hz, stereo, s32 (24 bit), 2304 kb/s
''';

const sonyXml = '''<?xml version="1.0" encoding="UTF-8"?>
<NonRealTimeMeta xmlns="urn:schemas-professionalDisc:nonRealTimeMeta:ver.2.20">
  <Duration value="1626"/>
  <LtcChangeTable tcFps="25" halfStep="false">
    <LtcChange frameCount="0" value="05120410" status="increment"/>
    <LtcChange frameCount="1625" value="04130511" status="end"/>
  </LtcChangeTable>
</NonRealTimeMeta>''';

EditClip clip(String path, String cam,
    {double seconds = 10,
    double fps = 25,
    String? tc,
    bool audio = false,
    int? timeRef,
    int channels = 2}) {
  return EditClip(path, cam, audioOnly: audio)
    ..seconds = seconds
    ..fps = fps
    ..channels = channels
    ..timecode = tc == null ? null : Timecode.parse(tc)
    ..timeReference = timeRef;
}

void main() {
  group('Timecode', () {
    test('reads and writes', () {
      final tc = Timecode.parse('10:04:12:05')!;
      expect(tc.toString(), '10:04:12:05');
      expect(tc.toFrames(25), ((10 * 60 + 4) * 60 + 12) * 25 + 5);
      expect(Timecode.fromFrames(tc.toFrames(25), 25), tc);
      expect(Timecode.parse('01:00:00;00')!.dropFrame, isTrue);
      expect(Timecode.parse('nope'), isNull);
      expect(Timecode.parse('25:00:00:00'), isNull);
    });

    test('drop frame counts real frames', () {
      // One hour of 29.97 drop frame is 107,892 frames.
      expect(Timecode.parse('01:00:00;00')!.toFrames(30), 107892);
      // 00:01:00;02 is the first label after the skipped ;00 and ;01.
      expect(Timecode.parse('00:01:00;02')!.toFrames(30), 1800);
      expect(
          Timecode.parse('01:00:00;00')!.toSeconds(29.97), closeTo(3600, 0.01));
    });

    test('from FFmpeg output', () {
      expect(timecodeFromFfmpeg(sonyFfmpeg), Timecode.parse('10:04:12:05'));
      expect(timecodeFromFfmpeg('Duration: 00:00:10.00'), isNull);
      expect(timeReferenceFromFfmpeg(zoomFfmpeg), 1741440000);
      expect(timeReferenceFromFfmpeg('time_reference  : 0'), isNull);
    });

    test('from a Sony clip XML', () {
      expect(timecodeFromSonyXml(sonyXml), Timecode.parse('10:04:12:05'));
      expect(timecodeFromSonyXml('<x/>'), isNull);
      // Drop-frame flag (0x40) in the frames pair.
      expect(
          timecodeFromSonyXml(
              '<LtcChange frameCount="0" value="42000001" status="increment"/>'),
          const Timecode(1, 0, 0, 2, dropFrame: true));
    });
  });

  group('lining up by timecode', () {
    test('cameras that filmed together overlap; one that didn’t gets a note',
        () {
      final l = layOutByTimecode([
        SyncSource(id: 'a1', camera: 'Cam A', startSeconds: 1000, seconds: 60),
        SyncSource(id: 'b1', camera: 'Cam B', startSeconds: 1010, seconds: 60),
        SyncSource(id: 'c1', camera: 'Cam C', startSeconds: 5000, seconds: 30),
      ], cameraOrder: [
        'Cam A',
        'Cam B',
        'Cam C'
      ]);
      expect(l.trackNames, ['Cam A', 'Cam B', 'Cam C']);
      expect(l.startSeconds, 1000);
      expect(l.lengthSeconds, 4030);
      expect(l.placements.firstWhere((p) => p.source.id == 'b1').offsetSeconds,
          10);
      expect(l.notes.single, contains('Cam C never overlaps'));
    });

    test('clips with clashing timecode on one camera go on a second track', () {
      final l = layOutByTimecode([
        SyncSource(id: 'a1', camera: 'Cam A', startSeconds: 0, seconds: 100),
        SyncSource(id: 'a2', camera: 'Cam A', startSeconds: 50, seconds: 100),
        SyncSource(id: 'a3', camera: 'Cam A', startSeconds: 120, seconds: 10),
        SyncSource(id: 'b1', camera: 'Cam B', startSeconds: 0, seconds: 200),
      ]);
      expect(l.trackNames, ['Cam A', 'Cam A (2)', 'Cam B']);
      expect(l.placements.firstWhere((p) => p.source.id == 'a2').track, 1);
      expect(l.placements.firstWhere((p) => p.source.id == 'a3').track, 0);
      expect(l.notes.single, contains('overlapping timecode'));
    });
  });

  group('edit project', () {
    test('reads clip details and timecode from FFmpeg', () {
      final c = EditClip('/x/C0001.MP4', 'Cam A');
      expect(readProbe(c, sonyFfmpeg), isTrue);
      expect(c.width, 3840);
      expect(c.fps, 25);
      expect(c.channels, 2);
      expect(c.timecode.toString(), '10:04:12:05');
      final w = EditClip('/x/ZOOM0001.WAV', 'Audio', audioOnly: true);
      expect(readProbe(w, zoomFfmpeg), isTrue);
      expect(w.startSeconds, closeTo(36280, 0.001)); // 10:04:40
    });

    test('two cameras and a recorder: a synced timeline, lined up, valid XML',
        () {
      final out = buildEditProjectXml(title: 'Podcast & chat', clips: [
        clip('/s/Cam A/C0001.MP4', 'Cam A', seconds: 600, tc: '10:04:12:05'),
        clip('/s/Cam A/C0002.MP4', 'Cam A', seconds: 300, tc: '10:20:00:00'),
        clip('/s/Cam B/C0001.MP4', 'Cam B', seconds: 900, tc: '10:04:22:05'),
        clip('/s/Audio/ZOOM0001.WAV', 'Audio',
            seconds: 1200, audio: true, timeRef: 1741440000 - 48000 * 40),
      ]);
      final doc = XmlDocument.parse(out.xml); // throws if it isn't valid
      final seqs = doc.findAllElements('sequence').toList();
      expect(seqs.map((s) => s.getElement('name')!.innerText),
          ['All cameras, synced by timecode', 'Cam A', 'Cam B']);

      final synced = seqs.first;
      expect(synced.getElement('timecode')!.getElement('string')!.innerText,
          '10:04:00:00');
      final vTracks = synced
          .getElement('media')!
          .getElement('video')!
          .findElements('track')
          .toList();
      expect(vTracks.length, 2);
      int startOf(XmlElement track, String name) => int.parse(track
          .findElements('clipitem')
          .firstWhere((c) => c.getElement('name')!.innerText == name)
          .getElement('start')!
          .innerText);
      // Timeline starts at the recorder (10:04:00:00). Cam A is 12s 5f in, Cam B 22s 5f.
      expect(startOf(vTracks[0], 'C0001.MP4'), 12 * 25 + 5);
      expect(startOf(vTracks[1], 'C0001.MP4'), 22 * 25 + 5);
      expect(startOf(vTracks[0], 'C0002.MP4'), (16 * 60) * 25);
      // Audio: Cam A L/R, Cam B L/R, recorder L/R.
      final aTracks = synced
          .getElement('media')!
          .getElement('audio')!
          .findElements('track')
          .toList();
      expect(aTracks.length, 6);
      expect(startOf(aTracks[4], 'ZOOM0001.WAV'), 0);

      // Each clip keeps its own timecode.
      final camA = doc.findAllElements('file').firstWhere((f) =>
          f.getElement('pathurl')?.innerText.contains('Cam%20A/C0001') ??
          false);
      expect(camA.getElement('timecode')!.getElement('string')!.innerText,
          '10:04:12:05');
      final wav = doc
          .findAllElements('file')
          .firstWhere((f) => f.getElement('name')?.innerText == 'ZOOM0001.WAV');
      expect(wav.getElement('timecode')!.getElement('string')!.innerText,
          '10:04:00:00');
      expect(wav.getElement('media')!.getElement('video'), isNull);

      expect(out.notes.first, 'Lined up by timecode: Cam A, Cam B, Audio.');
      expect(out.xml, contains('Podcast &amp; chat'));
    });

    test('only one camera with timecode: no synced timeline, nothing claimed',
        () {
      final out = buildEditProjectXml(title: 'T', clips: [
        clip('/s/A/1.MP4', 'Cam A', tc: '10:00:00:00'),
        clip('/s/B/1.MP4', 'Cam B'),
      ]);
      final doc = XmlDocument.parse(out.xml);
      expect(
          doc
              .findAllElements('sequence')
              .map((s) => s.getElement('name')!.innerText),
          ['Cam A', 'Cam B']);
      expect(out.notes, isEmpty);
      // Per-camera timelines are end to end, so they have no start timecode.
      expect(
          doc.findAllElements('sequence').first.getElement('timecode'), isNull);
    });

    test('a camera without timecode keeps its own timeline and is mentioned',
        () {
      final out = buildEditProjectXml(title: 'T', clips: [
        clip('/s/A/1.MP4', 'Cam A', tc: '10:00:00:00'),
        clip('/s/B/1.MP4', 'Cam B', tc: '10:00:05:00'),
        clip('/s/GoPro/GX01.MP4', 'GoPro'),
      ]);
      XmlDocument.parse(out.xml);
      expect(
          out.notes.any((n) => n.startsWith('GoPro had no timecode')), isTrue);
      expect(out.xml, contains('<name>GoPro</name>'));
    });

    test('mixed frame rates line up by seconds', () {
      final out = buildEditProjectXml(title: 'T', clips: [
        clip('/s/A/1.MP4', 'Cam A', fps: 25, tc: '10:00:00:00'),
        clip('/s/B/1.MP4', 'Cam B', fps: 50, tc: '10:00:02:25'), // 2.5 s later
      ]);
      final doc = XmlDocument.parse(out.xml);
      final tracks = doc
          .findAllElements('sequence')
          .first
          .getElement('media')!
          .getElement('video')!
          .findElements('track')
          .toList();
      final b = tracks[1].findElements('clipitem').first;
      expect(int.parse(b.getElement('start')!.innerText), (2.5 * 25).round());
    });
  });
}
