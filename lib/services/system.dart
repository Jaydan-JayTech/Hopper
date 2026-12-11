import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// A drive or mounted volume on this computer.
class Volume {
  Volume(this.path, this.name, {this.readOnly = false});
  final String path;
  final String name;
  /// Can't be written to (a write-protected card, or a disk image).
  final bool readOnly;
}

/// Everything that is different on macOS and Windows lives here.
class SystemTools {
  static bool get isMac => Platform.isMacOS;
  static bool get isWindows => Platform.isWindows;

  static Set<String>? _mountCache;
  static Set<String> _readOnlyMounts = {};
  static DateTime _mountCacheAt = DateTime(2000);

  /// macOS system volumes that can show up in /Volumes but are never cards or drives.
  static const _systemVolumes = {'recovery', 'preboot', 'vm', 'update', 'data', 'macintosh hd'};

  /// Network file systems: a server share is never treated as a card or a drive.
  static const _networkFs = {'smbfs', 'afpfs', 'nfs', 'webdav', 'cifs', 'ftp'};

  /// Real, local mount points on a Mac (from `mount`). Plain folders someone made
  /// inside /Volumes (e.g. a test "Fake_SD_Card") and server shares aren't in it.
  static Future<Set<String>?> _macMounts() async {
    if (_mountCache != null && DateTime.now().difference(_mountCacheAt).inSeconds < 3) return _mountCache;
    try {
      final r = await Process.run('/sbin/mount', []);
      final out = <String>{};
      final ro = <String>{};
      for (final line in (r.stdout as String).split('\n')) {
        final m = RegExp(r' on (/Volumes/.+?) \((\w+)([^)]*)\)').firstMatch(line);
        if (m == null || _networkFs.contains(m.group(2)!.toLowerCase())) continue;
        out.add(m.group(1)!);
        if (m.group(3)!.contains('read-only')) ro.add(m.group(1)!);
      }
      _readOnlyMounts = ro;
      _mountCache = out;
      _mountCacheAt = DateTime.now();
      return out;
    } catch (_) {
      return null; // couldn't tell: show everything, like before
    }
  }

  static bool _hasAppAtTop(String path) {
    try {
      return Directory(path).listSync(followLinks: false).any((e) => e.path.toLowerCase().endsWith('.app'));
    } catch (_) {
      return false;
    }
  }

  /// Every mount point under /Volumes, network or not (to tell test folders apart).
  static Future<Set<String>> _macAllMounts() async {
    try {
      final r = await Process.run('/sbin/mount', []);
      return {
        for (final line in (r.stdout as String).split('\n'))
          if (RegExp(r' on (/Volumes/.+?) \(').firstMatch(line) case final m?) m.group(1)!,
      };
    } catch (_) {
      return {};
    }
  }

  static Map<String, int>? _driveTypes;
  static DateTime _driveTypesAt = DateTime(2000);

