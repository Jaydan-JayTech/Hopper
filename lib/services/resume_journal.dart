import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';

/// A note Hopper keeps while a copy is running, so that if the computer is
/// switched off or Hopper closes mid-copy, it can carry on next time with the
/// same shoot code and the same file names.
///
/// It holds no student details: just the shoot code, the folder, and which
/// file on which card goes where. It is deleted as soon as the copy finishes.
class ResumeJournal {
  ResumeJournal({
    required this.shootCode,
    required this.projectName,
    required this.destinations,
    required this.layout,
    required this.preset,
    required this.course,
    required this.started,
    required this.targets,
    this.held = false,
  });

  final String shootCode;
  final String projectName; // shoot folder, relative to the footage folder
  final List<String> destinations; // full shoot folders written to
  final String layout;
  final String preset;
  final String course;
  final DateTime started;
  final bool held; // copied to the holding folder because the server was down

  /// file key (see [keyFor]) → where it goes, relative to the shoot folder.
  final Map<String, String> targets;

  /// Identifies one file on one card, the same way after the card is put back in.
  static String keyFor(SourceCard card, MediaFile f) =>
      f.signature(card.volumeName);

  static ResumeJournal fromJobs({
    required String shootCode,
    required String projectName,
    required List<String> destinations,
    required String layout,
    required String preset,
    required String course,
    required List<SourceCard> cards,
    required List<CopyJob> jobs,
    bool held = false,
  }) {
    final targets = <String, String>{};
    for (final j in jobs) {
      final card = cardFor(cards, j.file);
      if (card != null) targets[keyFor(card, j.file)] = j.relativeTarget;
    }
    return ResumeJournal(
      shootCode: shootCode,
      projectName: projectName,
      destinations: destinations,
      layout: layout,
      preset: preset,
      course: course,
      started: DateTime.now(),
      targets: targets,
      held: held,
    );
  }

  /// The card a file (or a sidecar file) came from.
  static SourceCard? cardFor(List<SourceCard> cards, MediaFile f) {
    for (final c in cards) {
      if (c.files.contains(f) || c.files.any((m) => m.sidecars.contains(f))) {
        return c;
      }
    }
    return null;
  }

  /// Adds files from a card that joined while copying.
  void addJobs(List<SourceCard> cards, List<CopyJob> jobs) {
    for (final j in jobs) {
      final card = cardFor(cards, j.file);
      if (card != null) targets[keyFor(card, j.file)] = j.relativeTarget;
    }
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'shootCode': shootCode,
        'projectName': projectName,
        'destinations': destinations,
        'layout': layout,
        'preset': preset,
        'course': course,
        'started': started.toIso8601String(),
        'held': held,
        'targets': targets,
      };

  static ResumeJournal? fromJson(Map<String, dynamic> j) {
    try {
      final rel = j['projectName'] as String;
      // Never trust a path that climbs out of the footage folder.
      if (p.isAbsolute(rel) || p.split(rel).contains('..')) return null;
      final targets = <String, String>{};
      (j['targets'] as Map).forEach((k, v) {
        final t = v as String;
        if (!p.isAbsolute(t) && !p.split(t).contains('..')) {
          targets[k as String] = t;
        }
      });
      return ResumeJournal(
        shootCode: j['shootCode'] as String,
        projectName: rel,
        destinations: [for (final d in j['destinations'] as List) d as String],
        layout: j['layout'] as String? ?? 'organised',
        preset: j['preset'] as String? ?? '',
        course: j['course'] as String? ?? '',
        started:
            DateTime.tryParse(j['started'] as String? ?? '') ?? DateTime.now(),
        held: j['held'] as bool? ?? false,
        targets: targets,
      );
    } catch (_) {
      return null;
    }
  }

  // ---- Saving -------------------------------------------------------------

  static File fileIn(String dataDir) =>
      File(p.join(dataDir, 'unfinished-copy.json'));

  Future<void> save(String dataDir) async {
    try {
      final f = fileIn(dataDir);
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  static ResumeJournal? load(String dataDir) {
    try {
      final f = fileIn(dataDir);
      if (!f.existsSync()) return null;
      return fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static void clear(String dataDir) {
    try {
      final f = fileIn(dataDir);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  // ---- Carrying on ----------------------------------------------------------

  /// Puts freshly planned [jobs] back to where the unfinished copy was sending
  /// them. A file already fully copied (same size in every destination) is
  /// marked copied without copying it again; the checking step then reads the
  /// card and the copy to make sure they match. Returns how many were skipped.
  int applyTo(List<CopyJob> jobs, List<SourceCard> cards, List<String> roots) {
    var skipped = 0;
    for (final j in jobs) {
      final card = cardFor(cards, j.file);
      if (card == null) continue;
      final target = targets[keyFor(card, j.file)];
      if (target == null) continue;
      j.relativeTarget = target;
      final allThere = roots.every((r) {
        final f = File(p.join(r, target));
        return f.existsSync() && f.lengthSync() == j.size;
      });
      if (allThere) {
        j.status = FileStatus.copied;
        j.checksum = null; // worked out from the card when checking
        j.progress = 1;
        skipped++;
      }
    }
    return skipped;
  }
}
