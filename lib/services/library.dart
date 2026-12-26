import 'dart:io';

import 'package:path/path.dart' as p;

import 'room.dart';
import 'scanner.dart';
import 'stats_store.dart';

/// One shoot folder made by the room screen:
///   <footage>/[course]/<preset folder>/YYYY-MM-DD CODE - Title
class Shoot {
  Shoot({
    required this.path,
    required this.date,
    required this.code,
    required this.title,
    required this.preset,
    required this.course,
  });

  final String path;
  final DateTime date;
  final String code;
  final String title;
  final String preset;
  final String course;

  bool summarised = false;
  int files = 0;
  int bytes = 0;
  int videos = 0;
  int photos = 0;
  int audio = 0;
  final List<String> cameras = [];
  final List<String> previewImages = []; // JPEG photos for the card
  OffloadRecord? record; // health + feedback from staff stats, if found

  String get name => p.basename(path);
  List<String> get warnings => record?.warnings ?? const [];
  bool get hasProblem => (record?.failed ?? 0) > 0;
  bool get needsLook => hasProblem || warnings.isNotEmpty;
}

/// "2026-12-10 ORANGE-FOX-42 - Title", optionally starting "Day 2 - " (By day layout).
final shootFolderRe = RegExp(r'^(?:Day \d+ - )?(\d{4})-(\d{2})-(\d{2}) ([A-Z]+-[A-Z]+-\d{2})(?: - (.*))?$');
final _shootRe = shootFolderRe;

const _typeFolders = {'video', 'photos', 'audio', '01 footage', '02 audio', '03 photos'};

/// The camera folder for a file inside a shoot, whatever the layout:
/// Video/Cam A/x → Cam A, Cam A/x → Cam A, x → ''.
String cameraOf(List<String> parts) {
  if (parts.length > 2 && _typeFolders.contains(parts.first.toLowerCase())) return parts[1];
  if (parts.length > 1 && !_typeFolders.contains(parts.first.toLowerCase())) return parts.first;
  return '';
}

List<Directory> _dirs(Directory d) {
  try {
    return d.listSync(followLinks: false).whereType<Directory>().where((e) {
      final n = p.basename(e.path);
      return !n.startsWith('.') && !n.startsWith('_'); // not hidden, not _Deleted
    }).toList();
  } catch (_) {
    return [];
  }
}

/// Finds every shoot folder (up to 3 levels down). Fast: only lists folders.
Future<List<Shoot>> findShoots(String root, List<OffloadRecord> records) async {
  final out = <Shoot>[];
  if (root.isEmpty || !Directory(root).existsSync()) return out;
  final presetByFolder = {for (final pr in Preset.values) pr.folder.toLowerCase(): pr.label};
  final byCode = {for (final r in records) if (r.code.isNotEmpty) r.code: r};

  void consider(Directory d, String parentName, String grandName) {
    final m = _shootRe.firstMatch(p.basename(d.path));
    if (m == null) return;
    final code = m.group(4)!;
    final apprentice = grandName.toLowerCase() == 'apprenticeships';
    final rec = byCode[code];
    out.add(Shoot(
      path: d.path,
      date: DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!)),
      code: code,
      title: m.group(5) ?? '',
      preset: apprentice
          ? 'Apprenticeship'
          : parentName.isEmpty
              ? (rec?.preset ?? '') // Simple layout: no preset folder, use the log
              : (presetByFolder[parentName.toLowerCase()] ?? parentName),
      course: apprentice ? parentName : (grandName.isEmpty && parentName.isEmpty ? (rec?.course ?? '') : grandName),
    )..record = rec);
  }

  final rootDir = Directory(root);
  for (final a in _dirs(rootDir)) {
    final an = p.basename(a.path);
    consider(a, '', '');
    for (final b in _dirs(a)) {
      final bn = p.basename(b.path);
      consider(b, an, '');
      for (final c in _dirs(b)) {
        consider(c, bn, an);
      }
    }
  }
  out.sort((x, y) {
    final c = y.date.compareTo(x.date);
    return c != 0 ? c : y.name.compareTo(x.name);
  });
  return out;
}

/// Counts files, sizes and cameras in a shoot (walks the folder once).
Future<void> summarise(Shoot s) async {
  if (s.summarised) return;
  var files = 0, bytes = 0, v = 0, ph = 0, a = 0;
  final cams = <String>{};
  final images = <String>[];
  try {
    await for (final e in Directory(s.path).list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: s.path);
      final parts = p.split(rel);
      if (parts.first.startsWith('_') || p.basename(e.path).startsWith('.')) continue;
      final k = kindOf(e.path);
      if (k == null) continue;
      files++;
      try {
        bytes += await e.length();
      } catch (_) {}
      final cam = cameraOf(parts);
      if (cam.isNotEmpty) cams.add(cam);
      switch (k.name) {
        case 'video':
          v++;
        case 'raw':
          ph++;
        case 'jpeg':
          ph++;
          if (images.length < 4) images.add(e.path);
        case 'audio':
          a++;
      }
    }
  } catch (_) {}
  s
    ..files = files
    ..bytes = bytes
    ..videos = v
    ..photos = ph
    ..audio = a
    ..summarised = true;
  s.cameras
    ..clear()
    ..addAll(cams);
  s.previewImages
    ..clear()
    ..addAll(images);
}

