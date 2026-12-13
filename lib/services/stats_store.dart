import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';
import 'settings.dart';
import 'updater.dart';

/// One finished offload, as staff mode sees it. No names, no file contents:
/// shoot code, course, preset, sizes, times and health results only.
/// Camera name for the shared logs. Students can type any name for a card,
/// which might be a person's name, so only Hopper's own names are logged.
String _logCamera(SourceCard c) {
  final ok = RegExp(r'^(Cam [A-Z]|Audio( \d+)?|Wide|Host|Guest|B-roll|Gimbal|Drone)$').hasMatch(c.label);
  final label = ok ? c.label : 'Camera';
  final model = c.model.isEmpty || c.model == 'Camera' ? '' : ' - ${c.model}';
  return '$label$model';
}

class OffloadRecord {
  OffloadRecord({
    required this.id,
    required this.room,
    required this.time,
    required this.code,
    required this.course,
    required this.preset,
    required this.cards,
    required this.files,
    required this.bytes,
    required this.seconds,
    required this.failed,
    required this.safe,
    required this.warnings,
    this.easy,
    this.cameras = const [],
  });

  final String id;
  final String room;
  final DateTime time;
  final String code;
  final String course;
  final String preset;
  final int cards;
  final int files;
  final int bytes;
  final int seconds;
  final int failed;
  final bool safe;
  final List<String> warnings;
  bool? easy;
  final List<String> cameras; // "Cam A - Sony FX30"… (no people)

  Map<String, dynamic> toJson() => {
        'id': id,
        'room': room,
        'time': time.toIso8601String(),
        'code': code,
        'course': course,
        'preset': preset,
        'cards': cards,
        'files': files,
        'bytes': bytes,
        'seconds': seconds,
        'failed': failed,
        'safe': safe,
        'warnings': warnings,
        'easy': easy,
        'cameras': cameras,
      };

  static OffloadRecord? fromJson(Map<String, dynamic> j) {
    try {
      return OffloadRecord(
        id: '${j['id']}',
        room: '${j['room'] ?? ''}',
        time: DateTime.parse('${j['time']}'),
        code: '${j['code'] ?? ''}',
        course: '${j['course'] ?? ''}',
        preset: '${j['preset'] ?? ''}',
        cards: (j['cards'] as num?)?.toInt() ?? 0,
        files: (j['files'] as num?)?.toInt() ?? 0,
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        seconds: (j['seconds'] as num?)?.toInt() ?? 0,
        failed: (j['failed'] as num?)?.toInt() ?? 0,
        safe: j['safe'] == true,
        warnings: (j['warnings'] as List? ?? []).map((e) => '$e').toList(),
        easy: j['easy'] is bool ? j['easy'] as bool : null,
        cameras: (j['cameras'] as List? ?? []).map((e) => '$e').toList(),
      );
    } catch (_) {
      return null;
    }
  }

  static OffloadRecord fromResult(OffloadResult r, String room) {
    final warnings = r.health.where((h) => !h.ok).map((h) => h.title).toList();
    final t = r.finished;
    return OffloadRecord(
      id: '${t.millisecondsSinceEpoch}_${safeId(room)}_${r.shootCode ?? 'classic'}',
      room: room,
      time: t,
      code: r.shootCode ?? '',
      course: r.course ?? '',
      preset: r.preset ?? 'Classic',
      cards: r.cards.length,
      files: r.copied,
      bytes: r.bytes,
      seconds: r.took.inSeconds,
      failed: r.failed + (r.cancelled ? 1 : 0),
      safe: r.safeToFormat,
      warnings: warnings,
      easy: r.feedbackEasy,
      cameras: [for (final c in r.cards) _logCamera(c)],
    );
  }
}

/// Live state of one room computer, written every few seconds.
class RoomStatus {
  RoomStatus({
    required this.room,
    required this.state,
    required this.updated,
    this.progress = 0,
    this.code = '',
    this.detail = '',
    this.version = appVersion,
    this.onAirSince,
    this.bookings = '',
    this.roomType = '',
    this.held = const [],
  });

  final String room;
  final String state; // idle, in use, copying, finished
  final DateTime updated;
  final double progress;
  final String code;
  final String detail;
  final String version;

  /// When this room went ON AIR, or null when it isn't. Hopper Board reads it.
  final DateTime? onAirSince;
  bool get onAir => onAirSince != null;

  /// The room's bookings text (one per line), so Board can show free/booked.
  final String bookings;

  /// 'ingest' or 'edit'.
  final String roomType;

  /// Shoot codes kept on this computer's holding folder, waiting for the server.
  final List<String> held;

  bool get offline => DateTime.now().difference(updated).inSeconds > 90;

  Map<String, dynamic> toJson() => {
        'room': room,
        'state': state,
        'updated': updated.toIso8601String(),
        'progress': progress,
        'code': code,
        'detail': detail,
        'version': version,
        'onAir': onAir,
        if (onAirSince != null) 'onAirSince': onAirSince!.toIso8601String(),
        'bookings': bookings,
        'roomType': roomType,
        if (held.isNotEmpty) 'held': held,
      };

