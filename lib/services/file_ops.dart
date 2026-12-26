// Files (1.15): what each computer can see, and the safe file actions.
//
// Who sees what is set by the computer, not by a login:
// - Apprenticeship computers, staff office computers and staff (PIN) get
//   full access: every drive, this computer and the server, with Delete.
// - Room computers (students) see plugged-in drives plus Movies, Documents
//   and Downloads. They can copy, move, rename and make folders. No Delete,
//   and never the server (their footage there is in Find my footage).
//
// Hopper never deletes for good from here. On this computer or a drive,
// Delete goes to the Trash / Recycle Bin. On the server it goes to
// "_Deleted" in Hopper's folder, kept 30 days, then cleared.
import 'dart:io';

import 'package:path/path.dart' as p;

import 'system.dart';

enum FileAccess { student, full }

enum PlaceKind { drive, folder, server, computer }

class Place {
  const Place(this.name, this.path, this.kind);
  final String name;
  final String path;
  final PlaceKind kind;
}

class FileEntry {
  FileEntry(this.path, this.isDir, this.size, this.modified);
  final String path;
  final bool isDir;
  final int size;
  final DateTime modified;
  String get name => p.basename(path);

  /// "Folder", "Video", "Photo", "RAW photo", "Audio", or the extension.
  String get kind {
    if (isDir) return 'Folder';
    final e = p.extension(path).toLowerCase().replaceFirst('.', '');
    const video = {
      'mp4',
      'mov',
      'mxf',
      'avi',
      'mts',
      'm4v',
      'mkv',
      'braw',
      'r3d',
      'insv',
      'lrv'
    };
    const photo = {'jpg', 'jpeg', 'png', 'heic', 'tif', 'tiff', 'gif', 'webp'};
    const raw = {'arw', 'cr2', 'cr3', 'nef', 'raf', 'dng', 'orf', 'rw2'};
    const audio = {'wav', 'mp3', 'aac', 'm4a', 'flac', 'aif', 'aiff'};
    if (video.contains(e)) return 'Video';
    if (photo.contains(e)) return 'Photo';
    if (raw.contains(e)) return 'RAW photo';
    if (audio.contains(e)) return 'Audio';
    if (e == 'prproj') return 'Premiere project';
    return e.isEmpty ? 'File' : e.toUpperCase();
  }
}

class FileOpError implements Exception {
  FileOpError(this.message);
  final String message;
  @override
  String toString() => message;
}

class FileOps {
  FileOps(
      {required this.access,
      required this.serverFolder,
      String? home,
      this.drives = const []})
      : home = home ??
            (Platform.environment['HOME'] ??
                Platform.environment['USERPROFILE'] ??
                '');

  final FileAccess access;

  /// Hopper's folder on the server (Settings: where footage goes). Empty if not set.
  final String serverFolder;
  final String home;

  /// Plugged-in drives and cards.
  final List<Volume> drives;

  bool get full => access == FileAccess.full;
  bool get canDelete => full;

  /// "Movies" on a Mac is "Videos" on Windows.
  String get _moviesName => Platform.isWindows ? 'Videos' : 'Movies';

  /// The places on the left, in order.
  List<Place> places() {
    final out = <Place>[
      for (final d in drives) Place(d.name, d.path, PlaceKind.drive),
    ];
    for (final (name, folder) in [
      (_moviesName, _moviesName),
      ('Documents', 'Documents'),
      ('Downloads', 'Downloads')
    ]) {
      final path = p.join(home, folder);
      if (Directory(path).existsSync()) {
        out.add(Place(name, path, PlaceKind.folder));
      }
    }
    if (full) {
      final desktop = p.join(home, 'Desktop');
      if (Directory(desktop).existsSync()) {
        out.add(Place('Desktop', desktop, PlaceKind.folder));
      }
      if (home.isNotEmpty) out.add(Place('Home', home, PlaceKind.folder));
      if (serverFolder.isNotEmpty && Directory(serverFolder).existsSync()) {
        out.add(Place('Server', serverFolder, PlaceKind.server));
      }
      out.add(Place(
          'This computer',
          Platform.isWindows
              ? (Platform.environment['SystemDrive'] ?? 'C:') + r'\'
              : '/',
          PlaceKind.computer));
    }
    return out;
  }

