import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Both values are filled in by GitHub Actions when it builds the app
/// (--dart-define), so the updater always looks at the repo it was built from.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');
const githubRepo = String.fromEnvironment('GITHUB_REPO', defaultValue: '');

class UpdateInfo {
  UpdateInfo({
    required this.version,
    required this.notes,
    required this.downloadUrl,
    required this.assetName,
    required this.size,
    required this.pageUrl,
    this.sha256 = '',
  });
  final String version;
  final String notes;
  final String downloadUrl;
  final String assetName;
  final int size;
  final String pageUrl;
  /// GitHub's SHA-256 of the installer ("digest" on the release asset), if it gave one.
  final String sha256;
}

String _assetSha256(Map<String, dynamic> asset) {
  final d = '${asset['digest'] ?? ''}';
  return d.startsWith('sha256:') ? d.substring(7).toLowerCase() : '';
}

enum UpdateStage { idle, checking, upToDate, available, downloading, installing, failed }

/// Checks GitHub Releases for a newer Hopper, downloads the installer for this
/// computer and installs it, then reopens Hopper.
class Updater extends ChangeNotifier {
  UpdateStage stage = UpdateStage.idle;
  UpdateInfo? available;
  double progress = 0;
  String? error;
  DateTime? lastChecked;

  bool get enabled => githubRepo.isNotEmpty;

  /// Set from Settings before each check / install.
  bool beta = false;
  bool undoBadUpdate = true;
  bool get busy => stage == UpdateStage.checking || stage == UpdateStage.downloading || stage == UpdateStage.installing;

  static List<int> _parse(String v) {
    final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    return clean.split('.').map((s) => int.tryParse(s) ?? 0).toList();
  }

  /// True if [a] is newer than [b].
  static bool isNewer(String a, String b) {
    final x = _parse(a);
    final y = _parse(b);
    for (var i = 0; i < 3; i++) {
      final xi = i < x.length ? x[i] : 0;
      final yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi > yi;
    }
    return false;
  }

