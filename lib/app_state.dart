import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'models.dart';
import 'services/edit_project.dart';
import 'services/ffmpeg_installer.dart';
import 'services/clear_out.dart';
import 'services/file_ops.dart';
import 'services/find.dart';
import 'services/health.dart';
import 'services/holding.dart';
import 'services/library.dart';
import 'services/media_info.dart';
import 'services/migrate.dart';
import 'services/offload.dart';
import 'services/planner.dart';
import 'services/report.dart';
import 'services/resume_journal.dart';
import 'services/room.dart';
import 'services/scanner.dart';
import 'services/settings.dart';
import 'services/shared_setup.dart';
import 'services/stats_store.dart';
import 'services/system.dart';
import 'services/updater.dart';

part 'state/find_state.dart';
part 'state/files_state.dart';
part 'state/admin_state.dart';

enum Stage { setup, copying, report }

enum ClipFilter { all, video, raw, jpeg, audio, already }

enum RoomStep { cards, what }

/// The one place that holds what's happening in the app.
class AppState extends ChangeNotifier with FindState, FilesState, AdminState {
  AppState(this.settings) {
    settings.addListener(notifyListeners);
    settings.addListener(_watchFolders);
    updater.addListener(notifyListeners);
    ffmpeg.addListener(notifyListeners);
  }

  final FfmpegInstaller ffmpeg = FfmpegInstaller();

  @override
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
    if (isRoom) {
      unfinished = ResumeJournal.load(SystemTools.dataDir);
      held = loadHeld(SystemTools.dataDir);
      checkServer();
    }
    preset = enabledPresets.first;
    projectName = _defaultProjectName();
    startAdmin();
    // Things deleted from the server more than 30 days ago are cleared for good.
    unawaited(Future(() {
      try {
        FileOps.clearOldDeleted(settings.mainDestination);
      } catch (_) {}
    }));
    unawaited(refreshSpace());
    await pollCards();
    Timer.periodic(const Duration(seconds: 30), (_) {
      if (stage != Stage.copying) unawaited(refreshSpace());
      if (isRoom) checkServer();
    });
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      if (stage != Stage.copying || isRoom) pollCards();
      _checkOnAir();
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

  /// Drives bigger than this are treated as hard drives, not cards.
  static const bigDriveBytes = 1100 * 1000 * 1000 * 1000;
  final Map<String, int> _driveSize = {};
  static String driveKey(String name, int total) => '$name|$total';

  /// Staff: this drive isn't a card. Hidden from now on, on this computer.
  void ignoreDrive(SourceCard card) {
    final key = driveKey(card.volumeName, _driveSize[card.path] ?? 0);
    settings.update((s) => s.ignoredDrives = [...s.ignoredDrives.where((k) => k != key), key]);
    cards.remove(card);
    if (selected == card) selected = cards.isEmpty ? null : cards.first;
    notifyListeners();
  }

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
    _driveSize.removeWhere((k, _) => !paths.contains(k));

    // Destinations should never show up as cards.
    final destRoots = {settings.mainDestination, settings.backupDestination}.where((d) => d.isNotEmpty);

