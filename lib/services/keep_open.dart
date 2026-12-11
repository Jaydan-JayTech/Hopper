import 'dart:io';

import 'package:path/path.dart' as p;

import 'settings.dart';
import 'system.dart';

/// "Keep Hopper open" for room computers:
///  * start at login
///  * reopen if it's force quit (Mac: launchd; Windows: a small hidden watcher)
///  * when staff close it with their PIN, a "staff closed it" note stops the
///    reopen until Hopper is started again.
///
/// No app can stop a force quit completely, which is why reopening exists.
/// Login items take effect from the next login.
class KeepOpen {
  static const _label = 'uk.hopper.app';

  static String get _supportDir => SystemTools.dataDir;
  static File get _staffClosedFlag => File(p.join(_supportDir, 'staff-closed'));

  /// Call when Hopper starts: it's open again, so reopening is back on.
  static Future<void> started() async {
    try {
      if (await _staffClosedFlag.exists()) await _staffClosedFlag.delete();
    } catch (_) {}
  }

  /// Call when staff close Hopper on purpose, so it isn't reopened.
  static Future<void> staffClosed() async {
    try {
      await Directory(_supportDir).create(recursive: true);
      await _staffClosedFlag.writeAsString(DateTime.now().toIso8601String());
    } catch (_) {}
  }

  /// Writes or removes the login item to match the settings.
  static Future<String?> apply(Settings s) async {
    final room = s.deviceMode == 'room';
    final atLogin = room && s.startAtLogin;
    final reopen = room && s.reopenIfClosed;
    try {
      if (Platform.isMacOS) return await _applyMac(atLogin, reopen);
      if (Platform.isWindows) return await _applyWindows(atLogin, reopen);
    } catch (e) {
      return '$e';
    }
    return null;
  }

  // ---------- Mac: a LaunchAgent ----------

  static Future<String?> _applyMac(bool atLogin, bool reopen) async {
    final home = Platform.environment['HOME'] ?? '';
    if (home.isEmpty) return 'No home folder';
    final plist = File(p.join(home, 'Library', 'LaunchAgents', '$_label.plist'));
    if (!atLogin && !reopen) {
      if (await plist.exists()) await plist.delete();
      return null;
    }
    final exe = Platform.resolvedExecutable; // …/Hopper.app/Contents/MacOS/Hopper
    String esc(String v) => v.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    await plist.parent.create(recursive: true);
    await plist.writeAsString('''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$_label</string>
  <key>ProgramArguments</key><array><string>${esc(exe)}</string></array>
  <key>RunAtLoad</key><${atLogin ? 'true' : 'false'}/>
${reopen ? '''  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key><false/>
  </dict>
  <key>ThrottleInterval</key><integer>5</integer>
''' : ''}</dict>
</plist>
''');
    return null;
  }

  // ---------- Windows: Run key + hidden watcher ----------

  static const _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

  static Future<String?> _applyWindows(bool atLogin, bool reopen) async {
    final exe = Platform.resolvedExecutable;
    if (atLogin) {
      await Process.run('reg', ['add', _runKey, '/v', 'Hopper', '/t', 'REG_SZ', '/d', '"$exe"', '/f']);
    } else {
      await Process.run('reg', ['delete', _runKey, '/v', 'Hopper', '/f']);
    }
    final script = File(p.join(_supportDir, 'keep-open.ps1'));
    if (reopen) {
      String q(String v) => "'${v.replaceAll("'", "''")}'";
      final name = p.basenameWithoutExtension(exe);
      await Directory(_supportDir).create(recursive: true);
      // Every 5 seconds: if Hopper isn't running and staff didn't close it, start it.
      await script.writeAsString('''
\$exe = ${q(exe)}
\$flag = ${q(_staffClosedFlag.path)}
while (\$true) {
  if (-not (Get-Process -Name ${q(name)} -ErrorAction SilentlyContinue) -and -not (Test-Path -LiteralPath \$flag)) {
    Start-Process -FilePath \$exe
  }
  Start-Sleep -Seconds 5
}
''');
      final cmd = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "${script.path}"';
      await Process.run('reg', ['add', _runKey, '/v', 'HopperKeepOpen', '/t', 'REG_SZ', '/d', cmd, '/f']);
      // Start the watcher now too, unless one is already running.
      final running = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { \$_.CommandLine -like '*keep-open.ps1*' } | Measure-Object | Select-Object -ExpandProperty Count",
      ]);
      if ((int.tryParse('${running.stdout}'.trim()) ?? 0) == 0) {
        await Process.start('powershell.exe', ['-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', script.path],
            mode: ProcessStartMode.detached);
      }
    } else {
      await Process.run('reg', ['delete', _runKey, '/v', 'HopperKeepOpen', '/f']);
      // Stop a running watcher.
      await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { \$_.CommandLine -like '*keep-open.ps1*' } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }",
      ]);
      try {
        if (await script.exists()) await script.delete();
      } catch (_) {}
    }
    return null;
  }
}
