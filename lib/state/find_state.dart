part of '../app_state.dart';

/// Find my footage + Take it to my computer (room mode).
/// A student types their shoot code (or staff unlock it), sees their files,
/// and can copy the whole shoot to this computer or their own drive.
mixin FindState on ChangeNotifier {
  Settings get settings;
  StatsStore get stats;

  // =====================================================================
  // Find my footage (room mode): a student types their shoot code
  // =====================================================================

  bool finding = false;
  String findStep = 'code'; // code · forgot · found
  bool findBusy = false;

  /// True when the code is being asked for to add a card to an earlier shoot
  /// (from the cards screen), not to look at footage.
  bool findForAdd = false;

  /// Called when the code matches while [findForAdd] is on.
  String? addCardToFoundShoot();
  String findError = '';
  Shoot? found;
  List<FoundFile> foundFiles = [];
  int _wrongCodes = 0;
  DateTime? get findLockedUntil => settings.findLockUntil == 0 ? null : DateTime.fromMillisecondsSinceEpoch(settings.findLockUntil);

  /// Each lock in a row lasts longer: 1, 5, 15, then 60 minutes.
  static const _lockMinutes = [1, 5, 15, 60];

  /// How long the current wait lasts in total (for the countdown ring).
  int get findLockTotalSeconds {
    final level = (settings.findLockLevel - 1).clamp(0, _lockMinutes.length - 1);
    return _lockMinutes[level] * 60;
  }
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

  void startFind({bool forAdd = false}) {
    findForAdd = forAdd;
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
    findForAdd = false;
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
    final hits = await findShootsByCode(code.toUpperCase(), [settings.mainDestination, settings.backupDestination]);
    findBusy = false;
    if (hits.length > 1) {
      findError = 'More than one shoot has that code, so Hopper won’t guess. Ask a staff member to find yours.';
      unawaited(stats.logLookup(room: settings.roomName, kind: 'duplicate', code: code.toUpperCase()));
      notifyListeners();
      return;
    }
    final s = hits.isEmpty ? null : hits.first;
    if (s == null) {
      _wrongCodes++;
      if (_wrongCodes >= 3) {
        _wrongCodes = 0;
        final level = settings.findLockLevel.clamp(0, _lockMinutes.length - 1);
        final mins = _lockMinutes[level];
        settings.update((x) {
          x.findLockLevel = level + 1;
          x.findLockUntil = DateTime.now().add(Duration(minutes: mins)).millisecondsSinceEpoch;
        });
        findError = 'That code didn’t match 3 times. Wait ${mins == 1 ? 'a minute' : '$mins minutes'}, or ask a staff member.';
        unawaited(stats.logLookup(room: settings.roomName, kind: 'locked'));
      } else {
        findError = 'No shoot with that code in the last $findDays days. Check the photo of your code and try again.';
        unawaited(stats.logLookup(room: settings.roomName, kind: 'not-found'));
      }
      notifyListeners();
      return;
    }
    _wrongCodes = 0;
    if (!staff && settings.findLockLevel != 0) settings.update((x) => x.findLockLevel = 0);
    found = s;
    if (findForAdd) {
      unawaited(stats.logLookup(room: settings.roomName, kind: 'found', code: s.code));
      final err = addCardToFoundShoot();
      if (err != null) {
        found = null;
        findError = err;
        notifyListeners();
      }
      return;
    }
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
  List<String> takeProjectNotes = const []; // e.g. which cameras were lined up by timecode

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
      out.add(TakePlace(
        'This computer',
        '${Platform.isWindows ? 'Videos' : 'Movies'} › Hopper · shared computer, delete it when you’re done',
        folder,
        space?.$2,
        space?.$1,
        null,
      ));
    }
    // The footage drive is the server, so it's never a destination, except
    // when staff turn on the testing switch (home testing with one drive).
    final skip = {settings.mainDestination, settings.backupDestination}.where((d) => d.isNotEmpty && !settings.testDriveActive);
    for (final v in await SystemTools.listVolumes()) {
      if (v.readOnly) continue; // can't copy onto it
      if (skip.any((d) => p.isWithin(v.path, d) || p.equals(v.path, d))) continue;
      if (!settings.testDriveActive && found != null && p.isWithin(v.path, found!.path)) continue;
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
    takeProjectNotes = const [];
    if (err == null && takeEditApp != 'none') {
      final files = [
        for (final f in takeSelected) (p.join(takeResultPath, f.target), f.camera),
      ];
      final made = await writeEditProject(
        app: takeEditApp,
        folder: takeEditor ? p.join(takeResultPath, '05 Project') : takeResultPath,
        title: s.title.isEmpty ? s.code : s.title,
        files: files,
      );
      takeProjectFile = made.file;
      takeProjectProblem = made.problem;
      takeProjectNotes = made.notes;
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
}
