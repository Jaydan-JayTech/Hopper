import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'hashing.dart';

/// How much is read or written in one go. Big blocks matter most over a
/// network: every read is a round trip to the server, so 64 KB reads on a
/// busy network can crawl along at a few MB/s.
const fastChunk = 8 * 1024 * 1024;

/// What a worker reports back.
class WorkerResult {
  WorkerResult({this.md5, this.bytes = 0, this.error, this.stopped = false});

  /// MD5 of everything read (the source when copying, the file when hashing).
  final String? md5;
  final int bytes;
  final String? error;
  final bool stopped;
  bool get ok => error == null && !stopped;
}

/// A copy or a check running in its own background worker (an isolate), so
/// the screen never slows it down and it never slows the screen down.
///
/// While copying it reads the next block from the source at the same time as
/// it writes the last one, and writes every destination at once. The source
/// is read exactly once, and its MD5 worked out on the way through.
class FastTask {
  FastTask._(this._request);

  /// Copies [source] to every path in [outputs] (written from the start).
  factory FastTask.copy(String source, List<String> outputs) =>
      FastTask._({'op': 'copy', 'source': source, 'outputs': outputs});

  /// Works out the MD5 of [path].
  factory FastTask.hash(String path) => FastTask._({'op': 'hash', 'source': path});

  final Map<String, Object> _request;
  SendPort? _control;
  bool _cancelled = false;
  bool _paused = false;

  void cancel() {
    _cancelled = true;
    _control?.send('cancel');
  }

  void pause() {
    _paused = true;
    _control?.send('pause');
  }

  void resume() {
    _paused = false;
    _control?.send('resume');
  }

  /// Runs it. [onBytes] gets progress (bytes since the last call), about ten
  /// times a second.
  Future<WorkerResult> run({void Function(int bytes)? onBytes}) async {
    final port = ReceivePort();
    final done = Completer<WorkerResult>();
    Isolate? iso;
    port.listen((msg) {
      if (msg is SendPort) {
        _control = msg;
        if (_cancelled) msg.send('cancel');
        if (_paused) msg.send('pause');
      } else if (msg is int) {
        onBytes?.call(msg);
      } else if (msg is Map) {
        if (!done.isCompleted) {
          done.complete(WorkerResult(
            md5: msg['md5'] as String?,
            bytes: (msg['bytes'] as int?) ?? 0,
            error: msg['error'] as String?,
            stopped: msg['stopped'] == true,
          ));
        }
      }
    });
    final errors = ReceivePort();
    errors.listen((e) {
      if (!done.isCompleted) done.complete(WorkerResult(error: '${(e as List).first}'));
    });
    try {
      iso = await Isolate.spawn(_workerMain, [port.sendPort, _request], onError: errors.sendPort);
      return await done.future;
    } catch (e) {
      return WorkerResult(error: '$e');
    } finally {
      port.close();
      errors.close();
      iso?.kill(priority: Isolate.immediate);
    }
  }
}

// ---- Inside the worker -------------------------------------------------------

Future<void> _workerMain(List<Object?> args) async {
  final reply = args[0]! as SendPort;
  final req = (args[1]! as Map).cast<String, Object>();
  final control = ReceivePort();
  var cancelled = false;
  Completer<void>? resumed;
  control.listen((m) {
    if (m == 'cancel') {
      cancelled = true;
      resumed?.complete();
      resumed = null;
    } else if (m == 'pause') {
      resumed ??= Completer<void>();
    } else if (m == 'resume') {
      resumed?.complete();
      resumed = null;
    }
  });
  reply.send(control.sendPort);

  var pending = 0;
  var lastSent = DateTime.now();
  void progress(int n) {
    pending += n;
    final now = DateTime.now();
    if (now.difference(lastSent).inMilliseconds >= 100) {
      reply.send(pending);
      pending = 0;
      lastSent = now;
    }
  }

  Future<void> checkpoint() async {
    if (cancelled) throw const CopyStopped();
    final r = resumed;
    if (r != null) await r.future;
    if (cancelled) throw const CopyStopped();
  }

  RandomAccessFile? src;
  final outs = <RandomAccessFile>[];
  var total = 0;
  try {
    final sink = DigestSink();
    final hasher = md5.startChunkedConversion(sink);
    src = await File(req['source']! as String).open();
    if (req['op'] == 'copy') {
      for (final o in (req['outputs']! as List).cast<String>()) {
        outs.add(await File(o).open(mode: FileMode.write));
      }
    }
    // Ask for the next block while the last one is being hashed and written.
    var next = src.read(fastChunk);
    while (true) {
      await checkpoint();
      final Uint8List bytes = await next;
      if (bytes.isEmpty) break;
      next = src.read(fastChunk);
      hasher.add(bytes);
      if (outs.isNotEmpty) await Future.wait(outs.map((o) => o.writeFrom(bytes)));
      total += bytes.length;
      progress(bytes.length);
    }
    for (final o in outs) {
      await o.flush();
    }
    hasher.close();
    if (pending > 0) reply.send(pending);
    reply.send({'md5': sink.value.toString(), 'bytes': total});
  } on CopyStopped {
    if (pending > 0) reply.send(pending);
    reply.send({'stopped': true, 'bytes': total});
  } on FileSystemException catch (e) {
    if (pending > 0) reply.send(pending);
    reply.send({'error': e.osError?.message ?? e.message, 'bytes': total});
  } catch (e) {
    if (pending > 0) reply.send(pending);
    reply.send({'error': '$e', 'bytes': total});
  } finally {
    for (final o in outs) {
      try {
        await o.close();
      } catch (_) {}
    }
    try {
      await src?.close();
    } catch (_) {}
    control.close();
  }
}

/// MD5 of a file in a background worker (big reads, screen stays smooth).
/// Throws [CopyStopped] if [cancelled] turns true, or a [FileSystemException].
Future<String> md5InWorker(String path, {void Function(int)? onBytes, bool Function()? cancelled}) async {
  final task = FastTask.hash(path);
  Timer? watch;
  if (cancelled != null) {
    watch = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (cancelled()) task.cancel();
    });
  }
  try {
    final r = await task.run(onBytes: onBytes);
    if (r.stopped) throw const CopyStopped();
    if (r.error != null) throw FileSystemException(r.error!, path);
    return r.md5!;
  } finally {
    watch?.cancel();
  }
}
