import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'system.dart';
import 'updater.dart';

enum FfmpegPhase { idle, downloading, settingUp, ready, failed }

/// Downloads FFmpeg into Hopper's own folder (no admin rights needed).
/// Windows: BtbN/FFmpeg-Builds (win64 GPL zip with ffmpeg + ffprobe).
/// macOS:   eugeneware/ffmpeg-static (gzipped ffmpeg, plus ffprobe if offered).
/// The newest file is looked up on GitHub at download time.
class FfmpegInstaller extends ChangeNotifier {
  FfmpegPhase phase = FfmpegPhase.idle;
  double progress = 0;
  int received = 0;
  int total = 0;
  String? error;
  String? version;
  bool _cancel = false;

  bool get installed => SystemTools.ffmpeg != null;
  bool get ownCopy => SystemTools.ffmpeg != null && p.isWithin(SystemTools.ffmpegDir, SystemTools.ffmpeg!);

  Future<void> refresh() async {
    SystemTools.resetFfmpeg();
    await SystemTools.findFfmpeg();
    version = null;
    final f = SystemTools.ffmpeg;
    if (f != null) {
      try {
        final r = await Process.run(f, ['-version']);
        final first = (r.stdout as String).split('\n').first;
        final m = RegExp(r'ffmpeg version (\S+)').firstMatch(first);
        version = m?.group(1);
      } catch (_) {}
      phase = FfmpegPhase.ready;
    } else if (phase == FfmpegPhase.ready) {
      phase = FfmpegPhase.idle;
    }
    notifyListeners();
  }

  void cancel() {
    _cancel = true;
  }

  Future<List<Map<String, dynamic>>> _assets(String repo, String release) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/$release'));
      req.headers.set(HttpHeaders.userAgentHeader, 'Hopper/$appVersion');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('GitHub said ${res.statusCode}');
      final j = jsonDecode(text) as Map<String, dynamic>;
      return (j['assets'] as List? ?? []).cast<Map<String, dynamic>>();
    } finally {
      client.close();
    }
  }

  Future<File> _download(String url, String to, {required bool countsTowardsTotal}) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'Hopper/$appVersion');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('Download failed (${res.statusCode})');
      final file = File(to);
      final sink = file.openWrite();
      var last = DateTime.now();
      await for (final chunk in res) {
        if (_cancel) {
          await sink.close();
          throw const _Cancelled();
        }
        sink.add(chunk);
        if (countsTowardsTotal) {
          received += chunk.length;
          if (total > 0) progress = (received / total).clamp(0.0, 1.0);
        }
        if (DateTime.now().difference(last).inMilliseconds > 100) {
          last = DateTime.now();
          notifyListeners();
        }
      }
      await sink.close();
      return file;
    } finally {
      client.close();
    }
  }

  Future<void> install() async {
    if (phase == FfmpegPhase.downloading || phase == FfmpegPhase.settingUp) return;
    _cancel = false;
    phase = FfmpegPhase.downloading;
    progress = 0;
    received = 0;
    total = 0;
    error = null;
    notifyListeners();
    final temp = await Directory.systemTemp.createTemp('hopper_ffmpeg');
    final dest = Directory(SystemTools.ffmpegDir);
    try {
      await dest.create(recursive: true);
      if (Platform.isWindows) {
        final assets = await _assets('BtbN/FFmpeg-Builds', 'tags/latest');
        bool wanted(Map<String, dynamic> a) {
          final n = '${a['name']}'.toLowerCase();
          return n.contains('win64-gpl') && n.endsWith('.zip') && !n.contains('shared');
        }

        final list = assets.where(wanted).toList()
          ..sort((a, b) => ('${b['name']}'.contains('master-latest') ? 1 : 0).compareTo('${a['name']}'.contains('master-latest') ? 1 : 0));
        if (list.isEmpty) throw const FileSystemException('Couldn’t find a Windows FFmpeg download');
        final a = list.first;
        total = (a['size'] as num?)?.toInt() ?? 0;
        final zip = await _download('${a['browser_download_url']}', p.join(temp.path, 'ffmpeg.zip'), countsTowardsTotal: true);
        phase = FfmpegPhase.settingUp;
        notifyListeners();
        final out = Directory(p.join(temp.path, 'x'))..createSync();
        final r = await Process.run('tar', ['-xf', zip.path, '-C', out.path]);
        if (r.exitCode != 0) {
          await Process.run('powershell', ['-NoProfile', '-Command', "Expand-Archive -Force '${zip.path}' '${out.path}'"]);
        }
        var found = 0;
        await for (final e in out.list(recursive: true)) {
          final n = p.basename(e.path).toLowerCase();
          if (e is File && (n == 'ffmpeg.exe' || n == 'ffprobe.exe')) {
            await e.copy(p.join(dest.path, n));
            found++;
          }
        }
        if (found == 0) throw const FileSystemException('The download didn’t contain FFmpeg');
      } else if (Platform.isMacOS) {
        final arch = ((await Process.run('uname', ['-m'])).stdout as String).trim();
        final key = arch == 'arm64' ? 'darwin-arm64' : 'darwin-x64';
        final assets = await _assets('eugeneware/ffmpeg-static', 'latest');
        Map<String, dynamic>? pick(String tool) => assets
            .where((a) => '${a['name']}'.toLowerCase() == '$tool-$key.gz' || '${a['name']}'.toLowerCase() == '$tool-$key')
            .firstOrNull;
        final ff = pick('ffmpeg');
        if (ff == null) throw const FileSystemException('Couldn’t find a Mac FFmpeg download');
        final probe = pick('ffprobe');
        total = ((ff['size'] as num?)?.toInt() ?? 0) + ((probe?['size'] as num?)?.toInt() ?? 0);
        for (final (tool, asset) in [('ffmpeg', ff), if (probe != null) ('ffprobe', probe)]) {
          final name = '${asset['name']}';
          final f = await _download('${asset['browser_download_url']}', p.join(temp.path, name), countsTowardsTotal: true);
          phase = FfmpegPhase.settingUp;
          notifyListeners();
          final target = File(p.join(dest.path, tool));
          if (name.endsWith('.gz')) {
            await f.openRead().transform(gzip.decoder).pipe(target.openWrite());
          } else {
            await f.copy(target.path);
          }
          await Process.run('chmod', ['+x', target.path]);
          await Process.run('xattr', ['-d', 'com.apple.quarantine', target.path]);
          if (probe != null && tool == 'ffmpeg') {
            phase = FfmpegPhase.downloading;
            notifyListeners();
          }
        }
      } else {
        throw const FileSystemException('Only Mac and Windows are supported');
      }
      phase = FfmpegPhase.settingUp;
      notifyListeners();
      await refresh();
      if (!installed) throw const FileSystemException('FFmpeg downloaded but won’t run on this computer');
      phase = FfmpegPhase.ready;
    } on _Cancelled {
      phase = FfmpegPhase.idle;
    } catch (e) {
      error = e is FileSystemException ? e.message : e.toString().replaceFirst('HttpException: ', '');
      phase = FfmpegPhase.failed;
    } finally {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Removes Hopper's own copy (a copy installed some other way is left alone).
  Future<void> remove() async {
    try {
      final d = Directory(SystemTools.ffmpegDir);
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
    phase = FfmpegPhase.idle;
    await refresh();
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