  Future<void> check() async {
    if (!enabled || busy) return;
    stage = UpdateStage.checking;
    error = null;
    notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final url = beta
          ? 'https://api.github.com/repos/$githubRepo/releases?per_page=10'
          : 'https://api.github.com/repos/$githubRepo/releases/latest';
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'Hopper/$appVersion');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      lastChecked = DateTime.now();
      if (res.statusCode == 404) {
        // No releases yet (or the repo is private).
        available = null;
        stage = UpdateStage.upToDate;
        notifyListeners();
        return;
      }
      if (res.statusCode != 200) throw HttpException('GitHub said ${res.statusCode}');
      final decoded = jsonDecode(text);
      // Beta: newest release of any kind (including pre-releases).
      final j = decoded is List
          ? (decoded.cast<Map<String, dynamic>>().where((r) => r['draft'] != true).firstOrNull ?? <String, dynamic>{})
          : decoded as Map<String, dynamic>;
      final tag = '${j['tag_name'] ?? ''}';
      final assets = (j['assets'] as List? ?? []).cast<Map<String, dynamic>>();
      final want = Platform.isMacOS ? '.dmg' : '.exe';
      final asset = assets.where((a) => '${a['name']}'.toLowerCase().endsWith(want)).firstOrNull;
      if (tag.isNotEmpty && isNewer(tag, appVersion) && asset != null) {
        available = UpdateInfo(
          version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
          notes: '${j['body'] ?? ''}'.trim(),
          downloadUrl: '${asset['browser_download_url']}',
          assetName: '${asset['name']}',
          size: (asset['size'] as num?)?.toInt() ?? 0,
          pageUrl: '${j['html_url'] ?? ''}',
          sha256: _assetSha256(asset),
        );
        stage = UpdateStage.available;
      } else {
        available = null;
        stage = UpdateStage.upToDate;
      }
    } catch (e) {
      error = 'Couldn’t check for updates. Is the computer online?';
      stage = UpdateStage.failed;
    } finally {
      client.close();
    }
    notifyListeners();
  }

  /// Every release with an installer for this computer (newest first),
  /// for "Go back to an older version".
  Future<List<UpdateInfo>> listReleases() async {
    final out = <UpdateInfo>[];
    if (!enabled) return out;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$githubRepo/releases?per_page=30'));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'Hopper/$appVersion');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) return out;
      final want = Platform.isMacOS ? '.dmg' : '.exe';
      for (final j in (jsonDecode(text) as List).cast<Map<String, dynamic>>()) {
        if (j['draft'] == true) continue;
        final tag = '${j['tag_name'] ?? ''}';
        final asset = (j['assets'] as List? ?? [])
            .cast<Map<String, dynamic>>()
            .where((a) => '${a['name']}'.toLowerCase().endsWith(want))
            .firstOrNull;
        if (tag.isEmpty || asset == null) continue;
        out.add(UpdateInfo(
          version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
          notes: '${j['name'] ?? ''}'.trim().isEmpty ? '${j['body'] ?? ''}'.split('\n').first.trim() : '${j['name']}'.trim(),
          downloadUrl: '${asset['browser_download_url']}',
          assetName: '${asset['name']}',
          size: (asset['size'] as num?)?.toInt() ?? 0,
          pageUrl: '${j['html_url'] ?? ''}',
          sha256: _assetSha256(asset),
        ));
      }
    } catch (_) {
      // offline: empty list
    } finally {
      client.close();
    }
    return out;
  }

  /// Installs a specific release (used to go back to an older version).
  Future<void> installVersion(UpdateInfo info) async {
    if (busy) return;
    available = info;
    stage = UpdateStage.available;
    await downloadAndInstall();
  }

  Future<void> downloadAndInstall() async {
    final info = available;
    if (info == null || busy) return;
    stage = UpdateStage.downloading;
    progress = 0;
    error = null;
    notifyListeners();

    final dir = await Directory.systemTemp.createTemp('hopper_update');
    final file = File(p.join(dir.path, info.assetName));
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(info.downloadUrl));
      req.headers.set(HttpHeaders.userAgentHeader, 'Hopper/$appVersion');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('Download failed (${res.statusCode})');
      final total = res.contentLength > 0 ? res.contentLength : info.size;
      final sink = file.openWrite();
      var got = 0;
      var lastNotify = DateTime.now();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) progress = got / total;
        if (DateTime.now().difference(lastNotify).inMilliseconds > 100) {
          lastNotify = DateTime.now();
          notifyListeners();
        }
      }
      await sink.close();
      if (info.size > 0 && got != info.size) throw const FileSystemException('The download was incomplete');
      // Check the installer matches GitHub's fingerprint for it, so a damaged
      // or swapped download is never installed.
      if (info.sha256.isNotEmpty) {
        final digest = await crypto.sha256.bind(file.openRead()).first;
        if (digest.toString() != info.sha256) {
          try {
            await file.delete();
          } catch (_) {}
          throw const FileSystemException('The download didn’t match GitHub’s fingerprint, so it wasn’t installed');
        }
      }

      stage = UpdateStage.installing;
      notifyListeners();
      if (Platform.isWindows) {
        await _installWindows(file.path);
      } else if (Platform.isMacOS) {
        await _installMac(file.path);
      }
    } catch (e) {
      error = e is FileSystemException ? e.message : e.toString().replaceFirst('HttpException: ', '');
      stage = UpdateStage.failed;
      notifyListeners();
    } finally {
      client.close();
    }
  }

  /// Runs the Inno Setup installer quietly. It closes Hopper, updates it in
  /// place (same folder, same shortcuts) and opens the new version.
  /// With "undo a bad update" on, a small script keeps a copy of the current
  /// version and puts it back if the new one doesn't stay open.
  Future<void> _installWindows(String installer) async {
    if (!undoBadUpdate) {
      await Process.start(
        installer,
        ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      exit(0);
    }
    final exe = Platform.resolvedExecutable;
    final dir = p.dirname(exe);
    final script = File(p.join(p.dirname(installer), 'update.ps1'));
    String q(String s) => "'${s.replaceAll("'", "''")}'";
    await script.writeAsString('''
\$installer = ${q(installer)}
\$exe = ${q(exe)}
\$dir = ${q(dir)}
\$backup = Join-Path \$env:LOCALAPPDATA 'Hopper\\previous'
Start-Sleep -Seconds 2
Remove-Item \$backup -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path \$backup | Out-Null
Copy-Item -Path (Join-Path \$dir '*') -Destination \$backup -Recurse -Force
Start-Process -FilePath \$installer -ArgumentList '/SILENT','/SUPPRESSMSGBOXES','/NORESTART','/CLOSEAPPLICATIONS' -Wait
Start-Sleep -Seconds 25
\$running = Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension(\$exe)) -ErrorAction SilentlyContinue
if (-not \$running) {
  Copy-Item -Path (Join-Path \$backup '*') -Destination \$dir -Recurse -Force
  Start-Process -FilePath \$exe
}
''');
    await Process.start(
      'powershell',
      ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', script.path],
      mode: ProcessStartMode.detached,
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    exit(0);
  }

  /// Swaps the app bundle using a small script that runs after Hopper quits,
  /// then reopens Hopper. If it can't write there, it just opens the DMG.
  Future<void> _installMac(String dmg) async {
    // .../Hopper.app/Contents/MacOS/Hopper -> .../Hopper.app
    final bundle = p.dirname(p.dirname(p.dirname(Platform.resolvedExecutable)));
    final canWrite = await _canWrite(p.dirname(bundle));
    if (!bundle.endsWith('.app') || !canWrite) {
      await Process.run('open', [dmg]);
      error = 'Hopper can’t replace itself here. Drag the new Hopper into Applications from the window that opened.';
      stage = UpdateStage.failed;
      notifyListeners();
      return;
    }
    final script = File(p.join(p.dirname(dmg), 'install.sh'));
    await script.writeAsString('''
#!/bin/bash
# Hopper self-update
DMG=${_q(dmg)}
APP=${_q(bundle)}
PID=$pid
while kill -0 "\$PID" 2>/dev/null; do sleep 0.3; done
MNT=\$(mktemp -d /tmp/hopper_mnt.XXXX)
if ! hdiutil attach -nobrowse -noautoopen -quiet -mountpoint "\$MNT" "\$DMG"; then open "\$DMG"; exit 1; fi
NEW="\$MNT/Hopper.app"
if [ -d "\$NEW" ]; then
  rm -rf "\$APP.old"
  if ! (mv "\$APP" "\$APP.old" && ditto "\$NEW" "\$APP"); then
    rm -rf "\$APP"; mv "\$APP.old" "\$APP"
  fi
fi
hdiutil detach "\$MNT" -quiet
xattr -dr com.apple.quarantine "\$APP" 2>/dev/null
open "\$APP"
UNDO=${undoBadUpdate ? 1 : 0}
if [ "\$UNDO" = "1" ] && [ -d "\$APP.old" ]; then
  sleep 25
  if ! pgrep -f "\$APP/Contents/MacOS" >/dev/null; then
    rm -rf "\$APP"; mv "\$APP.old" "\$APP"; open "\$APP"
  else
    rm -rf "\$APP.old"
  fi
else
  rm -rf "\$APP.old"
fi
''');
    await Process.start('/bin/bash', [script.path], mode: ProcessStartMode.detached);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(0);
  }

  static String _q(String s) => "'${s.replaceAll("'", "'\\''")}'";

  static Future<bool> _canWrite(String dir) async {
    try {
      final f = File(p.join(dir, '.hopper_write_test_${DateTime.now().microsecondsSinceEpoch}'));
      await f.writeAsString('x');
      await f.delete();
      return true;
    } catch (_) {
      return false;
    }
  }
}
