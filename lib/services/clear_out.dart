// Server clear-out (1.16). Off until staff turn it on.
//
// Course shoots older than the time staff pick (counted from the day each
// shoot was copied) leave the server. They're not deleted for good: they go
// to "_Deleted/<day>/" in Hopper's folder for 30 days first, the same as
// Delete in Files, so staff can put them back.
//
// - Apprenticeship projects are never cleared.
// - Staff can mark a shoot "Keep" and it stays.
// - Find my footage warns students before a shoot goes ("going on …").
// - The staff dashboard lists what goes each week.
//
// The rules live on the server in ".hopper/clearout.json", so every Hopper
// computer shows the same warnings. Clearing runs on any Hopper computer
// with it turned on, once a day, with a lock so two don't clear at once.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'library.dart';

class ClearOutPolicy {
  ClearOutPolicy(
      {this.on = false,
      this.keepDays = 365,
      this.warnDays = 14,
      Set<String>? keep})
      : keep = keep ?? {};

  bool on;

  /// How long shoots stay, counted from the day they were copied.
  int keepDays;

  /// How long before a shoot goes Find my footage starts warning.
  int warnDays;

  /// Shoot codes staff marked "Keep".
  final Set<String> keep;

  Map<String, dynamic> toJson() => {
        'on': on,
        'keepDays': keepDays,
        'warnDays': warnDays,
        'keep': keep.toList()..sort()
      };

  static ClearOutPolicy fromJson(Object? j) {
    if (j is! Map) return ClearOutPolicy();
    int n(Object? v, int d) => v is int && v > 0 ? v : d;
    return ClearOutPolicy(
      on: j['on'] == true,
      keepDays: n(j['keepDays'], 365),
      warnDays: n(j['warnDays'], 14),
      keep: {if (j['keep'] is List) ...(j['keep'] as List).whereType<String>()},
    );
  }

  static String _file(String server) =>
      p.join(server, '.hopper', 'clearout.json');

  static ClearOutPolicy load(String server) {
    if (server.isEmpty) return ClearOutPolicy();
    try {
      final f = File(_file(server));
      if (!f.existsSync()) return ClearOutPolicy();
      return fromJson(jsonDecode(f.readAsStringSync()));
    } catch (_) {
      return ClearOutPolicy();
    }
  }

  void save(String server) {
    final f = File(_file(server));
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.tmp')
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(toJson()));
    tmp.renameSync(f.path);
  }

  /// "6 months", "1 year", "2 years", or "N days".
  static String describe(int days) => switch (days) {
        183 => '6 months',
        365 => '1 year',
        730 => '2 years',
        _ when days % 30 == 0 && days < 365 => '${days ~/ 30} months',
        _ => '$days days',
      };
}

class ClearOut {
  ClearOut(this.policy);
  final ClearOutPolicy policy;

  static bool isApprenticeship(Shoot s) => s.preset == 'Apprenticeship';

  /// Can this shoot ever be cleared? (Not apprenticeship, not kept.)
  bool clearable(Shoot s) =>
      !isApprenticeship(s) && !policy.keep.contains(s.code);

  /// The day this shoot leaves the server, or null if it never will.
  DateTime? leavesOn(Shoot s) {
    if (!policy.on || !clearable(s)) return null;
    return DateTime(s.date.year, s.date.month, s.date.day)
        .add(Duration(days: policy.keepDays));
  }

  /// For Find my footage: the day it goes, if that's within the warning time.
  DateTime? warning(Shoot s, DateTime now) {
    final d = leavesOn(s);
    if (d == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    return d.difference(today).inDays <= policy.warnDays ? d : null;
  }

  /// Shoots that are due now (their day has come).
  List<Shoot> due(List<Shoot> shoots, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return [
      for (final s in shoots)
        if (leavesOn(s) case final d? when !d.isAfter(today)) s,
    ];
  }

  /// Shoots going in the next [days] days (including any already due).
  List<Shoot> goingWithin(List<Shoot> shoots, DateTime now, int days) {
    final until =
        DateTime(now.year, now.month, now.day).add(Duration(days: days));
    final out = [
      for (final s in shoots)
        if (leavesOn(s) case final d? when d.isBefore(until)) s,
    ]..sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  /// Preview for staff before turning it on, whatever [policy.on] says:
  /// (shoots this month, shoots next month, bytes next month).
  static (int, int, int) preview(
      List<Shoot> shoots, int keepDays, Set<String> keep, DateTime now) {
    final c =
        ClearOut(ClearOutPolicy(on: true, keepDays: keepDays, keep: keep));
    final nextStart = DateTime(now.year, now.month + 1, 1);
    final nextEnd = DateTime(now.year, now.month + 2, 1);
    var thisMonth = 0, nextMonth = 0, nextBytes = 0;
    for (final s in shoots) {
      final d = c.leavesOn(s);
      if (d == null) continue;
      if (d.isBefore(nextStart)) {
        thisMonth++; // anything overdue counts as this month too
      } else if (d.isBefore(nextEnd)) {
        nextMonth++;
        nextBytes += s.bytes;
      }
    }
    return (thisMonth, nextMonth, nextBytes);
  }

  /// Moves every due shoot to "_Deleted/<today>/", keeping its folders.
  /// Returns how many moved. Safe to call from several computers: a lock
  /// file stops two at once, and a shoot already moved is skipped.
  int run(String server, List<Shoot> shoots, {DateTime? now}) {
    if (!policy.on || server.isEmpty) return 0;
    final today = now ?? DateTime.now();
    final lock = File(p.join(server, '.hopper', 'clearout.lock'));
    try {
      lock.parent.createSync(recursive: true);
      if (lock.existsSync() &&
          DateTime.now().difference(lock.lastModifiedSync()) <
              const Duration(hours: 1)) {
        return 0;
      }
      lock.writeAsStringSync(today.toIso8601String());
    } catch (_) {
      return 0;
    }
    var moved = 0;
    try {
      final day = '${today.year}-${_two(today.month)}-${_two(today.day)}';
      for (final s in due(shoots, today)) {
        final dir = Directory(s.path);
        if (!dir.existsSync()) continue;
        final rel = p.relative(s.path, from: server);
        if (rel.startsWith('..') || p.split(rel).first.startsWith('_')) {
          continue; // only shoots inside Hopper's folder
        }
        final target = p.join(server, '_Deleted', day, rel);
        if (Directory(target).existsSync()) continue;
        try {
          Directory(p.dirname(target)).createSync(recursive: true);
          dir.renameSync(target);
          moved++;
        } catch (_) {}
      }
    } finally {
      try {
        lock.deleteSync();
      } catch (_) {}
    }
    return moved;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// A CSV of what's going, for IT.
  String csv(List<Shoot> list) {
    final b = StringBuffer('Code,Course,Type,Copied,Leaves,Size (GB),Folder\n');
    String q(String v) => '"${v.replaceAll('"', '""')}"';
    String d(DateTime x) => '${x.year}-${_two(x.month)}-${_two(x.day)}';
    for (final s in list) {
      b.writeln([
        s.code,
        q(s.course),
        q(s.preset),
        d(s.date),
        leavesOn(s) == null ? '' : d(leavesOn(s)!),
        (s.bytes / 1e9).toStringAsFixed(1),
        q(s.path),
      ].join(','));
    }
    return b.toString();
  }
}
