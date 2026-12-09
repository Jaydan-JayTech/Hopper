import 'dart:convert';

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
