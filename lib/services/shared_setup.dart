// "Join the other Hopper computers" (1.16).
//
// Every set-up Hopper computer puts a small note about itself on the server,
// in Hopper's footage folder: ".hopper/computers/<name>.json" (its room name,
// what it's for, the last time it was on). No secrets there.
//
// The setup other computers can copy (staff PIN, courses, apprenticeship
// projects, folder layout, copying settings, look) is kept in the staff-only
// stats folder, in "hopper-setup.json". The server only says where that is.
// So joining is: pick the server folder, Hopper finds the others, and copies
// their setup in one go.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'settings.dart';

class HopperComputer {
  HopperComputer(
      {required this.id,
      required this.name,
      required this.type,
      required this.seen});
  final String id;
  final String name;

  /// 'room', 'apprentice' or 'staff'
  final String type;
  final DateTime seen;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'type': type, 'seen': seen.toIso8601String()};
  static HopperComputer? fromJson(Object? j) {
    if (j is! Map || j['name'] is! String) return null;
    return HopperComputer(
      id: '${j['id'] ?? j['name']}',
      name: j['name'] as String,
      type: '${j['type'] ?? 'room'}',
      seen: DateTime.tryParse('${j['seen']}') ?? DateTime(2000),
    );
  }
}

class FoundSetup {
  FoundSetup({required this.computers, required this.statsFolder, this.setup});
  final List<HopperComputer> computers;
  final String statsFolder;

  /// The shared setup, or null if the stats folder can't be read from here.
  final Map<String, dynamic>? setup;

  bool get any => computers.isNotEmpty;
}

class SharedSetup {
  static String get thisComputer =>
      Platform.localHostname.replaceAll(RegExp(r'[^\w\- ]'), '_');

  static String _dir(String server) => p.join(server, '.hopper');

  /// The fields other computers copy.
  static Map<String, dynamic> pick(Settings s) => {
        'staffPinHash': s.staffPinHash,
        'courses': s.courses,
        'projects': s.projects,
        'projectLayouts': s.projectLayouts,
        'courseLayout': s.courseLayout,
        'verify': s.verify,
        'skipDuplicates': s.skipDuplicates,
        'design': s.design,
        'keepLogsDays': s.keepLogsDays,
        'mediaFolder': s.mediaFolder,
        'videoFolder': s.videoFolder,
        'photosFolder': s.photosFolder,
        'audioFolder': s.audioFolder,
        'rawFolder': s.rawFolder,
        'jpegFolder': s.jpegFolder,
        'splitByCamera': s.splitByCamera,
        'splitByDay': s.splitByDay,
      };

  /// Copies a found setup into these settings (not saved; the caller saves).
  static void apply(Map<String, dynamic> j, Settings s,
      {required String statsFolder}) {
    T v<T>(String k, T d) => j[k] is T ? j[k] as T : d;
    List<String> l(String k, List<String> d) =>
        j[k] is List ? (j[k] as List).map((e) => '$e').toList() : d;
    s
      ..statsFolder = statsFolder.isEmpty ? s.statsFolder : statsFolder
      ..staffPinHash = v('staffPinHash', s.staffPinHash)
      ..courses = l('courses', s.courses)
      ..projects = l('projects', s.projects)
      ..courseLayout = v('courseLayout', s.courseLayout)
      ..verify = v('verify', s.verify)
      ..skipDuplicates = v('skipDuplicates', s.skipDuplicates)
      ..design = v('design', s.design) == 'pro' ? 'pro' : 'classic'
      ..keepLogsDays = v('keepLogsDays', s.keepLogsDays)
      ..mediaFolder = v('mediaFolder', s.mediaFolder)
      ..videoFolder = v('videoFolder', s.videoFolder)
      ..photosFolder = v('photosFolder', s.photosFolder)
      ..audioFolder = v('audioFolder', s.audioFolder)
      ..rawFolder = v('rawFolder', s.rawFolder)
      ..jpegFolder = v('jpegFolder', s.jpegFolder)
      ..splitByCamera = v('splitByCamera', s.splitByCamera)
      ..splitByDay = v('splitByDay', s.splitByDay);
    if (j['projectLayouts'] is Map) {
      s.projectLayouts = {
        for (final e in (j['projectLayouts'] as Map).entries)
          '${e.key}': '${e.value}'
      };
    }
  }

  /// What's on the server: the other computers, and their setup if readable.
  static FoundSetup find(String server, {String? except}) {
    final computers = <HopperComputer>[];
    var stats = '';
    try {
      final dir = Directory(p.join(_dir(server), 'computers'));
      if (dir.existsSync()) {
        for (final f in dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))) {
          try {
            final c = HopperComputer.fromJson(jsonDecode(f.readAsStringSync()));
            if (c != null && c.id != (except ?? thisComputer)) computers.add(c);
          } catch (_) {}
        }
      }
      final where = File(p.join(_dir(server), 'setup-where.json'));
      if (where.existsSync()) {
        final j = jsonDecode(where.readAsStringSync());
        if (j is Map && j['statsFolder'] is String) {
          stats = j['statsFolder'] as String;
        }
      }
    } catch (_) {}
    computers
        .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    Map<String, dynamic>? setup;
    if (stats.isNotEmpty) {
      try {
        final f = File(p.join(stats, 'hopper-setup.json'));
        if (f.existsSync()) {
          final j = jsonDecode(f.readAsStringSync());
          if (j is Map<String, dynamic>) setup = j;
        }
      } catch (_) {}
    }
    return FoundSetup(computers: computers, statsFolder: stats, setup: setup);
  }

  /// Says "this computer is here" on the server. Safe to call often.
  static void register(Settings s, {String? id}) {
    if (s.mainDestination.isEmpty || !s.setupDone) return;
    try {
      final dir = Directory(p.join(_dir(s.mainDestination), 'computers'))
        ..createSync(recursive: true);
      final me = HopperComputer(
        id: id ?? thisComputer,
        name: s.deviceMode == 'staff'
            ? 'Staff office ($thisComputer)'
            : s.roomName,
        type: s.deviceMode == 'staff'
            ? 'staff'
            : (s.apprenticePc ? 'apprentice' : 'room'),
        seen: DateTime.now(),
      );
      File(p.join(dir.path, '${me.id}.json'))
          .writeAsStringSync(jsonEncode(me.toJson()));
    } catch (_) {}
  }

  /// Shares this computer's setup for others to copy. Staff only (called
  /// when settings are saved behind the PIN, and at the end of setup).
  static void publish(Settings s) {
    if (s.mainDestination.isEmpty || s.statsFolder.isEmpty) return;
    try {
      Directory(_dir(s.mainDestination)).createSync(recursive: true);
      File(p.join(_dir(s.mainDestination), 'setup-where.json'))
          .writeAsStringSync(jsonEncode({'statsFolder': s.statsFolder}));
      Directory(s.statsFolder).createSync(recursive: true);
      final f = File(p.join(s.statsFolder, 'hopper-setup.json'));
      final tmp = File('${f.path}.tmp')
        ..writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert(pick(s)));
      tmp.renameSync(f.path);
    } catch (_) {}
  }
}