  static RoomStatus? fromJson(Map<String, dynamic> j) {
    try {
      return RoomStatus(
        room: '${j['room']}',
        state: '${j['state']}',
        updated: DateTime.parse('${j['updated']}'),
        progress: (j['progress'] as num?)?.toDouble() ?? 0,
        code: '${j['code'] ?? ''}',
        detail: '${j['detail'] ?? ''}',
        version: '${j['version'] ?? ''}',
        onAirSince: j['onAir'] == true ? DateTime.tryParse('${j['onAirSince'] ?? ''}') : null,
        bookings: j['bookings'] is String ? j['bookings'] as String : '',
        roomType: j['roomType'] is String ? j['roomType'] as String : '',
        held: j['held'] is List ? [for (final c in j['held'] as List) '$c'] : const [],
      );
    } catch (_) {
      return null;
    }
  }
}

String safeId(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

/// Reads and writes the shared, staff-only stats folder on the college server.
/// Layout:  <folder>/rooms/<room>.json   <folder>/offloads/<id>.json
class StatsStore {
  StatsStore(this.settings);
  final Settings settings;

  String get folder => settings.statsFolder;
  bool get enabled => folder.isNotEmpty;

  Directory get _rooms => Directory(p.join(folder, 'rooms'));
  Directory get _offloads => Directory(p.join(folder, 'offloads'));
  Directory get _lookups => Directory(p.join(folder, 'lookups'));

  /// Logs a "find my footage" look-up. Codes and rooms only, never people.
  /// kind: 'found', 'not-found', 'locked', 'staff-showed'.
  Future<void> logLookup({required String room, required String kind, String code = ''}) async {
    if (!enabled) return;
    final now = DateTime.now();
    final id = '${now.millisecondsSinceEpoch}-${safeId(room)}';
    try {
      await _write(File(p.join(_lookups.path, '$id.json')), {
        'time': now.toIso8601String(),
        'room': room,
        'kind': kind,
        'code': code,
      });
    } catch (_) {}
  }

  /// How many look-ups were logged (for the trial report / dashboard).
  Future<Map<String, int>> lookupCounts() async {
    final out = <String, int>{};
    if (!enabled) return out;
    try {
      if (!await _lookups.exists()) return out;
      await for (final e in _lookups.list()) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await _readSmall(e)) as Map<String, dynamic>;
          final k = '${j['kind']}';
          out[k] = (out[k] ?? 0) + 1;
        } catch (_) {}
      }
    } catch (_) {}
    return out;
  }

  /// Writes atomically (temp file + rename) so a reader never sees half a file.
  /// Stats files are tiny. Anything big (or too many files) is skipped, so a
  /// junk file dropped in the stats folder can't freeze the staff dashboard.
  static const _maxStatsFile = 64 * 1024;

  Future<String> _readSmall(File f) async {
    if (await f.length() > _maxStatsFile) throw const FormatException('too big');
    return f.readAsString();
  }

  Future<void> _write(File f, Map<String, dynamic> json) async {
    final tmp = File('${f.path}.tmp');
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(jsonEncode(json));
    await tmp.rename(f.path);
  }

  Future<bool> writeStatus(RoomStatus s) async {
    if (!enabled) return false;
    try {
      await _write(File(p.join(_rooms.path, '${safeId(s.room)}.json')), s.toJson());
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Saves a record locally (for the room's own attract screen) and, if set
  /// up, in the shared folder for staff mode.
  Future<void> saveRecord(OffloadRecord r) async {
    await settings.saveLocalRecord(r.id, r.toJson());
    if (!enabled) return;
    try {
      await _write(File(p.join(_offloads.path, '${r.id}.json')), r.toJson());
    } catch (_) {}
  }

  Future<List<RoomStatus>> readStatuses() async {
    if (!enabled) return [];
    final out = <RoomStatus>[];
    try {
      if (!await _rooms.exists()) return out;
      var seen = 0;
      await for (final e in _rooms.list()) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        if (++seen > 500) break;
        try {
          final s = RoomStatus.fromJson(jsonDecode(await _readSmall(e)) as Map<String, dynamic>);
          if (s != null) out.add(s);
        } catch (_) {}
      }
    } catch (_) {}
    out.sort((a, b) => a.room.compareTo(b.room));
    return out;
  }

  Future<List<OffloadRecord>> readRecords() async {
    if (!enabled) return [];
    final out = <OffloadRecord>[];
    try {
      if (!await _offloads.exists()) return out;
      var seen = 0;
      await for (final e in _offloads.list()) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        if (++seen > 20000) break;
        try {
          final r = OffloadRecord.fromJson(jsonDecode(await _readSmall(e)) as Map<String, dynamic>);
          if (r != null) out.add(r);
        } catch (_) {}
      }
    } catch (_) {}
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  /// Logs keep codes, not people, and are deleted after [days] days.
  Future<void> cleanup(int days) async {
    if (!enabled) return;
    final cutoff = DateTime.now().subtract(Duration(days: days));
    for (final dir in [_offloads, _lookups]) {
      try {
        if (!await dir.exists()) continue;
        await for (final e in dir.list()) {
          if (e is File && (await e.lastModified()).isBefore(cutoff)) {
            try {
              await e.delete();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
  }

  /// Quick check used in Settings: can this computer use the folder?
  Future<String?> test() async {
    if (!enabled) return 'No folder chosen';
    try {
      final d = Directory(folder);
      if (!await d.exists()) return 'Folder not found';
      final f = File(p.join(folder, '.hopper_test_${DateTime.now().microsecondsSinceEpoch}'));
      await f.writeAsString('ok');
      await f.delete();
      return null;
    } catch (e) {
      return 'Can’t write there: $e';
    }
  }
}
