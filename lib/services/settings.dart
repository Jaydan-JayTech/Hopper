import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Everything a teacher/technician might want to change once, then forget.
class Settings extends ChangeNotifier {
  late SharedPreferences _prefs;

  ThemeMode themeMode = ThemeMode.system;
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
  Map<String, String> projectLayouts = {}; // apprenticeship project -> layout
  String courseLayout = 'simple'; // layout for course / skip shoots
  bool writeCodeFile = true; // leave HOPPER-CODE.txt on the card after copying
  bool showTestFolders = false; // show plain folders in /Volumes as cards (testing)
  bool allowAddFolder = true; // room screens: students can add a folder from a plugged-in drive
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
        'projectLayouts': projectLayouts,
        'courseLayout': courseLayout,
        'writeCodeFile': writeCodeFile,
        'showTestFolders': showTestFolders,
        'allowAddFolder': allowAddFolder,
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
    if (j['cardCodes'] is Map) {
      cardCodes = (j['cardCodes'] as Map).map((k, val) => MapEntry('$k', '$val'));
    }
    if (j['projectLayouts'] is Map) {
      projectLayouts = (j['projectLayouts'] as Map).map((k, val) => MapEntry('$k', '$val'));
    }
    courseLayout = v('courseLayout', courseLayout);
    writeCodeFile = v('writeCodeFile', writeCodeFile);
    showTestFolders = v('showTestFolders', showTestFolders);
    allowAddFolder = v('allowAddFolder', allowAddFolder);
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

  bool checkPin(String pin) => staffPinHash.isEmpty || hashPin(pin) == staffPinHash;
  static String hashPin(String pin) => sha256.convert(utf8.encode('hopper:$pin')).toString();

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
