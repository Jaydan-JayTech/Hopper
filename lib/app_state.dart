import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'models.dart';
import 'services/media_info.dart';
import 'services/offload.dart';
import 'services/planner.dart';
import 'services/report.dart';
import 'services/scanner.dart';
import 'services/settings.dart';
import 'services/system.dart';
import 'services/updater.dart';

enum Stage { setup, copying, report }

enum ClipFilter { all, video, raw, jpeg, audio, already }

/// The one place that holds what's happening in the app.
class AppState extends ChangeNotifier {
  AppState(this.settings) {
    settings.addListener(notifyListeners);
    updater.addListener(notifyListeners);
  }

  final Settings settings;
  final Updater updater = Updater();

  Stage stage = Stage.setup;
  final List<SourceCard> cards = [];
  SourceCard? selected;
  ClipFilter filter = ClipFilter.all;

  ProjectMode projectMode = ProjectMode.newProject;
  String projectName = '';
  String existingProjectPath = '';
  int day = 1;
  bool useBackup = true;

  (int, int)? mainSpace;
  (int, int)? backupSpace;

  List<CopyJob> plan = [];
  Set<String> _history = {};
  OffloadRunner? runner;
  OffloadResult? result;
  String? message; // one-line notice shown in the UI

  Timer? _poll;
  final Set<String> _dismissed = {}; // ejected or removed cards
  final List<SourceCard> _manual = [];