/// What the search box understood, shown as chips.
class LibraryQuery {
  final Set<String> presets = {};
  String? course;
  DateTime? from;
  DateTime? to;
  bool problems = false;
  String? warningWord; // "clipped", "no sound"…
  String? code;
  final List<String> words = [];
  final List<String> chips = [];

  bool get isEmpty => presets.isEmpty && course == null && from == null && !problems && code == null && words.isEmpty;

  bool matches(Shoot s) {
    if (presets.isNotEmpty && !presets.contains(s.preset)) return false;
    if (course != null && s.course.toLowerCase() != course!.toLowerCase()) return false;
    if (from != null && s.date.isBefore(from!)) return false;
    if (to != null && !s.date.isBefore(to!)) return false;
    if (problems && !s.needsLook) return false;
    if (warningWord != null && !s.warnings.any((w) => w.toLowerCase().contains(warningWord!))) return false;
    if (code != null && s.code != code) return false;
    final hay = '${s.code} ${s.title} ${s.course} ${s.preset} ${s.cameras.join(' ')} ${s.record?.room ?? ''}'.toLowerCase();
    for (final w in words) {
      if (!hay.contains(w)) return false;
    }
    return true;
  }
}

const _stop = {'with', 'from', 'the', 'in', 'and', 'of', 'all', 'shoots', 'shoot', 'anything', 'any', 'show', 'me', 'for', 'a', 'on', 'that', 'had', 'have', 'has', 'by'};

/// Turns "podcasts last week with problems" into filters.
LibraryQuery parseQuery(String text, List<String> courses, DateTime now) {
  final q = LibraryQuery();
  var t = ' ${text.toLowerCase().replaceAll(RegExp(r'[,.!?“”"]'), ' ')} ';
  final today = DateTime(now.year, now.month, now.day);
  final monday = today.subtract(Duration(days: today.weekday - 1));

  bool take(String phrase) {
    if (t.contains(' $phrase ')) {
      t = t.replaceFirst(' $phrase ', ' ');
      return true;
    }
    return false;
  }

  String d(DateTime x) => '${x.day}/${x.month}';

  // Code
  final codeM = RegExp(r'\b([a-z]+-[a-z]+-\d{2})\b').firstMatch(t);
  if (codeM != null) {
    q.code = codeM.group(1)!.toUpperCase();
    q.chips.add(q.code!);
    t = t.replaceFirst(codeM.group(1)!, ' ');
  }

  // Dates
  if (take('today')) {
    q.from = today;
    q.to = today.add(const Duration(days: 1));
    q.chips.add('Today');
  } else if (take('yesterday')) {
    q.from = today.subtract(const Duration(days: 1));
    q.to = today;
    q.chips.add('Yesterday');
  } else if (take('this week')) {
    q.from = monday;
    q.chips.add('This week');
  } else if (take('last week')) {
    q.from = monday.subtract(const Duration(days: 7));
    q.to = monday;
    q.chips.add('${d(q.from!)} – ${d(monday.subtract(const Duration(days: 1)))}');
  } else if (take('this month')) {
    q.from = DateTime(now.year, now.month, 1);
    q.chips.add('This month');
  } else if (take('last month')) {
    q.from = DateTime(now.year, now.month - 1, 1);
    q.to = DateTime(now.year, now.month, 1);
    q.chips.add('Last month');
  } else if (take('last 7 days') || take('past week')) {
    q.from = today.subtract(const Duration(days: 7));
    q.chips.add('Last 7 days');
  }

  // Problems
  if (take('clipped') || take('clipping')) {
    q.warningWord = 'clipped';
    q.chips.add('Clipped sound');
  } else if (take('no sound') || take('silent')) {
    q.warningWord = 'no sound';
    q.chips.add('No sound');
  }
  for (final w in ['problems', 'problem', 'warnings', 'warning', 'issues', 'issue', 'flagged', 'errors']) {
    if (take(w)) {
      q.problems = true;
    }
  }
  if (q.problems) q.chips.add('Has warnings');

  // Presets
  const presetWords = {
    'normal footage': 'Normal footage', 'normal': 'Normal footage',
    'podcasts': 'Podcast', 'podcast': 'Podcast',
    'interviews': 'Interview', 'interview': 'Interview',
    'events': 'Event', 'event': 'Event',
    'photos': 'Photos', 'photo': 'Photos', 'pictures': 'Photos',
    'short films': 'Short film', 'short film': 'Short film', 'films': 'Short film', 'film': 'Short film',
  };
  for (final e in presetWords.entries) {
    if (take(e.key) && q.presets.add(e.value)) q.chips.add(e.value);
  }

  // Course: every word of the course name (except "media") is in the text
  for (final c in courses) {
    final parts = c.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty && w != 'media').toList();
    if (parts.isNotEmpty && parts.every((w) => t.contains(' $w '))) {
      q.course = c;
      q.chips.add(c);
      for (final w in parts) {
        t = t.replaceFirst(' $w ', ' ');
      }
      t = t.replaceFirst(' media ', ' ');
      break;
    }
  }

  for (final w in t.split(RegExp(r'\s+'))) {
    if (w.isEmpty || _stop.contains(w)) continue;
    q.words.add(w);
    q.chips.add('“$w”');
  }
  return q;
}