  /// The top folders a student may be in. Full access: everywhere.
  List<String> get _studentRoots => [
        for (final d in drives) d.path,
        p.join(home, _moviesName),
        p.join(home, 'Documents'),
        p.join(home, 'Downloads'),
      ];

  bool allowed(String path) {
    if (full) return true;
    final n = p.normalize(path);
    // Never the server, even if it's mounted like a drive.
    if (serverFolder.isNotEmpty && _within(n, serverFolder)) return false;
    return _studentRoots.any((r) => _within(n, r));
  }

  /// The top of the place [path] is in (students can't go above it).
  String? rootOf(String path) {
    final n = p.normalize(path);
    final roots = full ? places().map((e) => e.path).toList() : _studentRoots;
    String? best;
    for (final r in roots) {
      if (_within(n, r) && (best == null || r.length > best.length)) best = r;
    }
    return best;
  }

  bool isOnServer(String path) =>
      serverFolder.isNotEmpty && _within(p.normalize(path), serverFolder);

  static bool _within(String path, String root) {
    final a = p.normalize(path), b = p.normalize(root);
    return p.equals(a, b) || p.isWithin(b, a);
  }

  /// Folders first, then files, A–Z. Hidden files and Hopper's own working
  /// files are left out.
  List<FileEntry> list(String dir) {
    if (!allowed(dir)) {
      throw FileOpError('You can’t open that folder on this computer.');
    }
    final out = <FileEntry>[];
    try {
      for (final e in Directory(dir).listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (name.startsWith('.') || name.startsWith(r'$')) continue;
        if (name == '_Deleted' && isOnServer(dir)) continue;
        try {
          final st = e.statSync();
          if (st.type == FileSystemEntityType.directory) {
            out.add(FileEntry(e.path, true, 0, st.modified));
          } else if (st.type == FileSystemEntityType.file) {
            out.add(FileEntry(e.path, false, st.size, st.modified));
          }
        } catch (_) {}
      }
    } on FileSystemException catch (e) {
      throw FileOpError(
          'Couldn’t open this folder (${e.osError?.message ?? e.message}).');
    }
    out.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  /// A problem with a file or folder name, or null if it's fine.
  static String? nameProblem(String name) {
    final n = name.trim();
    if (n.isEmpty) return 'Type a name.';
    if (n == '.' || n == '..' || n.startsWith('.')) {
      return 'Names can’t start with a full stop.';
    }
    if (RegExp(r'[/\\:*?"<>|]').hasMatch(n)) {
      return r'Names can’t have / \ : * ? " < > or |.';
    }
    if (n.length > 200) return 'That name is too long.';
    return null;
  }

  String newFolder(String dir, String name) {
    final problem = nameProblem(name);
    if (problem != null) throw FileOpError(problem);
    if (!allowed(dir)) throw FileOpError('You can’t make folders there.');
    final path = p.join(dir, name.trim());
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
      throw FileOpError(
          'There’s already something called “${name.trim()}” here.');
    }
    Directory(path).createSync();
    return path;
  }

  String rename(String path, String name) {
    final problem = nameProblem(name);
    if (problem != null) throw FileOpError(problem);
    if (!allowed(path)) throw FileOpError('You can’t rename that.');
    if (rootOf(path) != null && p.equals(rootOf(path)!, path)) {
      throw FileOpError('You can’t rename a drive or a main folder here.');
    }
    final target = p.join(p.dirname(path), name.trim());
    if (p.equals(target, path)) return path;
    final caseOnly = target.toLowerCase() == path.toLowerCase();
    if (!caseOnly &&
        FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      throw FileOpError(
          'There’s already something called “${name.trim()}” here.');
    }
    try {
      if (FileSystemEntity.isDirectorySync(path)) {
        Directory(path).renameSync(target);
      } else {
        File(path).renameSync(target);
      }
    } on FileSystemException catch (e) {
      throw FileOpError(
          'Couldn’t rename it (${e.osError?.message ?? e.message}).');
    }
    return target;
  }