  Future<void> start() async {
    _history = settings.loadHistory();
    projectName = _defaultProjectName();
    unawaited(refreshSpace());
    await pollCards();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      if (stage != Stage.copying) pollCards();
    });
    // Look for a new version a few seconds after opening, then every 6 hours.
    Timer(const Duration(seconds: 4), updater.check);
    Timer.periodic(const Duration(hours: 6), (_) {
      if (stage != Stage.copying) updater.check();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  String _defaultProjectName() =>
      settings.datePrefix ? '${formatDate(DateTime.now(), settings.dateFormat)} ' : '';

  void notify() => notifyListeners();

  // ---------- Cards ----------

  Future<void> pollCards() async {
    final vols = await SystemTools.listVolumes();
    final paths = vols.map((v) => v.path).toSet();
    var changed = false;

    // Removed cards
    cards.removeWhere((c) {
      final gone = !c.isManualFolder && !paths.contains(c.path);
      if (gone) changed = true;
      return gone;
    });
    _dismissed.removeWhere((d) => !paths.contains(d));

    // Destinations should never show up as cards.
    final destRoots = {settings.mainDestination, settings.backupDestination}.where((d) => d.isNotEmpty);

    for (final v in vols) {
      if (cards.any((c) => c.path == v.path) || _dismissed.contains(v.path)) continue;
      if (destRoots.any((d) => p.isWithin(v.path, d) || p.equals(v.path, d))) continue;
      if (!looksLikeCard(v.path)) continue;
      final card = SourceCard(path: v.path, volumeName: v.name);
      cards.add(card);
      changed = true;
      unawaited(_loadCard(card));
      if (selected == null || (settings.autoSelectNewCard && stage == Stage.setup)) {
        selected = card;
      }
    }
    for (final m in _manual) {
      if (!cards.contains(m)) cards.add(m);
    }
    if (selected != null && !cards.contains(selected)) {
      selected = cards.isEmpty ? null : cards.first;
      changed = true;
    }
    if (selected == null && cards.isNotEmpty) {
      selected = cards.first;
      changed = true;
    }
    if (changed) {
      _replan();
      notifyListeners();
    }
  }

  Future<void> addFolderAsCard(String path) async {
    final card = SourceCard(path: path, volumeName: p.basename(path), isManualFolder: true);
    _manual.add(card);
    cards.add(card);
    selected = card;
    notifyListeners();
    await _loadCard(card);
  }

  void removeManual(SourceCard c) {
    _manual.remove(c);
    cards.remove(c);
    if (selected == c) selected = cards.isEmpty ? null : cards.first;
    _replan();
    notifyListeners();
  }

  Future<void> _loadCard(SourceCard card) async {
    try {
      await scanCard(card);
    } catch (e) {
      card.scanning = false;
      card.scanError = '$e';
    }
    final space = await SystemTools.diskSpace(card.path);
    if (space != null) {
      card.totalBytes = space.$1;
      card.freeBytes = space.$2;
    }
    card.safeToFormat =
        card.files.isNotEmpty && card.files.every((f) => _history.contains(f.signature(card.volumeName)));
    if (projectMode == ProjectMode.existing && existingProjectPath.isNotEmpty && card == selected) {
      day = suggestDay(existingProjectPath, settings, card.cameraName);
    }
    _replan();
    notifyListeners();
    unawaited(MediaInfo.enrich(card, notifyListeners, () => cards.contains(card)));
  }

  void selectCard(SourceCard c) {
    selected = c;
    filter = ClipFilter.all;
    if (projectMode == ProjectMode.existing && existingProjectPath.isNotEmpty) {
      day = suggestDay(existingProjectPath, settings, c.cameraName);
    }
    _replan();
    notifyListeners();
  }

  void setCameraName(String name) {
    final c = selected;
    if (c == null) return;
    c.cameraName = name.trim().isEmpty ? c.brand : name.trim();
    _replan();
    notifyListeners();
  }

  // ---------- Clips ----------

  List<MediaFile> get visibleFiles {
    final c = selected;
    if (c == null) return [];
    return c.files.where((f) => switch (filter) {
          ClipFilter.all => true,
          ClipFilter.video => f.kind == MediaKind.video,
          ClipFilter.raw => f.kind == MediaKind.raw,
          ClipFilter.jpeg => f.kind == MediaKind.jpeg,
          ClipFilter.audio => f.kind == MediaKind.audio,
          ClipFilter.already => f.alreadyCopied,
        }).toList();
  }

  int filterCount(ClipFilter f) {
    final c = selected;
    if (c == null) return 0;
    return switch (f) {
      ClipFilter.all => c.files.length,
      ClipFilter.video => c.countOf(MediaKind.video),
      ClipFilter.raw => c.countOf(MediaKind.raw),
      ClipFilter.jpeg => c.countOf(MediaKind.jpeg),
      ClipFilter.audio => c.countOf(MediaKind.audio),
      ClipFilter.already => c.files.where((x) => x.alreadyCopied).length,
    };
  }

  void setFilter(ClipFilter f) {
    filter = f;
    notifyListeners();
  }

  void toggleFile(MediaFile f) {
    f.selected = !f.selected;
    _replan();
    notifyListeners();
  }

  void selectVisible(bool value) {
    for (final f in visibleFiles) {
      f.selected = value;
    }
    _replan();
    notifyListeners();
  }

  bool get allVisibleSelected => visibleFiles.isNotEmpty && visibleFiles.every((f) => f.selected);

  // ---------- Project + destinations ----------

  String get projectFolderName => projectMode == ProjectMode.existing
      ? (existingProjectPath.isEmpty ? '' : p.basename(existingProjectPath))
      : safeName(projectName);

  String? get mainProjectRoot {
    if (projectMode == ProjectMode.existing) {
      return existingProjectPath.isEmpty ? null : existingProjectPath;
    }
    if (settings.mainDestination.isEmpty || projectFolderName.isEmpty) return null;
    return p.join(settings.mainDestination, projectFolderName);
  }

  String? get backupProjectRoot {
    if (!useBackup || settings.backupDestination.isEmpty || projectFolderName.isEmpty) return null;
    return p.join(settings.backupDestination, projectFolderName);
  }

  void setProjectMode(ProjectMode m) {
    projectMode = m;
    if (m == ProjectMode.newProject) {
      day = 1;
    } else if (existingProjectPath.isNotEmpty) {
      day = suggestDay(existingProjectPath, settings, selected?.cameraName ?? '');
    }
    _replan();
    unawaited(refreshSpace());
    notifyListeners();
  }

  void setProjectName(String name) {
    projectName = name;
    _replan();
    notifyListeners();
  }

  void setExistingProject(String path) {
    existingProjectPath = path;
    projectMode = ProjectMode.existing;
    day = suggestDay(path, settings, selected?.cameraName ?? '');
    _replan();
    unawaited(refreshSpace());
    notifyListeners();
  }

  void setDay(int d) {
    day = d.clamp(1, 99);
    _replan();
    notifyListeners();
  }

  void setMainDestination(String path) {
    settings.update((s) => s.mainDestination = path);
    _replan();
    unawaited(refreshSpace());
    notifyListeners();
  }

  void setBackupDestination(String path) {
    settings.update((s) => s.backupDestination = path);
    useBackup = path.isNotEmpty;
    _replan();
    unawaited(refreshSpace());
    notifyListeners();
  }

  void setUseBackup(bool v) {
    useBackup = v;
    notifyListeners();
  }

  Future<void> refreshSpace() async {
    final main = mainProjectRoot != null ? _existingParent(mainProjectRoot!) : settings.mainDestination;
    mainSpace = main.isEmpty ? null : await SystemTools.diskSpace(main);
    final b = settings.backupDestination;
    backupSpace = b.isEmpty ? null : await SystemTools.diskSpace(b);
    notifyListeners();
  }

  String _existingParent(String path) {
    var cur = path;
    while (!Directory(cur).existsSync()) {
      final parent = p.dirname(cur);
      if (parent == cur) return path;
      cur = parent;
    }
    return cur;
  }

  void onSettingsChanged() {
    _replan();
    notifyListeners();
  }

  void _replan() {
    final c = selected;
    final root = mainProjectRoot;
    if (c == null || c.scanning || root == null) {
      plan = [];
      return;
    }
    plan = planJobs(
      card: c,
      projectRootMain: root,
      projectName: projectFolderName.replaceFirst(RegExp(r'^\d\d-\d\d-\d{4}\s*'), ''),
      day: day,
      s: settings,
      history: _history,
    );
  }

  List<CopyJob> get jobsToRun =>
      plan.where((j) => !(settings.skipDuplicates && j.file.alreadyCopied)).toList();

  int get planBytes => jobsToRun.fold(0, (a, j) => a + j.size);
  int get planFiles => jobsToRun.where((j) => j.sidecarOf == null).length;

  /// Why the Start button is disabled, or null if ready.
  String? get blocker {
    final c = selected;
    if (c == null) return 'Plug in a card to start';
    if (c.scanning) return 'Reading the card…';
    if (c.files.isEmpty) return 'No photos, video or audio found on this card';
    if (projectMode == ProjectMode.newProject && settings.mainDestination.isEmpty) {
      return 'Choose where to save';
    }
    if (projectMode == ProjectMode.newProject && safeName(projectName).isEmpty) return 'Give the project a name';
    if (projectMode == ProjectMode.existing && existingProjectPath.isEmpty) return 'Choose the project folder';
    if (plan.isEmpty) return 'Pick at least one file';
    if (jobsToRun.where((j) => j.sidecarOf == null).isEmpty) return 'Everything selected is already copied';
    final space = mainSpace;
    if (space != null && space.$2 < planBytes) return 'Not enough space on the main drive';
    final bspace = backupSpace;
    if (backupProjectRoot != null && bspace != null && bspace.$2 < planBytes) {
      return 'Not enough space on the backup drive';
    }
    return null;
  }

  Duration? get estimate {
    if (planBytes == 0) return null;
    const assumed = 150 * 1000 * 1000; // conservative SD card speed
    final secs = planBytes / assumed * (settings.verify ? 1.6 : 1);
    return Duration(seconds: secs.round());
  }

  // ---------- Offload ----------

  Future<void> startOffload() async {
    final c = selected;
    final main = mainProjectRoot;
    if (c == null || main == null || blocker != null) return;

    final roots = [main, if (backupProjectRoot != null) backupProjectRoot!];
    // New projects get the full template folder set.
    if (projectMode == ProjectMode.newProject) {
      for (final r in roots) {
        for (final f in settings.newProjectFolders) {
          if (f.trim().isEmpty) continue;
          try {
            Directory(p.join(r, safeName(f))).createSync(recursive: true);
          } catch (_) {}
        }
      }
    }

    final jobs = plan;
    for (final j in jobs) {
      j.status = (settings.skipDuplicates && j.file.alreadyCopied) ? FileStatus.skipped : FileStatus.waiting;
      j.progress = 0;
      j.error = null;
    }
    // Sidecars follow their clip.
    for (final j in jobs) {
      if (j.sidecarOf != null && j.sidecarOf!.status == FileStatus.skipped) j.status = FileStatus.skipped;
    }

    final r = OffloadRunner(
      jobs: jobs,
      projectRoots: roots,
      verify: settings.verify,
      makeProxies: settings.makeProxies,
      onChange: notifyListeners,
    );
    runner = r;
    stage = Stage.copying;
    notifyListeners();

    await r.run();

    final res = OffloadResult(
      card: c,
      projectName: projectFolderName,
      destinations: roots,
      jobs: jobs,
      started: r.started,
      finished: DateTime.now(),
      verified: settings.verify,
      cancelled: r.cancelled,
    );
    try {
      await writeReports(res);
    } catch (_) {}

    if (res.verified && !res.cancelled) {
      final sigs = jobs
          .where((j) => j.status == FileStatus.done || j.status == FileStatus.skipped)
          .map((j) => j.file.signature(c.volumeName))
          .toList();
      await settings.addHistory(sigs);
      _history.addAll(sigs);
    }
    c.safeToFormat = c.files.isNotEmpty && c.files.every((f) => _history.contains(f.signature(c.volumeName)));

    if (settings.sounds) {
      unawaited(res.failed > 0 ? SystemTools.playErrorSound() : SystemTools.playDoneSound());
    }
    result = res;
    stage = Stage.report;
    notifyListeners();
  }

  Future<String?> ejectCard(SourceCard c) async {
    final err = await SystemTools.eject(c.path);
    if (err == null) {
      _dismissed.add(c.path);
      cards.remove(c);
      if (selected == c) selected = cards.isEmpty ? null : cards.first;
      _replan();
      notifyListeners();
    }
    return err;
  }

  /// Cards still waiting to be offloaded (for "next card" on the report).
  List<SourceCard> get waitingCards =>
      cards.where((c) => c != result?.card && !c.safeToFormat && c.files.isNotEmpty).toList();

  void backToStart({SourceCard? next}) {
    stage = Stage.setup;
    runner = null;
    if (next != null) selected = next;
    if (selected != null) {
      for (final f in selected!.files) {
        f.selected = true;
      }
    }
    if (projectMode == ProjectMode.existing && existingProjectPath.isNotEmpty) {
      day = suggestDay(existingProjectPath, settings, selected?.cameraName ?? '');
    }
    _replan();
    unawaited(refreshSpace());
    notifyListeners();
  }

  /// "Start next card": keep the same project, go straight to copying.
  Future<void> offloadNext(SourceCard next) async {
    backToStart(next: next);
    if (blocker == null) await startOffload();
  }
}