  /// Windows drive types by letter ("E:" -> 2 removable, 3 fixed, 4 network, 5 CD).
  static Future<Map<String, int>?> _windowsDriveTypes() async {
    if (_driveTypes != null && DateTime.now().difference(_driveTypesAt).inSeconds < 10) return _driveTypes;
    try {
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        r'Get-CimInstance Win32_LogicalDisk | ForEach-Object { "$($_.DeviceID)|$($_.DriveType)" }',
      ]);
      final out = <String, int>{};
      for (final line in (r.stdout as String).split('\n')) {
        final parts = line.trim().split('|');
        if (parts.length == 2) out[parts[0].toUpperCase()] = int.tryParse(parts[1]) ?? 0;
      }
      _driveTypes = out;
      _driveTypesAt = DateTime.now();
      return out;
    } catch (_) {
      return null;
    }
  }

  /// Runs a tool (FFmpeg) and kills it if it takes too long, so a broken or
  /// crafted file can't leave it running in the background.
  static Future<ProcessResult?> runWithTimeout(String exe, List<String> args, Duration limit) async {
    try {
      final proc = await Process.start(exe, args);
      final out = proc.stdout.transform(const SystemEncoding().decoder).join();
      final err = proc.stderr.transform(const SystemEncoding().decoder).join();
      final code = await proc.exitCode.timeout(limit, onTimeout: () {
        proc.kill(ProcessSignal.sigkill);
        return -1;
      });
      return ProcessResult(proc.pid, code, await out, await err);
    } catch (_) {
      return null;
    }
  }

  /// Removable-looking drives: /Volumes/* on Mac, drive letters (not C:) on Windows.
  /// Plain folders in /Volumes are skipped unless [includePlainFolders].
  static Future<List<Volume>> listVolumes({bool includePlainFolders = false}) async {
    final out = <Volume>[];
    if (isMac) {
      final dir = Directory('/Volumes');
      if (!dir.existsSync()) return out;
      final mounts = await _macMounts();
      final all = includePlainFolders ? await _macAllMounts() : null;
      for (final e in dir.listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        // The boot disk shows up as a link to "/"; skip it.
        if (e is Link) continue;
        if (e is! Directory) continue;
        if (mounts != null && !mounts.contains(e.path)) {
          // Test folders are allowed when asked, but never server shares.
          if (all == null || all.contains(e.path)) continue;
        }
        if (_systemVolumes.contains(name.toLowerCase())) continue;
        final readOnly = _readOnlyMounts.contains(e.path);
        // A read-only disk with an app at the top is an installer (e.g. the Hopper DMG).
        if (readOnly && _hasAppAtTop(e.path)) continue;
        out.add(Volume(e.path, name, readOnly: readOnly));
      }
    } else if (isWindows) {
      final system = (Platform.environment['SystemDrive'] ?? 'C:').toUpperCase();
      final types = await _windowsDriveTypes();
      for (var code = 'A'.codeUnitAt(0); code <= 'Z'.codeUnitAt(0); code++) {
        final letter = String.fromCharCode(code);
        if ('$letter:' == system || letter == 'A' || letter == 'B') continue;
        // 4 = network drive (e.g. a mapped server share), 5 = CD/DVD.
        final type = types?['$letter:'];
        if (type == 4 || type == 5) continue;
        final root = '$letter:\\';
        try {
          if (!Directory(root).existsSync()) continue;
        } catch (_) {
          continue;
        }
        out.add(Volume(root, await _windowsLabel(letter) ?? '$letter: drive'));
      }
    }
    return out;
  }

  static Future<String?> _windowsLabel(String letter) async {
    try {
      final r = await Process.run('cmd', ['/c', 'vol', '$letter:']);
      final line = (r.stdout as String).split('\n').first.trim();
      final i = line.indexOf(' is ');
      if (i < 0 || line.contains('has no label')) return null;
      return line.substring(i + 4).trim();
    } catch (_) {
      return null;
    }
  }

  /// (total, free) bytes for the disk holding [path], or null if unknown.
  static Future<(int, int)?> diskSpace(String path) async {
    try {
      if (isMac) {
        final r = await Process.run('df', ['-k', path]);
        final lines = (r.stdout as String).trim().split('\n');
        if (lines.length < 2) return null;
        final parts = lines[1].split(RegExp(r'\s+'));
        if (parts.length < 4) return null;
        return (int.parse(parts[1]) * 1024, int.parse(parts[3]) * 1024);
      }
      if (isWindows) {
        final m = RegExp(r'^([A-Za-z]):').firstMatch(path);
        if (m == null) return null; // network paths: unknown
        final letter = m.group(1)!;
        final r = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          '\$d = Get-PSDrive $letter; @{used=\$d.Used; free=\$d.Free} | ConvertTo-Json -Compress'
        ]);
        final j = jsonDecode((r.stdout as String).trim()) as Map<String, dynamic>;
        final used = (j['used'] as num?)?.toInt() ?? 0;
        final free = (j['free'] as num?)?.toInt() ?? 0;
        return (used + free, free);
      }
    } catch (_) {}
    return null;
  }

  static Future<void> openFolder(String path) async {
    try {
      if (isMac) {
        await Process.run('open', [path]);
      } else if (isWindows) {
        await Process.run('explorer', [path]);
      }
    } catch (_) {}
  }

  static Future<void> openFile(String path) async {
    try {
      if (isMac) {
        await Process.run('open', [path]);
      } else if (isWindows) {
        // explorer.exe opens a file with its default app without going
        // through cmd, so odd characters in file names can't run commands.
        await Process.run('explorer', [path]);
      }
    } catch (_) {}
  }

  /// Safely ejects a card. Returns null on success, or a message.
  static Future<String?> eject(String volumePath) async {
    try {
      if (isMac) {
        final r = await Process.run('diskutil', ['eject', volumePath]);
        return r.exitCode == 0 ? null : (r.stderr as String).trim();
      }
      if (isWindows) {
        final drive = volumePath.substring(0, 2);
        final r = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          "(New-Object -ComObject Shell.Application).Namespace(17).ParseName('$drive').InvokeVerb('Eject')"
        ]);
        await Future<void>.delayed(const Duration(seconds: 2));
        if (Directory(volumePath).existsSync()) {
          return r.exitCode == 0
              ? 'Windows is still using the card. Close any open files and try again.'
              : (r.stderr as String).trim();
        }
        return null;
      }
    } catch (e) {
      return e.toString();
    }
    return 'Eject is not supported on this computer.';
  }

  static Future<void> playDoneSound() async {
    try {
      if (isMac) {
        await Process.start('afplay', ['/System/Library/Sounds/Glass.aiff'],
            mode: ProcessStartMode.detached);
      } else if (isWindows) {
        await Process.start('powershell',
            ['-NoProfile', '-Command', '[System.Media.SystemSounds]::Asterisk.Play(); Start-Sleep -m 800'],
            mode: ProcessStartMode.detached);
      }
    } catch (_) {}
  }

  static Future<void> playErrorSound() async {
    try {
      if (isMac) {
        await Process.start('afplay', ['/System/Library/Sounds/Basso.aiff'],
            mode: ProcessStartMode.detached);
      } else if (isWindows) {
        await Process.start('powershell',
            ['-NoProfile', '-Command', '[System.Media.SystemSounds]::Hand.Play(); Start-Sleep -m 800'],
            mode: ProcessStartMode.detached);
      }
    } catch (_) {}
  }

  static String? _ffmpeg;
  static String? _ffprobe;
  static bool _looked = false;

  /// Hopper's own folder for data like a downloaded FFmpeg.
  static String get dataDir {
    if (isWindows) {
      final base = Platform.environment['LOCALAPPDATA'] ?? Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
      return p.join(base, 'Hopper');
    }
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    return p.join(home, 'Library', 'Application Support', 'Hopper');
  }

  static String get ffmpegDir => p.join(dataDir, 'ffmpeg');

  /// Forget what was found so the next findFfmpeg() looks again.
  static void resetFfmpeg() {
    _looked = false;
    _ffmpeg = null;
    _ffprobe = null;
  }

  /// Looks for FFmpeg (used for thumbnails, clip details and proxies).
  static Future<void> findFfmpeg() async {
    if (_looked) return;
    _looked = true;
    _ffmpeg = await _which('ffmpeg');
    _ffprobe = await _which('ffprobe');
  }

  static String? get ffmpeg => _ffmpeg;
  static String? get ffprobe => _ffprobe;

  static Future<String?> _which(String tool) async {
    final own = p.join(ffmpegDir, isWindows ? '$tool.exe' : tool);
    if (File(own).existsSync()) return own;
    final candidates = <String>[];
    if (isMac) {
      candidates.addAll(['/opt/homebrew/bin/$tool', '/usr/local/bin/$tool', '/usr/bin/$tool']);
    }
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    try {
      final r = await Process.run(isWindows ? 'where' : 'which', [tool]);
      if (r.exitCode == 0) {
        final first = (r.stdout as String).trim().split(RegExp(r'[\r\n]+')).first.trim();
        if (first.isNotEmpty) return first;
      }
    } catch (_) {}
    return null;
  }
}

String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var u = 0;
  while (v >= 1000 && u < units.length - 1) {
    v /= 1000;
    u++;
  }
  return '${v.toStringAsFixed(v >= 100 || u == 0 ? 0 : 1)} ${units[u]}';
}

String formatDuration(Duration d) {
  if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
  if (d.inMinutes > 0) return '${d.inMinutes}m ${d.inSeconds.remainder(60).toString().padLeft(2, '0')}s';
  return '${d.inSeconds}s';
}

String twoDigits(int n) => n.toString().padLeft(2, '0');

String formatDate(DateTime d, String pattern) => pattern
    .replaceAll('YYYY', d.year.toString())
    .replaceAll('MM', twoDigits(d.month))
    .replaceAll('DD', twoDigits(d.day));
