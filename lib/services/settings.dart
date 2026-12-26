import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Everything a teacher/technician might want to change once, then forget.
class Settings extends ChangeNotifier {
  late SharedPreferences _prefs;

  ThemeMode themeMode = ThemeMode.system;
  String design = 'classic'; // 'classic' (cream + orange) or 'pro' (dark, like an editing app)

  // ON AIR: a button on room computers where people record. Board reads it.
  bool onAirButton = false;
  bool onAirAutoOff = true; // off after 2 hours
  bool onAirOffOnCard = true; // off when a card goes in
  bool onAirCountdown = true; // 3, 2, 1 before going on air
  bool onAirNeedsPin = false;
  bool startInEasyMode = true;
  bool easyMode = true;

  String mainDestination = '';
  String backupDestination = '';

  // Folder layout
  String mediaFolder = '03. Media';
  String videoFolder = '01. Video';
  String photosFolder = '02. Photos';
  String audioFolder = '03. Audio';
  String rawFolder = 'RAW';
  String jpegFolder = 'JPEG';
  bool splitByCamera = true;
  bool splitByDay = true;
  List<String> newProjectFolders = ['01. Project Files', '02. Exports', '03. Media', '04. Graphics'];
  bool datePrefix = true;
  String dateFormat = 'DD-MM-YYYY';

  // Behaviour
  bool verify = true;
  bool skipDuplicates = true;
  bool renameClips = false;
  bool makeProxies = false;
  bool sounds = true;
  bool autoSelectNewCard = true;

  // Room + staff
  String deviceMode = ''; // '', 'room', 'staff' or 'classic'
  String roomType = 'ingest'; // room computers: 'ingest' (cards in) or 'edit' (find + take home only)
  bool keepOpen = false; // room computers: closing needs the staff PIN
  String lastClearOut = ''; // the day this computer last ran the server clear-out
  String migrateJob = ''; // a migration that hasn't finished (JSON), so it can carry on
  int migrateSpeed = 0; // bytes a second at the last migration, for estimates
  bool apprenticePc = false; // the apprenticeship team's computer: no big shoot code screen (1.14), full files (1.15)
  bool startAtLogin = false;
  bool reopenIfClosed = false;
  int testDriveUntil = 0; // testing: footage drive allowed as a take-home destination until (ms)
  String roomName = 'Media Room';
  String bookings = ''; // one per line: "Mon 15:00-17:00 L3 Media Y1"
  String statsFolder = '';
  List<String> courses = ['L3 Media Y1', 'L3 Media Y2', 'Creative Media L2', 'Music Tech', 'Staff'];
  String staffPinHash = '';
  int keepLogsDays = 30;
  bool setupDone = false;
  bool reduceMotion = false;
  bool findFootage = true; // "Find my footage" button on room screens
  List<String> projects = []; // apprenticeship projects
  Map<String, String> cardNames = {}; // card identity -> "Cam B" etc.
  Map<String, String> cardCodes = {}; // card identity -> last shoot code (this computer only)
  Map<String, int> cardCopiedAt = {}; // card identity -> when it was last copied (for the "same shoot?" nudge)
  Map<String, String> projectLayouts = {}; // apprenticeship project -> layout
  String courseLayout = 'simple'; // layout for course / skip shoots
  bool writeCodeFile = true; // leave HOPPER-CODE.txt on the card after copying
  bool showTestFolders = false; // show plain folders in /Volumes as cards (testing)
  /// Where room copies go when the footage folder (server) isn't there.
  /// Empty = no fallback; students are told to get staff.
  String holdingFolder = '';
  bool showBigDrives = false; // drives over 1 TB show as cards (they're usually hard drives)
  List<String> ignoredDrives = []; // "name|total bytes" of drives staff said aren't cards
  bool allowAddFolder = true; // room screens: students can add a folder from a plugged-in drive
  bool allowOpenFolder = true; // Find my footage: "Open in File Explorer / Finder" button
  // Wrong-code and wrong-PIN lockouts are saved, so restarting Hopper doesn't reset them.
  int findLockLevel = 0;
  int findLockUntil = 0; // ms since epoch
  int pinWrong = 0;
  int pinLockUntil = 0; // ms since epoch
  List<String> presets = ['Normal footage', 'Podcast', 'Interview', 'Event', 'Photos', 'Short film'];

