import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// A drive or mounted volume on this computer.
class Volume {
  Volume(this.path, this.name);
  final String path;
  final String name;
}

/// Everything that is different on macOS and Windows lives here.
class SystemTools {
  static bool get isMac => Platform.isMacOS;
  static bool get isWindows => Platform.isWindows;

  static Set<String>? _mountCache;
  static DateTime _mountCacheAt = DateTime(2000);

  /// Real mount points on a Mac (from `mount`). A plain folder someone made
  /// inside /Volumes (e.g. a test "Fake_SD_Card") isn't in this list.
  static Future<Set<String>?> _macMounts() async {
    if (_mountCache != null && DateTime.now().difference(_mountCacheAt).inSeconds < 3) return _mountCache;
    try {
      final r = await Process.run('/sbin/mount', []);
      final out = <String>{};
      for (final line in (r.stdout as String).split('\n')) {
        final m = RegExp(r' on (/Volumes/.+?) \(').firstMatch(line);
        if (m != null) out.add(m.group(1)!);
      }
      _mountCache = out;
      _mountCacheAt = DateTime.now();
      return out;
    } catch (_) {
      return null; // couldn't tell: show everything, like before
    }
  }

  /// Removable-looking drives: /Volumes/* on Mac, drive letters (not C:) on Windows.
  /// Plain folders in /Volumes are skipped unless [includePlainFolders].
  static Future<List<Volume>> listVolumes({bool includePlainFolders = false}) async {
    final out = <Volume>[];
    if (isMac) {
      final dir = Directory('/Volumes');
      if (!dir.existsSync()) return out;
      final mounts = includePlainFolders ? null : await _macMounts();
      for (final e in dir.listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        // The boot disk shows up as a link to "/"; skip it.
        if (e is Link) continue;
        if (e is! Directory) continue;
        if (mounts != null && !mounts.contains(e.path)) continue;
        out.add(Volume(e.path, name));
      }
    } else if (isWindows) {
      final system = (Platform.environment['SystemDrive'] ?? 'C:').toUpperCase();
      for (var code = 'A'.codeUnitAt(0); code <= 'Z'.codeUnitAt(0); code++) {
        final letter = String.fromCharCode(code);
        if ('$letter:' == system || letter == 'A' || letter == 'B') continue;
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
        await Process.run('cmd', ['/c', 'start', '', path]);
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
