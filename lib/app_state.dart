import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'models.dart';
import 'services/ffmpeg_installer.dart';
import 'services/edit_project.dart';
import 'services/find.dart';
import 'services/health.dart';
import 'services/library.dart';
import 'services/media_info.dart';
import 'services/offload.dart';
import 'services/planner.dart';
import 'services/report.dart';
import 'services/room.dart';
import 'services/scanner.dart';
import 'services/settings.dart';
import 'services/stats_store.dart';
import 'services/system.dart';
import 'services/updater.dart';

enum Stage { setup, copying, report }

enum ClipFilter { all, video, raw, jpeg, audio, already }

enum RoomStep { cards, what }

/// The one place that holds what's happening in the app.
class AppState extends ChangeNotifier {
  AppState(this.settings) {
    settings.addListener(notifyListeners);
    updater.addListener(notifyListeners);
    ffmpeg.addListener(notifyListeners);
  }

  final FfmpegInstaller ffmpeg = FfmpegInstaller();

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
    preset = enabledPresets.first;
    projectName = _defaultProjectName();
    unawaited(refreshSpace());
    await pollCards();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      if (stage != Stage.copying || isRoom) pollCards();
    });
    // Room computers tell staff mode what they're doing every few seconds.
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) => _sendHeartbeat());
    unawaited(stats.cleanup(settings.keepLogsDays));
    _noteVersion();
    unawaited(ffmpeg.refresh());
    // Updates: check soon after opening, then every 10 minutes decide what to do.
    Timer(const Duration(seconds: 4), _updateTick);
    Timer.periodic(const Duration(minutes: 10), (_) => _updateTick());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _heartbeat?.cancel();
    super.dispose();
  }

  String _defaultProjectName() =>
      settings.datePrefix ? '${formatDate(DateTime.now(), settings.dateFormat)} ' : '';

  void notify() => notifyListeners();

  // ---------- Cards ----------

  Future<void> pollCards() async {
    final vols = await SystemTools.listVolumes(includePlainFolders: settings.showTestFolders);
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
    if (!roomHasCards && stage == Stage.setup && continuing == null) roomStep = RoomStep.cards;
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

  /// Drives a student may add a folder from: plugged-in drives only, never
  /// the server, the backup or this computer's own disk.
  Future<List<Volume>> pluggedInDrives() async {
    final skip = {settings.mainDestination, settings.backupDestination, settings.statsFolder}.where((d) => d.isNotEmpty);
    final out = <Volume>[];
    for (final v in await SystemTools.listVolumes(includePlainFolders: settings.showTestFolders)) {
      if (skip.any((d) => p.isWithin(v.path, d) || p.equals(v.path, d))) continue;
      out.add(v);
    }
    return out;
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
    _nameCard(card);
    card.hopperCode = await _readCardCode(card);
    _maybeAddToRunningShoot(card);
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
      cards: [c],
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

  // =====================================================================
  // Room mode (students) – one shoot = every card in the slots.
  // =====================================================================

  late final StatsStore stats = StatsStore(settings);

  // ---------- Updates ----------

  bool get _idle => stage == Stage.setup && cards.isEmpty;

  Future<void> _updateTick() async {
    updater.beta = settings.betaUpdates;
    updater.undoBadUpdate = settings.undoBadUpdate;
    if (settings.updateMode == 'off' || stage == Stage.copying) return;
    final last = updater.lastChecked;
    if (last == null || DateTime.now().difference(last).inHours >= 6) {
      await updater.check();
    }
    if (settings.updateMode == 'auto' &&
        updater.available != null &&
        _idle &&
        settings.inUpdateWindow(DateTime.now())) {
      await updater.downloadAndInstall();
    }
  }

  Future<void> checkForUpdatesNow() async {
    updater.beta = settings.betaUpdates;
    updater.undoBadUpdate = settings.undoBadUpdate;
    await updater.check();
  }

  void _noteVersion() {
    if (settings.lastSeenVersion.isEmpty) {
      settings.update((s) => s.lastSeenVersion = appVersion);
    } else if (settings.lastSeenVersion != appVersion) {
      final until = DateTime.now().add(const Duration(hours: 24)).toIso8601String();
      settings.update((s) {
        s.lastSeenVersion = appVersion;
        s.whatsNewUntil = until;
      });
    }
  }

  /// "Updated to 1.2.0 · What's new" on the room screen for a day after an update.
  bool get showWhatsNewNote {
    if (!settings.showWhatsNew) return false;
    final until = DateTime.tryParse(settings.whatsNewUntil);
    return until != null && DateTime.now().isBefore(until);
  }

  String get releasePageUrl => 'https://github.com/$githubRepo/releases/tag/v$appVersion';

  List<Preset> get enabledPresets {
    final list = Preset.values.where((p) => settings.presets.contains(p.label)).toList();
    return list.isEmpty ? [Preset.normal] : list;
  }
  Timer? _heartbeat;

  bool get isRoom => settings.deviceMode == 'room';
  bool get isStaffMode => settings.deviceMode == 'staff';

  /// On a room computer, staff can unlock the classic screens or the dashboard.
  bool staffUnlocked = false;
  bool showDashboard = false;

  RoomStep roomStep = RoomStep.cards;

  // Who it's for: 'course', 'project' (apprenticeships) or 'none'
  String audience = 'course';
  String project = '';

  // Continuing a finished shoot ("Add another card to this shoot")
  OffloadResult? continuing;
  final Set<SourceCard> _doneCards = {};

  // A card that joined while copying (for the banner)
  SourceCard? justAdded;
  List<SourceCard> _shootCards = [];
  List<String> _shootRoots = [];
  String _shootLayout = 'organised';

  static const camColors = {
    'Cam A': 0xFF3D6FD9, 'Cam B': 0xFF1F7A4D, 'Cam C': 0xFFB5459B, 'Cam D': 0xFF1F8A8A,
    'Cam E': 0xFF8A6D1F, 'Audio': 0xFFFF6B2C,
  };

  int colorFor(SourceCard c) => camColors[c.label] ?? (c.isAudioOnly ? 0xFFFF6B2C : 0xFF16130F);

  /// Cam A, Cam B… in the order cards went in; Audio for recorders.
  /// A card seen before gets the same name again (if it's free).
  void _nameCard(SourceCard card) {
    if (card.files.isEmpty) return;
    final taken = cards.where((c) => c != card).map((c) => c.label).toSet();
    final saved = settings.cardNames[card.identity];
    if (saved != null && !taken.contains(saved)) {
      card.label = saved;
      card.remembered = true;
      return;
    }
    if (card.isAudioOnly) {
      var n = 1;
      var name = 'Audio';
      while (taken.contains(name)) {
        n++;
        name = 'Audio $n';
      }
      card.label = name;
      return;
    }
    for (var i = 0; i < 26; i++) {
      final name = 'Cam ${String.fromCharCode(65 + i)}';
      if (!taken.contains(name)) {
        card.label = name;
        return;
      }
    }
  }

  /// Rename a card (and remember it for next time).
  void renameCard(SourceCard card, String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    // Swap if another card already has this name.
    for (final other in cards) {
      if (other != card && other.label == n) other.label = card.label;
    }
    card.label = n;
    card.remembered = true;
    settings.update((s) => s.cardNames = {...s.cardNames, card.identity: n});
  }

  void setAudience(String a) {
    audience = a;
    notifyListeners();
  }

  void setProject(String name) {
    project = name;
    notifyListeners();
  }

  void addProject(String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    if (!settings.projects.contains(n)) settings.update((s) => s.projects = [...s.projects, n]);
    project = n;
    audience = 'project';
    notifyListeners();
  }

  /// Number of shoots and the newest date for a project, read from the server.
  (int, DateTime?) projectInfo(String name) {
    try {
      final d = Directory(p.join(settings.mainDestination, 'Apprenticeships', safeName(name)));
      if (!d.existsSync()) return (0, null);
      final shoots = d.listSync().whereType<Directory>().where((s) => shootFolderRe.hasMatch(p.basename(s.path))).toList();
      DateTime? newest;
      for (final s in shoots) {
        final m = shootFolderRe.firstMatch(p.basename(s.path));
        if (m == null) continue;
        final t = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
        if (newest == null || t.isAfter(newest)) newest = t;
      }
      return (shoots.length, newest);
    } catch (_) {
      return (0, null);
    }
  }

  String get whoLabel => audience == 'project' && project.isNotEmpty
      ? 'Apprenticeship · $project'
      : audience == 'course'
          ? course
          : '';

  /// Room mode, while copying: a newly read card joins this shoot.
  void _maybeAddToRunningShoot(SourceCard card) {
    final r = runner;
    if (!isRoom || stage != Stage.copying || r == null || card.files.isEmpty) return;
    if (_shootCards.contains(card) || _shootRoots.isEmpty) return;
    final jobs = planShootJobs(cards: [card], shootRoot: _shootRoots.first, reserved: r.jobs.map((j) => j.relativeTarget), layout: _shootLayout);
    if (jobs.isEmpty) return;
    _shootCards.add(card);
    justAdded = card;
    r.addJobs(jobs);
    Timer(const Duration(seconds: 8), () {
      if (justAdded == card) {
        justAdded = null;
        notifyListeners();
      }
    });
  }

  /// "Not this shoot": take a card back out before it starts copying.
  void removeFromShoot(SourceCard card) {
    final r = runner;
    if (r == null) return;
    final files = {...card.files, for (final f in card.files) ...f.sidecars};
    r.removeWaiting((j) => files.contains(j.file));
    _shootCards.remove(card);
    _doneCards.add(card); // don't offer it again this session
    if (justAdded == card) justAdded = null;
    notifyListeners();
  }

  /// From the report: put more cards in the same shoot folder with the same code.
  void addMoreToShoot() {
    final res = result;
    if (res == null) return;
    continuing = res;
    _doneCards.addAll(res.cards);
    stage = Stage.setup;
    runner = null;
    result = null;
    roomStep = RoomStep.cards;
    notifyListeners();
  }

  bool alreadyInShoot(SourceCard c) => _doneCards.contains(c);
  int get shootCardCount => _shootCards.length;

  /// Cards for the next copy: ready ones that weren't already copied in this shoot.
  List<SourceCard> get roomCardsToCopy => readyCards.where((c) => !_doneCards.contains(c)).toList();
  String shootCode = newShootCode();
  String course = '';
  String shootTitle = '';
  Preset preset = Preset.normal;

  List<SourceCard> get readyCards => cards.where((c) => !c.scanning && c.files.isNotEmpty).toList();
  bool get cardsReading => cards.any((c) => c.scanning);

  void unlockStaff({bool dashboard = false}) {
    staffUnlocked = true;
    showDashboard = dashboard;
    settings.update((s) => s.easyMode = false);
    notifyListeners();
  }

  void lockStaff() {
    staffUnlocked = false;
    showDashboard = false;
    notifyListeners();
  }

  void setShowDashboard(bool v) {
    showDashboard = v;
    notifyListeners();
  }

  void roomNext() {
    if (continuing != null) {
      startRoomOffload();
      return;
    }
    roomStep = RoomStep.what;
    notifyListeners();
    unawaited(ensureFreshCode());
  }

  // ---------- Unique shoot codes ----------
  // 8,640 possible codes, so Hopper checks a new code isn't already used by a
  // shoot from the last 30 days (on the server or in this computer's log).

  Set<String> _knownCodes = {};
  DateTime _knownCodesAt = DateTime(2000);

  Future<void> _refreshKnownCodes() async {
    final out = <String>{};
    for (final r in settings.localRecords()) {
      final c = '${r['code'] ?? ''}';
      if (c.isNotEmpty) out.add(c);
    }
    for (final root in [settings.mainDestination, settings.backupDestination]) {
      if (root.isEmpty) continue;
      try {
        for (final s in await findShoots(root, const [])) {
          out.add(s.code);
        }
      } catch (_) {}
    }
    _knownCodes = out;
    _knownCodesAt = DateTime.now();
  }

  Future<void> ensureFreshCode({bool force = false}) async {
    if (force || DateTime.now().difference(_knownCodesAt).inSeconds > 60) {
      await _refreshKnownCodes();
    }
    var tries = 0;
    var changed = false;
    while (_knownCodes.contains(shootCode) && tries < 200) {
      shootCode = newShootCode();
      tries++;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  // ---------- The code on the card ----------

  static const codeFileName = 'HOPPER-CODE.txt';

  Future<String?> _readCardCode(SourceCard card) async {
    if (card.isManualFolder) return null;
    try {
      final f = File(p.join(card.path, codeFileName));
      if (await f.exists()) {
        final m = RegExp(r'\b([A-Z]+-[A-Z]+-\d{2})\b').firstMatch(await f.readAsString());
        if (m != null) return m.group(1);
      }
    } catch (_) {}
    if (card.safeToFormat) return settings.cardCodes[card.identity];
    return null;
  }

  /// After a good copy: remember each card's code on this computer and, if
  /// staff allow it, leave a small HOPPER-CODE.txt on the card.
  Future<void> _rememberCodeOnCards(OffloadResult res) async {
    final code = res.shootCode;
    if (code == null) return;
    final map = {...settings.cardCodes};
    for (final c in res.cards) {
      if (c.isManualFolder) continue;
      map[c.identity] = code;
      c.hopperCode = code;
      if (settings.writeCodeFile) {
        try {
          final t = res.finished;
          await File(p.join(c.path, codeFileName)).writeAsString(
            'Hopper shoot code: $code\r\n'
            'Copied: ${t.day}/${t.month}/${t.year} ${twoDigits(t.hour)}:${twoDigits(t.minute)}\r\n'
            'To find it: tap "Find my footage" on a room computer.\r\n',
          );
        } catch (_) {} // write-protected card: the computer still remembers
      }
    }
    // Keep the memory small.
    final entries = map.entries.toList();
    settings.update((s) => s.cardCodes = Map.fromEntries(entries.length > 500 ? entries.sublist(entries.length - 500) : entries));
  }

  /// Cards in right now that know their shoot code (for "can't remember").
  List<SourceCard> get cardsWithCodes => cards.where((c) => c.hopperCode != null).toList();

  /// Staff unlock on the room screen: today's shoots from this computer.
  List<OffloadRecord> get todaysShootsHere {
    final now = DateTime.now();
    final out = <OffloadRecord>[];
    for (final j in settings.localRecords()) {
      final r = OffloadRecord.fromJson(j);
      if (r == null || r.code.isEmpty) continue;
      if (r.time.year == now.year && r.time.month == now.month && r.time.day == now.day) out.add(r);
    }
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  void logStaffShowed(String code) {
    unawaited(stats.logLookup(room: settings.roomName, kind: 'staff-showed', code: code));
  }

  void roomBack() {
    roomStep = RoomStep.cards;
    notifyListeners();
  }

  void newCode() {
    shootCode = newShootCode();
    notifyListeners();
    unawaited(ensureFreshCode());
  }

  void setCourse(String c) {
    course = course == c ? '' : c;
    notifyListeners();
  }

  void setShootTitle(String t) {
    shootTitle = t;
    notifyListeners();
  }

  void setPreset(Preset p) {
    preset = p;
    notifyListeners();
  }

  String get shootFolderName {
    final t = safeName(shootTitle);
    return '${formatDate(DateTime.now(), 'YYYY-MM-DD')} $shootCode${t.isEmpty ? '' : ' - $t'}';
  }

  /// The folder layout for the shoot being set up.
  String get shootLayout {
    final c = continuing;
    if (c != null) return c.layout;
    if (audience == 'project' && project.isNotEmpty) return settings.projectLayouts[project] ?? 'simple';
    return settings.courseLayout;
  }

  void setProjectLayout(String layout) {
    if (project.isEmpty) return;
    settings.update((s) => s.projectLayouts = {...s.projectLayouts, project: layout});
    notifyListeners();
  }

  /// Number of the next filming day in a project (By day layout).
  int _nextDayNumber() => projectInfo(project).$1 + 1;

  String get shootRelative {
    final c = continuing;
    if (c != null) return c.projectName;
    final layout = shootLayout;
    if (audience == 'project' && project.isNotEmpty) {
      final name = layout == 'days' ? 'Day ${_nextDayNumber()} - $shootFolderName' : shootFolderName;
      return p.joinAll(['Apprenticeships', safeName(project), name]);
    }
    if (layout == 'simple') return shootFolderName; // Footage / date code - title
    return p.joinAll([
      if (audience == 'course' && course.isNotEmpty) safeName(course),
      preset.folder,
      shootFolderName,
    ]);
  }

  bool get roomHasCards => cards.any((c) => c.scanning || c.files.isNotEmpty);

  int get roomBytes => roomCardsToCopy.fold(0, (a, c) => a + c.mediaBytes);
  int get roomFiles => roomCardsToCopy.fold(0, (a, c) => a + c.files.length);

  String? get roomBlocker {
    if (settings.mainDestination.isEmpty) return 'Ask staff to finish setting up Hopper (no footage folder yet)';
    if (cards.isEmpty) return 'Put a card in';
    if (cardsReading) return 'Reading the cards…';
    if (roomCardsToCopy.isEmpty) return continuing != null ? 'Put in the card you want to add' : 'No photos, video or audio found on these cards';
    if (audience == 'project' && project.isEmpty && continuing == null) return 'Pick or start a project';
    final space = mainSpace;
    if (space != null && space.$2 < roomBytes) return 'The server is full. Please tell a member of staff.';
    return null;
  }

  Future<void> startRoomOffload() async {
    if (roomBlocker != null) return;
    if (continuing == null) await ensureFreshCode(force: true);
    final shootCards = roomCardsToCopy;
    final layout = shootLayout;
    final rel = shootRelative;
    final roots = [
      p.join(settings.mainDestination, rel),
      if (settings.backupDestination.isNotEmpty) p.join(settings.backupDestination, rel),
    ];
    final jobs = planShootJobs(cards: shootCards, shootRoot: roots.first, layout: layout);
    _shootCards = [...shootCards];
    _shootRoots = roots;
    _shootLayout = layout;
    justAdded = null;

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
    unawaited(_sendHeartbeat());

    await r.run();

    final res = OffloadResult(
      cards: [..._shootCards],
      projectName: rel,
      destinations: roots,
      jobs: jobs,
      started: r.started,
      finished: DateTime.now(),
      verified: settings.verify,
      cancelled: r.cancelled,
      shootCode: shootCode,
      preset: audience == 'project' && continuing == null ? 'Apprenticeship' : preset.label,
      course: whoLabel,
      layout: layout,
    );
    continuing = null;
    justAdded = null;
    if (res.verified && !res.cancelled) {
      final sigs = <String>[];
      for (final j in jobs.where((j) => j.status == FileStatus.done)) {
        final card = _shootCards.firstWhere((c) => c.files.contains(j.file) || c.files.any((f) => f.sidecars.contains(j.file)),
            orElse: () => _shootCards.first);
        sigs.add(j.file.signature(card.volumeName));
      }
      await settings.addHistory(sigs);
      _history.addAll(sigs);
    }
    for (final c in _shootCards) {
      c.safeToFormat = c.files.isNotEmpty && c.files.every((f) => _history.contains(f.signature(c.volumeName)));
    }
    if (settings.sounds) {
      unawaited(res.failed > 0 ? SystemTools.playErrorSound() : SystemTools.playDoneSound());
    }
    result = res;
    stage = Stage.report;
    notifyListeners();
    unawaited(_afterRoomOffload(res));
  }

  Future<void> _afterRoomOffload(OffloadResult res) async {
    if (res.layout == 'editor') {
      for (final root in res.destinations) {
        for (final f in editorEmptyFolders) {
          try {
            await Directory(p.join(root, f)).create(recursive: true);
          } catch (_) {}
        }
      }
    }
    if (!res.cancelled && res.failed == 0) await _rememberCodeOnCards(res);
    try {
      res.health = await runHealthChecks(res);
    } catch (_) {}
    res.healthDone = true;
    notifyListeners();
    try {
      await writeReports(res);
    } catch (_) {}
    notifyListeners();
    await _saveRecord(res);
  }

  Future<void> _saveRecord(OffloadResult res) async {
    final rec = OffloadRecord.fromResult(res, settings.roomName);
    res.recordFile = rec.id;
    await stats.saveRecord(rec);
  }

  void setFeedback(bool easy) {
    final res = result;
    if (res == null) return;
    res.feedbackEasy = easy;
    notifyListeners();
    unawaited(_saveRecord(res));
  }

  /// Ejects every card from this shoot. Returns problems, if any.
  Future<List<String>> ejectShootCards() async {
    final res = result;
    if (res == null) return [];
    final problems = <String>[];
    for (final c in res.cards.where((c) => cards.contains(c) && !c.isManualFolder).toList()) {
      final err = await ejectCard(c);
      if (err != null) problems.add('${c.cameraName}: $err');
    }
    return problems;
  }

  // =====================================================================
  // Find my footage (room mode): a student types their shoot code
  // =====================================================================

  bool finding = false;
  String findStep = 'code'; // code · forgot · found
  bool findBusy = false;
  String findError = '';
  Shoot? found;
  List<FoundFile> foundFiles = [];
  int _wrongCodes = 0;
  DateTime? findLockedUntil;
  Timer? _findIdle;

  int get findLockSeconds {
    final u = findLockedUntil;
    if (u == null) return 0;
    final s = u.difference(DateTime.now()).inSeconds;
    return s > 0 ? s + 1 : 0;
  }

  void _touchFind() {
    _findIdle?.cancel();
    _findIdle = Timer(const Duration(minutes: 3), () {
      if (finding && !takeBusy) endFind();
    });
  }

  void startFind() {
    finding = true;
    findStep = 'code';
    findError = '';
    found = null;
    foundFiles = [];
    _touchFind();
    notifyListeners();
  }

  void setFindStep(String step) {
    findStep = step;
    findError = '';
    _touchFind();
    notifyListeners();
  }

  void endFind() {
    if (takeBusy) _takeCancel = true;
    _findIdle?.cancel();
    finding = false;
    findStep = 'code';
    found = null;
    foundFiles = [];
    findError = '';
    takeProgress = null;
    takeStep = 'where';
    notifyListeners();
  }

  /// Looks up a code. 3 wrong codes in a row locks it for a minute
  /// (not for staff, who've already typed their PIN).
  Future<void> lookUpCode(String code, {bool staff = false}) async {
    _touchFind();
    if (!staff && findLockSeconds > 0) {
      findError = 'Too many tries. Wait $findLockSeconds seconds, or ask a staff member.';
      notifyListeners();
      return;
    }
    findBusy = true;
    findError = '';
    notifyListeners();
    final s = await findShootByCode(code.toUpperCase(), [settings.mainDestination, settings.backupDestination]);
    findBusy = false;
    if (s == null) {
      _wrongCodes++;
      if (_wrongCodes >= 3) {
        _wrongCodes = 0;
        findLockedUntil = DateTime.now().add(const Duration(minutes: 1));
        findError = 'That code didn’t match 3 times. Wait a minute, or ask a staff member.';
        unawaited(stats.logLookup(room: settings.roomName, kind: 'locked'));
      } else {
        findError = 'No shoot with that code in the last $findDays days. Check the photo of your code and try again.';
        unawaited(stats.logLookup(room: settings.roomName, kind: 'not-found'));
      }
      notifyListeners();
      return;
    }
    _wrongCodes = 0;
    found = s;
    foundFiles = await listShootFiles(s);
    await summarise(s);
    findStep = 'found';
    unawaited(stats.logLookup(room: settings.roomName, kind: 'found', code: s.code));
    notifyListeners();
  }

  // ---------- Take it to my computer ----------

  String takeStep = 'where'; // where · copy · done
  List<TakeFile> _takeAll = [];
  Set<String> takeCameras = {};
  bool takeEditor = true;
  List<TakePlace> takePlaces = [];
  TakePlace? takePlace;
  TakeProgress? takeProgress;
  String? takeError;
  String takeResultPath = '';
  bool _takeCancel = false;
  String takeEditApp = 'none'; // none · premiere · resolve
  String? takeProjectFile;
  String? takeProjectProblem;

  void setTakeEditApp(String a) {
    takeEditApp = a;
    _touchFind();
    notifyListeners();
  }

  bool editAppInstalled(String app) => findEditApp(app) != null;

  Future<bool> openTakeProject() async {
    final f = takeProjectFile;
    if (f == null) return false;
    return openInEditApp(takeEditApp, f);
  }

  bool get takeBusy => takeProgress != null && takeStep == 'copy';

  /// Cameras in the found shoot with their sizes, for the tick list.
  List<(String, int)> get takeCameraSizes {
    final sizes = <String, int>{};
    for (final f in _takeAll) {
      sizes[f.camera] = (sizes[f.camera] ?? 0) + f.size;
    }
    final keys = sizes.keys.toList()..sort();
    return [for (final k in keys) (k, sizes[k]!)];
  }

  List<TakeFile> get takeSelected => _takeAll.where((f) => takeCameras.contains(f.camera)).toList();
  int get takeBytes => takeSelected.fold(0, (a, f) => a + f.size);

  Future<void> startTakeHome() async {
    final s = found;
    if (s == null) return;
    findStep = 'take';
    takeStep = 'where';
    takeError = null;
    takeResultPath = '';
    takeProgress = null;
    _takeAll = await planTakeHome(s, editorFolders: takeEditor);
    takeCameras = _takeAll.map((f) => f.camera).toSet();
    await refreshTakePlaces();
    _touchFind();
    notifyListeners();
  }

  Future<void> setTakeEditor(bool v) async {
    final s = found;
    if (s == null) return;
    takeEditor = v;
    _takeAll = await planTakeHome(s, editorFolders: v);
    notifyListeners();
  }

  void toggleTakeCamera(String cam) {
    if (!takeCameras.remove(cam)) takeCameras.add(cam);
    _touchFind();
    notifyListeners();
  }

  /// This computer + any drives plugged in (never the server or backup).
  Future<void> refreshTakePlaces() async {
    final out = <TakePlace>[];
    final home = Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ?? '';
    if (home.isNotEmpty) {
      final folder = p.join(home, Platform.isWindows ? 'Videos' : 'Movies', 'Hopper');
      final space = await SystemTools.diskSpace(home);
      out.add(TakePlace('This computer', '${Platform.isWindows ? 'Videos' : 'Movies'} › Hopper', folder, space?.$2, space?.$1, null));
    }
    final skip = {settings.mainDestination, settings.backupDestination}.where((d) => d.isNotEmpty);
    for (final v in await SystemTools.listVolumes()) {
      if (skip.any((d) => p.isWithin(v.path, d) || p.equals(v.path, d))) continue;
      if (found != null && p.isWithin(v.path, found!.path)) continue;
      final space = await SystemTools.diskSpace(v.path);
      out.add(TakePlace(v.name, v.path, v.path, space?.$2, space?.$1, v.path));
    }
    takePlaces = out;
    final keep = takePlace;
    takePlace = keep != null && out.any((x) => x.path == keep.path)
        ? out.firstWhere((x) => x.path == keep.path)
        : out.where((x) => x.fits(takeBytes)).lastOrNull;
    notifyListeners();
  }

  void pickTakePlace(TakePlace t) {
    takePlace = t;
    _touchFind();
    notifyListeners();
  }

  /// A folder the student chose themselves.
  Future<void> addTakeFolder(String path) async {
    final space = await SystemTools.diskSpace(path);
    final t = TakePlace(p.basename(path).isEmpty ? path : p.basename(path), path, path, space?.$2, space?.$1, null);
    takePlaces = [...takePlaces, t];
    takePlace = t;
    notifyListeners();
  }

  Future<void> runTakeHome() async {
    final s = found;
    final place = takePlace;
    if (s == null || place == null || takeSelected.isEmpty) return;
    _findIdle?.cancel();
    _takeCancel = false;
    takeError = null;
    takeStep = 'copy';
    final prog = TakeProgress();
    takeProgress = prog;
    notifyListeners();
    final folder = takeHomeFolderName(s, editorFolders: takeEditor);
    final err = await copyTakeHome(
      files: takeSelected,
      destRoot: place.path,
      folder: folder,
      progress: prog,
      onChange: notifyListeners,
      cancelled: () => _takeCancel,
      emptyFolders: takeEditor ? const ['04 Graphics', '05 Project', '06 Exports'] : const [],
    );
    if (!finding) return;
    takeResultPath = p.join(place.path, folder);
    takeProjectFile = null;
    takeProjectProblem = null;
    if (err == null && takeEditApp != 'none') {
      final files = [
        for (final f in takeSelected) (p.join(takeResultPath, f.target), f.camera),
      ];
      final (file, problem) = await writeEditProject(
        app: takeEditApp,
        folder: takeEditor ? p.join(takeResultPath, '05 Project') : takeResultPath,
        title: s.title.isEmpty ? s.code : s.title,
        files: files,
      );
      takeProjectFile = file;
      takeProjectProblem = problem;
    }
    if (err == null) {
      takeStep = 'done';
      unawaited(stats.logLookup(room: settings.roomName, kind: 'took-home', code: s.code));
    } else {
      takeError = err == 'Stopped' ? 'Stopped. Start again and it carries on from where it got to.' : err;
      takeStep = 'where';
    }
    takeProgress = null;
    _touchFind();
    notifyListeners();
  }

  void cancelTakeHome() => _takeCancel = true;

  Future<String?> ejectTakeDrive() async {
    final v = takePlace?.volumePath;
    if (v == null) return null;
    return SystemTools.eject(v);
  }


  /// Finished: forget everything about this shoot and go back to the room screen.
  void roomDone() {
    stage = Stage.setup;
    runner = null;
    result = null;
    roomStep = RoomStep.cards;
    shootCode = newShootCode();
    unawaited(ensureFreshCode());
    shootTitle = '';
    course = '';
    audience = 'course';
    project = '';
    continuing = null;
    justAdded = null;
    _doneCards.clear();
    _shootCards = [];
    _shootRoots = [];
    // Folders students added aren't plugged in, so forget them after each shoot.
    for (final m in [..._manual]) {
      removeManual(m);
    }
    preset = enabledPresets.first;
    for (final c in cards) {
      for (final f in c.files) {
        f.selected = true;
      }
    }
    notifyListeners();
  }

  Future<void> _sendHeartbeat() async {
    if (!isRoom || !stats.enabled) return;
    final r = runner;
    String state;
    var progress = 0.0;
    var detail = '';
    if (stage == Stage.copying && r != null) {
      state = 'copying';
      progress = r.overall;
      final left = r.timeLeft;
      detail = '${preset.label} · ${readyCards.length} card${readyCards.length == 1 ? '' : 's'}${left == null ? '' : ' · ${formatDuration(left)} left'}';
    } else if (stage == Stage.report) {
      state = 'finished';
      detail = result?.safeToFormat == true ? 'Safe to format' : 'Finished with problems';
    } else if (cards.isNotEmpty) {
      state = 'in use';
      detail = '${cards.length} card${cards.length == 1 ? '' : 's'} in';
    } else {
      state = 'idle';
    }
    await stats.writeStatus(RoomStatus(
      room: settings.roomName,
      state: state,
      updated: DateTime.now(),
      progress: progress,
      code: stage == Stage.setup ? '' : shootCode,
      detail: detail,
    ));
  }

  /// Numbers for the attract screen, from this computer's own records.
  ({int term, int lost, int bytes, Duration? fastest, List<Map<String, dynamic>> recent}) get roomStats {
    final recs = settings.localRecords();
    final now = DateTime.now();
    final termStart = now.month >= 9
        ? DateTime(now.year, 9, 1)
        : (now.month == 4 && now.day >= 15) || now.month >= 5
            ? DateTime(now.year, 4, 15)
            : DateTime(now.year, 1, 1);
    var term = 0, lost = 0, bytes = 0;
    Duration? fastest;
    for (final r in recs) {
      final t = DateTime.tryParse('${r['time']}');
      if (t == null) continue;
      if (t.isAfter(termStart)) {
        term++;
        lost += (r['failed'] as num?)?.toInt() ?? 0;
        bytes += (r['bytes'] as num?)?.toInt() ?? 0;
      }
      if (t.year == now.year && t.month == now.month && t.day == now.day) {
        final d = Duration(seconds: (r['seconds'] as num?)?.toInt() ?? 0);
        if (d.inSeconds > 0 && (fastest == null || d < fastest)) fastest = d;
      }
    }
    final recent = recs.reversed.take(3).toList();
    return (term: term, lost: lost, bytes: bytes, fastest: fastest, recent: recent);
  }
}