  /// When something deleted from the server is cleared for good.
  static DateTime keptUntil(DateTime deletedOn) =>
      deletedOn.add(const Duration(days: 30));

  /// Delete: to the Trash / Recycle Bin, or to the server's _Deleted folder.
  /// Never deletes for good. Returns where it went.
  Future<String> delete(String path, {DateTime? now}) async {
    if (!canDelete) {
      throw FileOpError(
          'Delete is only on apprenticeship computers and for staff.');
    }
    if (!allowed(path)) throw FileOpError('You can’t delete that.');
    final root = rootOf(path);
    if (root != null && p.equals(root, path)) {
      throw FileOpError('You can’t delete a drive or a main folder.');
    }
    if (isOnServer(path)) return _toServerBin(path, now ?? DateTime.now());
    await _toTrash(path);
    return Platform.isWindows ? 'the Recycle Bin' : 'the Trash';
  }

  Future<String> _toServerBin(String path, DateTime now) async {
    final day = '${now.year}-${_two(now.month)}-${_two(now.day)}';
    final rel = p.relative(path, from: serverFolder);
    var target = p.join(serverFolder, '_Deleted', day, rel);
    var n = 2;
    while (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      target = p.join(serverFolder, '_Deleted', day,
          '${p.withoutExtension(rel)} ($n)${p.extension(rel)}');
      n++;
    }
    Directory(p.dirname(target)).createSync(recursive: true);
    try {
      if (FileSystemEntity.isDirectorySync(path)) {
        Directory(path).renameSync(target);
      } else {
        File(path).renameSync(target);
      }
    } on FileSystemException catch (e) {
      throw FileOpError(
          'Couldn’t move it to Hopper’s Deleted folder (${e.osError?.message ?? e.message}). Nothing was deleted.');
    }
    return '_Deleted';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  Future<void> _toTrash(String path) async {
    ProcessResult? r;
    if (Platform.isMacOS) {
      final safe = path.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
      r = await SystemTools.runWithTimeout(
          'osascript',
          [
            '-e',
            'tell application "Finder" to delete (POSIX file "$safe" as alias)'
          ],
          const Duration(seconds: 30));
    } else if (Platform.isWindows) {
      final safe = path.replaceAll("'", "''");
      final how = FileSystemEntity.isDirectorySync(path)
          ? 'DeleteDirectory'
          : 'DeleteFile';
      r = await SystemTools.runWithTimeout(
          'powershell',
          [
            '-NoProfile',
            '-Command',
            "Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.FileIO.FileSystem]::$how('$safe','OnlyErrorDialogs','SendToRecycleBin')",
          ],
          const Duration(seconds: 60));
    }
    if (r == null ||
        r.exitCode != 0 ||
        FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
      throw FileOpError(
          'Couldn’t move it to the ${Platform.isWindows ? 'Recycle Bin' : 'Trash'}. Nothing was deleted.');
    }
  }

  /// Clears days in the server's _Deleted folder older than 30 days.
  /// Returns how many day folders were cleared.
  static int clearOldDeleted(String serverFolder, {DateTime? now}) {
    if (serverFolder.isEmpty) return 0;
    final bin = Directory(p.join(serverFolder, '_Deleted'));
    if (!bin.existsSync()) return 0;
    final today = now ?? DateTime.now();
    var cleared = 0;
    for (final d in bin.listSync(followLinks: false).whereType<Directory>()) {
      final day = DateTime.tryParse(p.basename(d.path));
      if (day == null) continue; // only Hopper's own dated folders
      if (today.isAfter(keptUntil(day).add(const Duration(days: 1)))) {
        try {
          d.deleteSync(recursive: true);
          cleared++;
        } catch (_) {}
      }
    }
    return cleared;
  }
}