  // Updates
  String updateMode = 'auto'; // 'auto', 'ask' or 'off'
  int updateStartHour = 1;
  int updateEndHour = 5;
  bool betaUpdates = false;
  bool undoBadUpdate = true;
  bool showWhatsNew = true;
  String lastSeenVersion = '';
  String whatsNewUntil = '';

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final s = _prefs.getString('settings');
    if (s != null) {
      try {
        _fromJson(jsonDecode(s) as Map<String, dynamic>);
      } catch (_) {}
    }
    easyMode = startInEasyMode;
  }

  void update(void Function(Settings s) change) {
    change(this);
    _prefs.setString('settings', jsonEncode(_toJson()));
    notifyListeners();
  }

  Map<String, dynamic> _toJson() => {
        'themeMode': themeMode.index,
        'design': design,
        'onAirButton': onAirButton,
        'onAirAutoOff': onAirAutoOff,
        'onAirOffOnCard': onAirOffOnCard,
        'onAirCountdown': onAirCountdown,
        'onAirNeedsPin': onAirNeedsPin,
        'startInEasyMode': startInEasyMode,
        'mainDestination': mainDestination,
        'backupDestination': backupDestination,
        'mediaFolder': mediaFolder,
        'videoFolder': videoFolder,
        'photosFolder': photosFolder,
        'audioFolder': audioFolder,
        'rawFolder': rawFolder,
        'jpegFolder': jpegFolder,
        'splitByCamera': splitByCamera,
        'splitByDay': splitByDay,
        'newProjectFolders': newProjectFolders,
        'datePrefix': datePrefix,
        'dateFormat': dateFormat,
        'verify': verify,
        'skipDuplicates': skipDuplicates,
        'renameClips': renameClips,
        'makeProxies': makeProxies,
        'sounds': sounds,
        'autoSelectNewCard': autoSelectNewCard,
        'deviceMode': deviceMode,
        'roomType': roomType,
        'keepOpen': keepOpen,
        'apprenticePc': apprenticePc,
        'migrateJob': migrateJob,
        'lastClearOut': lastClearOut,
        'migrateSpeed': migrateSpeed,
        'startAtLogin': startAtLogin,
        'reopenIfClosed': reopenIfClosed,
        'testDriveUntil': testDriveUntil,
        'roomName': roomName,
        'bookings': bookings,
        'statsFolder': statsFolder,
        'courses': courses,
        'staffPinHash': staffPinHash,
        'keepLogsDays': keepLogsDays,
        'setupDone': setupDone,
        'reduceMotion': reduceMotion,
        'findFootage': findFootage,
        'projects': projects,
        'cardNames': cardNames,
        'cardCodes': cardCodes,
        'cardCopiedAt': cardCopiedAt,
        'projectLayouts': projectLayouts,
        'courseLayout': courseLayout,
        'writeCodeFile': writeCodeFile,
        'showTestFolders': showTestFolders,
        'holdingFolder': holdingFolder,
        'showBigDrives': showBigDrives,
        'ignoredDrives': ignoredDrives,
        'allowAddFolder': allowAddFolder,
        'allowOpenFolder': allowOpenFolder,
        'findLockLevel': findLockLevel,
        'findLockUntil': findLockUntil,
        'pinWrong': pinWrong,
        'pinLockUntil': pinLockUntil,
        'presets': presets,
        'updateMode': updateMode,
        'updateStartHour': updateStartHour,
        'updateEndHour': updateEndHour,
        'betaUpdates': betaUpdates,
        'undoBadUpdate': undoBadUpdate,
        'showWhatsNew': showWhatsNew,
        'lastSeenVersion': lastSeenVersion,
        'whatsNewUntil': whatsNewUntil,
      };

  void _fromJson(Map<String, dynamic> j) {
    T v<T>(String k, T fallback) => j[k] is T ? j[k] as T : fallback;
    final tm = v<int>('themeMode', themeMode.index);
    themeMode = ThemeMode.values[tm.clamp(0, ThemeMode.values.length - 1)];
    design = v('design', design) == 'pro' ? 'pro' : 'classic';
    onAirButton = v('onAirButton', onAirButton);
    onAirAutoOff = v('onAirAutoOff', onAirAutoOff);
    onAirOffOnCard = v('onAirOffOnCard', onAirOffOnCard);
    onAirCountdown = v('onAirCountdown', onAirCountdown);
    onAirNeedsPin = v('onAirNeedsPin', onAirNeedsPin);
    startInEasyMode = v('startInEasyMode', startInEasyMode);
    mainDestination = v('mainDestination', mainDestination);
    backupDestination = v('backupDestination', backupDestination);
    mediaFolder = v('mediaFolder', mediaFolder);
    videoFolder = v('videoFolder', videoFolder);
    photosFolder = v('photosFolder', photosFolder);
    audioFolder = v('audioFolder', audioFolder);
    rawFolder = v('rawFolder', rawFolder);
    jpegFolder = v('jpegFolder', jpegFolder);
    splitByCamera = v('splitByCamera', splitByCamera);
    splitByDay = v('splitByDay', splitByDay);
    if (j['newProjectFolders'] is List) {
      newProjectFolders = (j['newProjectFolders'] as List).map((e) => '$e').toList();
    }
    datePrefix = v('datePrefix', datePrefix);
    dateFormat = v('dateFormat', dateFormat);
    verify = v('verify', verify);
    skipDuplicates = v('skipDuplicates', skipDuplicates);
    renameClips = v('renameClips', renameClips);
    makeProxies = v('makeProxies', makeProxies);
    sounds = v('sounds', sounds);
    autoSelectNewCard = v('autoSelectNewCard', autoSelectNewCard);
    deviceMode = v('deviceMode', deviceMode);
    roomType = v('roomType', roomType);
    keepOpen = v('keepOpen', keepOpen);
    apprenticePc = v('apprenticePc', apprenticePc);
    migrateJob = v('migrateJob', migrateJob);
    lastClearOut = v('lastClearOut', lastClearOut);
    migrateSpeed = v('migrateSpeed', migrateSpeed);
    startAtLogin = v('startAtLogin', startAtLogin);
    reopenIfClosed = v('reopenIfClosed', reopenIfClosed);
    testDriveUntil = v('testDriveUntil', testDriveUntil);
    roomName = v('roomName', roomName);
    bookings = v('bookings', bookings);
    statsFolder = v('statsFolder', statsFolder);
    if (j['courses'] is List) courses = (j['courses'] as List).map((e) => '$e').toList();
    staffPinHash = v('staffPinHash', staffPinHash);
    keepLogsDays = v('keepLogsDays', keepLogsDays);
    setupDone = v('setupDone', setupDone);
    reduceMotion = v('reduceMotion', reduceMotion);
    findFootage = v('findFootage', findFootage);
    if (j['projects'] is List) projects = (j['projects'] as List).map((e) => '$e').toList();
    if (j['cardCopiedAt'] is Map) {
      cardCopiedAt = {
        for (final e in (j['cardCopiedAt'] as Map).entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt(),
      };
    }
    if (j['cardCodes'] is Map) {
      cardCodes = (j['cardCodes'] as Map).map((k, val) => MapEntry('$k', '$val'));
    }
    if (j['projectLayouts'] is Map) {
      projectLayouts = (j['projectLayouts'] as Map).map((k, val) => MapEntry('$k', '$val'));
    }
    courseLayout = v('courseLayout', courseLayout);
    writeCodeFile = v('writeCodeFile', writeCodeFile);
    showTestFolders = v('showTestFolders', showTestFolders);
    holdingFolder = v('holdingFolder', holdingFolder);
    showBigDrives = v('showBigDrives', showBigDrives);
    if (j['ignoredDrives'] is List) {
      ignoredDrives = [for (final e in j['ignoredDrives'] as List) if (e is String) e].take(100).toList();
    }
    allowAddFolder = v('allowAddFolder', allowAddFolder);
    allowOpenFolder = v('allowOpenFolder', allowOpenFolder);
    findLockLevel = v('findLockLevel', findLockLevel);
    findLockUntil = v('findLockUntil', findLockUntil);
    pinWrong = v('pinWrong', pinWrong);
    pinLockUntil = v('pinLockUntil', pinLockUntil);
    if (j['cardNames'] is Map) {
      cardNames = (j['cardNames'] as Map).map((k, val) => MapEntry('$k', '$val'));
    }
    if (j['presets'] is List) presets = (j['presets'] as List).map((e) => '$e').toList();
    updateMode = v('updateMode', updateMode);
    updateStartHour = v('updateStartHour', updateStartHour);
    updateEndHour = v('updateEndHour', updateEndHour);
    betaUpdates = v('betaUpdates', betaUpdates);
    undoBadUpdate = v('undoBadUpdate', undoBadUpdate);
    showWhatsNew = v('showWhatsNew', showWhatsNew);
    lastSeenVersion = v('lastSeenVersion', lastSeenVersion);
    whatsNewUntil = v('whatsNewUntil', whatsNewUntil);
  }

  /// True if [now] is inside the overnight update window (it can wrap midnight).
  bool inUpdateWindow(DateTime now) {
    final h = now.hour;
    if (updateStartHour == updateEndHour) return true;
    return updateStartHour < updateEndHour
        ? h >= updateStartHour && h < updateEndHour
        : h >= updateStartHour || h < updateEndHour;
  }

  /// Checks a PIN. Older PINs (plain SHA-256) still work and are upgraded
  /// to the stronger salted hash the first time they're used.
  bool checkPin(String pin) {
    if (staffPinHash.isEmpty) return true;
    final parts = staffPinHash.split(r'$');
    if (parts.length == 4 && parts[0] == 'pbkdf2') {
      final iters = int.tryParse(parts[1]) ?? 0;
      if (iters <= 0) return false;
      try {
        final salt = base64Url.decode(parts[2]);
        final want = base64Url.decode(parts[3]);
        return _sameBytes(_pbkdf2(pin, salt, iters), want);
      } catch (_) {
        return false;
      }
    }
    final ok = sha256.convert(utf8.encode('hopper:$pin')).toString() == staffPinHash;
    if (ok) update((s) => s.staffPinHash = hashPin(pin));
    return ok;
  }

  static const _pinIterations = 60000;

  /// The PIN in the format Hopper used before 1.7.2. Only written just
  /// before going back to an older version, so the PIN keeps working there.
  static String legacyPinHash(String pin) => sha256.convert(utf8.encode('hopper:$pin')).toString();

  bool get testDriveActive => testDriveUntil > DateTime.now().millisecondsSinceEpoch;

  /// A salted PBKDF2-SHA256 hash, so a copied settings file doesn't give the PIN away quickly.
  static String hashPin(String pin) {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final key = _pbkdf2(pin, salt, _pinIterations);
    return 'pbkdf2\$$_pinIterations\$${base64Url.encode(salt)}\$${base64Url.encode(key)}';
  }

  static List<int> _pbkdf2(String pin, List<int> salt, int iterations) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = List<int>.from(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Seconds until the PIN can be tried again (0 = now).
  int get pinWaitSeconds {
    final s = (pinLockUntil - DateTime.now().millisecondsSinceEpoch) ~/ 1000;
    return s > 0 ? s + 1 : 0;
  }

  /// Wrong PIN: after 5 tries it waits 1 minute, and longer each time after (up to 30).
  void pinFailed() {
    final n = pinWrong + 1;
    var until = pinLockUntil;
    if (n % 5 == 0) {
      final mins = min(30, 1 << ((n ~/ 5) - 1));
      until = DateTime.now().add(Duration(minutes: mins)).millisecondsSinceEpoch;
    }
    update((s) {
      s.pinWrong = n;
      s.pinLockUntil = until;
    });
  }

  void pinSucceeded() {
    if (pinWrong != 0 || pinLockUntil != 0) {
      update((s) {
        s.pinWrong = 0;
        s.pinLockUntil = 0;
      });
    }
  }

  /// This computer's own offload records (codes and numbers only), newest last.
  List<Map<String, dynamic>> localRecords() {
    final list = _prefs.getStringList('localRecords') ?? const [];
    final out = <Map<String, dynamic>>[];
    for (final s in list) {
      try {
        out.add(jsonDecode(s) as Map<String, dynamic>);
      } catch (_) {}
    }
    return out;
  }

  Future<void> saveLocalRecord(String id, Map<String, dynamic> json) async {
    final list = (_prefs.getStringList('localRecords') ?? <String>[]).where((s) => !s.contains('"id":"$id"')).toList();
    list.add(jsonEncode(json));
    final cutoff = DateTime.now().subtract(const Duration(days: 200));
    final kept = list.where((s) {
      try {
        final t = DateTime.parse('${(jsonDecode(s) as Map)['time']}');
        return t.isAfter(cutoff);
      } catch (_) {
        return false;
      }
    }).toList();
    await _prefs.setStringList('localRecords', kept.length > 3000 ? kept.sublist(kept.length - 3000) : kept);
  }

  /// Card memory: fingerprints of files that were copied AND checked.
  Set<String> loadHistory() => (_prefs.getStringList('history') ?? const []).toSet();

  Future<void> addHistory(Iterable<String> signatures) async {
    final list = _prefs.getStringList('history') ?? <String>[];
    final set = list.toSet();
    for (final s in signatures) {
      if (set.add(s)) list.add(s);
    }
    // Keep the newest 60,000 files so it never grows forever.
    final trimmed = list.length > 60000 ? list.sublist(list.length - 60000) : list;
    await _prefs.setStringList('history', trimmed);
  }

  Future<void> clearHistory() => _prefs.remove('history');
}