    for (final v in vols) {
      if (cards.any((c) => c.path == v.path) || _dismissed.contains(v.path)) continue;
      if (destRoots.any((d) => p.isWithin(v.path, d) || p.equals(v.path, d))) continue;
      if (!looksLikeCard(v.path)) continue;
      // Hard drives aren't cards: skip anything over 1 TB (unless staff allow it)
      // and any drive staff marked as "not a card".
      final total = _driveSize[v.path] ??= (await SystemTools.diskSpace(v.path))?.$1 ?? 0;
      if (settings.ignoredDrives.contains(driveKey(v.name, total))) continue;
      if (!settings.showBigDrives && total > bigDriveBytes) continue;
      if (cards.any((c) => c.path == v.path)) continue;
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
  @override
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

  // Re-check free space whenever the footage or backup folder changes in Settings.
  String _lastMain = '', _lastBackup = '';
  void _watchFolders() {
    if (settings.mainDestination == _lastMain && settings.backupDestination == _lastBackup) return;
    _lastMain = settings.mainDestination;
    _lastBackup = settings.backupDestination;
    mainSpace = null;
    backupSpace = null;
    unawaited(refreshSpace());
  }

  /// The drive a folder lives on, if it's an external drive that isn't plugged in.
  static String? unpluggedDrive(String folder) {
    if (folder.isEmpty) return null;
    final norm = p.normalize(folder);
    if (Platform.isMacOS) {
      final parts = p.split(norm);
      if (parts.length >= 3 && parts[1] == 'Volumes') {
        final root = p.join('/', 'Volumes', parts[2]);
        if (!Directory(root).existsSync()) return parts[2];
      }
    } else if (Platform.isWindows) {
      final m = RegExp(r'^([A-Za-z]):').firstMatch(norm);
      if (m != null && !Directory('${m.group(1)}:\\').existsSync()) return '${m.group(1)!.toUpperCase()}:';
    }
    return null;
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

  @override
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

  @override
  bool get isRoom => settings.deviceMode == 'room';
  bool get isStaffMode => settings.deviceMode == 'staff';
  /// A room computer set up as an edit station: no card copying, just Find
  /// my footage and Take it home.
  bool get isEditStation => isRoom && settings.roomType == 'edit';
  @override
  bool get isApprenticePc => isRoom && settings.apprenticePc;

  /// On a room computer, staff can unlock the classic screens or the dashboard.
  @override
  bool staffUnlocked = false;
  bool showDashboard = false;

  RoomStep roomStep = RoomStep.cards;

  // Who it's for: 'course', 'project' (apprenticeships) or 'none'
  String audience = 'course';
  String project = '';

  // Continuing a finished shoot ("Add another card to this shoot")
  OffloadResult? continuing;

  // ---- 1.11: pick up where it left off -------------------------------------

  /// A copy that didn't finish last time (Hopper closed or the computer went off).
  ResumeJournal? unfinished;
  ResumeJournal? _carryingOn; // set after "Carry on" until the copy starts
  ResumeJournal? _journal; // the running copy's note

  /// "Carry on": the same shoot code and folder; put the cards back in.
  void carryOn() {
    final j = unfinished;
    if (j == null) return;
    unfinished = null;
    _carryingOn = j;
    stage = Stage.setup;
    runner = null;
    result = null;
    justAdded = null;
    holding = j.held;
    continuing = OffloadResult(
      cards: const [],
      projectName: j.projectName,
      destinations: j.destinations,
      jobs: const [],
      started: j.started,
      finished: DateTime.now(),
      verified: true,
      cancelled: false,
      shootCode: j.shootCode,
      preset: j.preset,
      course: j.course,
      layout: j.layout,
    );
    shootCode = j.shootCode;
    roomStep = RoomStep.cards;
    notifyListeners();
  }

  /// "Forget it": staff or the student don't want to finish that copy.
  void forgetUnfinished() {
    unfinished = null;
    ResumeJournal.clear(SystemTools.dataDir);
    notifyListeners();
  }

  // ---- 1.11: server down → holding folder ---------------------------------

  /// The student chose "Keep it here for now" because the server is down.
  bool holding = false;
  List<HeldShoot> held = [];
  bool _moving = false;
  String? movingCode; // shoot being moved to the server right now

  /// The footage folder (server) can't be reached.
  bool get serverDown {
    final main = settings.mainDestination;
    if (main.isEmpty) return false;
    if (unpluggedDrive(main) != null) return true;
    return !_mainReachable;
  }

  bool _mainReachable = true;

  /// A holding folder is set up and can take the copy.
  bool get canHold =>
      isRoom && serverDown && settings.holdingFolder.isNotEmpty && folderReachable(settings.holdingFolder);

  void keepHereForNow() {
    if (!canHold) return;
    holding = true;
    notifyListeners();
  }

  /// Looks at whether the footage folder (server) can be reached, and moves
  /// held shoots to it when it can.
  void checkServer() {
    final main = settings.mainDestination;
    final was = _mainReachable;
    _mainReachable = main.isEmpty || (unpluggedDrive(main) == null && Directory(main).existsSync());
    if (_mainReachable && holding && stage != Stage.copying) {
      holding = false; // server's back: new shoots go straight to it
    }
    if (was != _mainReachable) notifyListeners();
    unawaited(_moveHeld());
  }

  /// Moves held shoots to the server when it's back (checked with MD5 first).
  Future<void> _moveHeld() async {
    if (_moving || held.isEmpty || stage == Stage.copying || !_mainReachable) return;
    final hold = settings.holdingFolder;
    if (hold.isEmpty || !folderReachable(settings.mainDestination)) return;
    _moving = true;
    try {
      for (final h in [...held]) {
        movingCode = h.code;
        notifyListeners();
        final problem = await moveHeldShoot(h, holdingRoot: hold, mainRoot: settings.mainDestination);
        if (problem == null) {
          held.remove(h);
          unawaited(stats.logLookup(room: settings.roomName, kind: 'held-moved', code: h.code));
        } else {
          h.problem = problem;
        }
        saveHeld(SystemTools.dataDir, held);
        if (stage == Stage.copying) break;
      }
    } finally {
      _moving = false;
      movingCode = null;
      notifyListeners();
    }
  }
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
    final n = safeName(name).length > 24 ? safeName(name).substring(0, 24).trim() : safeName(name);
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
    final n = safeName(name);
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
    // A card taken out and put back while copying is the same card: the copy
    // carries on by itself, so don't add it a second time.
    if (_shootCards.any((c) => c.path == card.path && c.identity == card.identity)) return;
    final jobs = planShootJobs(cards: [card], shootRoot: _shootRoots.first, reserved: r.jobs.map((j) => j.relativeTarget), layout: _shootLayout);
    if (jobs.isEmpty) return;
    _shootCards.add(card);
    final journal = _journal;
    if (journal != null) {
      journal.addJobs([card], jobs);
      unawaited(journal.save(SystemTools.dataDir));
    }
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

  /// Find my footage: add another card to an earlier shoot, into the same
  /// folder with the same code (e.g. a second camera from that day).
  @override
  String? addCardToFoundShoot() {
    final s = found;
    if (s == null || !isRoom || isEditStation) return 'Not on this computer';
    String? rel;
    for (final root in [settings.mainDestination, settings.backupDestination]) {
      if (root.isNotEmpty && p.isWithin(root, s.path)) {
        rel = p.relative(s.path, from: root);
        break;
      }
    }
    if (rel == null) return 'Hopper couldn’t find that shoot in the footage folder';
    final layout = _layoutOf(s.path, p.basename(s.path));
    endFind();
    stage = Stage.setup;
    runner = null;
    result = null;
    shootTitle = '';
    course = '';
    audience = 'course';
    project = '';
    justAdded = null;
    continuing = OffloadResult(
      cards: const [],
      projectName: rel,
      destinations: [
        p.join(settings.mainDestination, rel),
        if (settings.backupDestination.isNotEmpty) p.join(settings.backupDestination, rel),
      ],
      jobs: const [],
      started: DateTime.now(),
      finished: DateTime.now(),
      verified: true,
      cancelled: false,
      shootCode: s.code,
      preset: s.preset,
      course: s.course,
      layout: layout,
    );
    shootCode = s.code;
    roomStep = RoomStep.cards;
    notifyListeners();
    return null;
  }

  /// Cards the "same shoot?" question has already been asked about.
  final Set<String> _sameShootAsked = {};

  /// True when a card waiting to be copied was copied on this computer earlier
  /// today, so Hopper asks if it's more for the same shoot. It never shows the
  /// old code, because cards get shared.
  bool get askSameShoot {
    if (!isRoom || isEditStation || continuing != null || stage != Stage.setup || roomStep != RoomStep.cards) return false;
    final now = DateTime.now();
    for (final c in roomCardsToCopy) {
      if (c.isManualFolder || _sameShootAsked.contains(c.identity)) continue;
      final t = settings.cardCopiedAt[c.identity];
      if (t == null) continue;
      final d = DateTime.fromMillisecondsSinceEpoch(t);
      if (d.year == now.year && d.month == now.month && d.day == now.day) return true;
    }
    return false;
  }

  /// Answer to the "same shoot?" question. Yes asks for the shoot code.
  void answerSameShoot(bool same) {
    for (final c in roomCardsToCopy) {
      _sameShootAsked.add(c.identity);
    }
    if (same) {
      startFind(forAdd: true);
    } else {
      notifyListeners();
    }
  }

  /// Staff: add footage to any shoot, any age, no code needed. Locks staff
  /// mode and goes to the cards screen in "adding to shoot" mode. Only on
  /// ingest room computers, where cards go in.
  String? staffAddToShoot(Shoot s) {
    if (!isRoom || isEditStation) return 'Do this on an ingest room computer (Staff, then Staff dashboard, then Footage).';
    if (stage != Stage.setup) return 'Wait for the copy that’s running to finish first.';
    lockStaff();
    found = s;
    final err = addCardToFoundShoot();
    if (err == null) unawaited(stats.logLookup(room: settings.roomName, kind: 'staff-add', code: s.code));
    return err;
  }

  /// Works out which layout an existing shoot folder uses.
  String _layoutOf(String path, String name) {
    try {
      final tops = Directory(path).listSync().whereType<Directory>().map((d) => p.basename(d.path).toLowerCase()).toSet();
      if (tops.contains('01 footage') || tops.contains('03 photos') || tops.contains('02 audio')) return 'editor';
      if (tops.contains('video') || tops.contains('photos') || tops.contains('audio')) return 'organised';
    } catch (_) {}
    return name.startsWith('Day ') ? 'days' : 'simple';
  }

  /// Files already in the shoot folder, so new cameras get their own folder (Sony 2…).
  List<String> _existingFiles(String root) {
    try {
      final d = Directory(root);
      if (!d.existsSync()) return const [];
      return [
        for (final e in d.listSync(recursive: true, followLinks: false))
          if (e is File) p.relative(e.path, from: root),
      ];
    } catch (_) {
      return const [];
    }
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

  /// The cards in the shoot being copied (read-only).
  List<SourceCard> get shootCards => List.unmodifiable(_shootCards);

  /// Cards for the next copy: ready ones that weren't already copied in this shoot.
  List<SourceCard> get roomCardsToCopy => readyCards.where((c) => !_doneCards.contains(c)).toList();
  String shootCode = newShootCode();
  String course = '';
  String shootTitle = '';
  Preset preset = Preset.normal;

  List<SourceCard> get readyCards => cards.where((c) => !c.scanning && c.files.isNotEmpty).toList();
  bool get cardsReading => cards.any((c) => c.scanning);

  Timer? _staffTimeout;

  /// On a room computer, staff mode locks itself after 15 minutes so the next
  /// student doesn't walk up to an unlocked Hopper.
  void unlockStaff({bool dashboard = false}) {
    staffUnlocked = true;
    showDashboard = dashboard;
    settings.update((s) => s.easyMode = false);
    _staffTimeout?.cancel();
    if (isRoom) _staffTimeout = Timer(const Duration(minutes: 15), lockStaff);
    notifyListeners();
  }

  void lockStaff() {
    _staffTimeout?.cancel();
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
    if (continuing != null) return; // adding to a shoot keeps its code
    if (force || DateTime.now().difference(_knownCodesAt).inSeconds > 60) {
      await _refreshKnownCodes();
    }
    if (continuing != null) return;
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

  Future<String?> _readCardCode(SourceCard card) async {
    if (card.isManualFolder) return null;
    try {
      final f = File(p.join(card.path, hopperCodeFileName));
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
    final copied = {...settings.cardCopiedAt};
    for (final c in res.cards) {
      if (c.isManualFolder) continue;
      map[c.identity] = code;
      copied[c.identity] = res.finished.millisecondsSinceEpoch;
      c.hopperCode = code;
      if (settings.writeCodeFile) {
        try {
          final t = res.finished;
          await File(p.join(c.path, hopperCodeFileName)).writeAsString(
            'Hopper shoot code: $code\r\n'
            'Copied: ${t.day}/${t.month}/${t.year} ${twoDigits(t.hour)}:${twoDigits(t.minute)}\r\n'
            'To find it: tap "Find my footage" on a room computer.\r\n',
          );
        } catch (_) {} // write-protected card: the computer still remembers
      }
    }
    // Keep the memory small.
    final entries = map.entries.toList();
    final times = copied.entries.toList();
    settings.update((s) {
      s.cardCodes = Map.fromEntries(entries.length > 500 ? entries.sublist(entries.length - 500) : entries);
      s.cardCopiedAt = Map.fromEntries(times.length > 500 ? times.sublist(times.length - 500) : times);
    });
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
    if (!holding) {
      final unplugged = unpluggedDrive(settings.mainDestination) ?? unpluggedDrive(settings.backupDestination);
      if (unplugged != null) return 'The footage drive “$unplugged” isn’t plugged in. Please tell a member of staff.';
      if (serverDown) return 'Hopper can’t reach the footage folder. Please tell a member of staff.';
    }
    if (cards.isEmpty) return 'Put a card in';
    if (cardsReading) return 'Reading the cards…';
    if (roomCardsToCopy.isEmpty) return continuing != null ? 'Put in the card you want to add' : 'No photos, video or audio found on these cards';
    if (audience == 'project' && project.isEmpty && continuing == null) return 'Pick or start a project';
    final space = holding ? null : mainSpace;
    if (space != null && space.$2 < roomBytes) {
      return 'Not enough room in ${p.basename(settings.mainDestination)}: '
          '${formatBytes(space.$2)} free, this needs ${formatBytes(roomBytes)}. Please tell a member of staff.';
    }
    return null;
  }

  Future<void> startRoomOffload() async {
    if (roomBlocker != null) return;
    if (continuing == null) await ensureFreshCode(force: true);
    final shootCards = roomCardsToCopy;
    final layout = shootLayout;
    final rel = shootRelative;
    final heldNow = holding;
    final roots = heldNow
        ? [
            p.join(settings.holdingFolder, rel),
            if (settings.backupDestination.isNotEmpty && unpluggedDrive(settings.backupDestination) == null)
              p.join(settings.backupDestination, rel),
          ]
        : [
            p.join(settings.mainDestination, rel),
            if (settings.backupDestination.isNotEmpty) p.join(settings.backupDestination, rel),
          ];
    final jobs = planShootJobs(
      cards: shootCards,
      shootRoot: roots.first,
      layout: layout,
      reserved: continuing != null ? _existingFiles(roots.first) : const [],
    );
    _shootCards = [...shootCards];
    _shootRoots = roots;
    _shootLayout = layout;
    justAdded = null;

    // Carrying on: same file names, and skip files that were already copied.
    final carry = _carryingOn;
    _carryingOn = null;
    if (carry != null) {
      final skipped = carry.applyTo(jobs, shootCards, roots);
      unawaited(stats.logLookup(room: settings.roomName, kind: 'carry-on-$skipped', code: shootCode));
    }
    final journal = ResumeJournal.fromJobs(
      shootCode: shootCode,
      projectName: rel,
      destinations: roots,
      layout: layout,
      preset: continuing?.preset ?? (audience == 'project' ? 'Apprenticeship' : preset.label),
      course: continuing?.course ?? whoLabel,
      cards: shootCards,
      jobs: jobs,
      held: heldNow,
    );
    if (carry != null) {
      // Keep the targets of files on cards that aren't back in yet.
      carry.targets.forEach((k, v) => journal.targets.putIfAbsent(k, () => v));
    }
    _journal = journal;
    await journal.save(SystemTools.dataDir);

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
      preset: continuing?.preset ?? (audience == 'project' ? 'Apprenticeship' : preset.label),
      course: continuing?.course ?? whoLabel,
      layout: layout,
    );
    res.held = heldNow;
    continuing = null;
    justAdded = null;
    _journal = null;
    ResumeJournal.clear(SystemTools.dataDir);
    if (heldNow && !res.cancelled && res.jobs.any((j) => j.status == FileStatus.done)) {
      held.removeWhere((h) => h.projectName == rel);
      held.add(HeldShoot(code: shootCode, projectName: rel, since: DateTime.now()));
      saveHeld(SystemTools.dataDir, held);
      unawaited(stats.logLookup(room: settings.roomName, kind: 'held', code: shootCode));
    }
    holding = false;
    if (res.verified && !res.cancelled && !heldNow) {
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

  /// Finished: forget everything about this shoot and go back to the room screen.
  // ---------- ON AIR ----------

  /// When this room went ON AIR (null = off air). Written to the stats folder
  /// so Hopper Board can turn the door and corridor screens red.
  DateTime? onAirSince;
  bool get onAir => onAirSince != null;

  void goOnAir() {
    if (!isRoom || onAir) return;
    onAirSince = DateTime.now();
    notifyListeners();
    unawaited(_sendHeartbeat());
  }

  void goOffAir() {
    if (!onAir) return;
    onAirSince = null;
    notifyListeners();
    unawaited(_sendHeartbeat());
  }

  void _checkOnAir() {
    final since = onAirSince;
    if (since == null) return;
    if (onAirShouldStop(
      since: since,
      now: DateTime.now(),
      autoOff: settings.onAirAutoOff,
      offOnCard: settings.onAirOffOnCard,
      cardsIn: roomHasCards,
    )) {
      goOffAir();
    }
  }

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
      onAirSince: onAirSince,
      bookings: settings.bookings,
      roomType: settings.roomType,
      held: [for (final h in held) h.code],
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
