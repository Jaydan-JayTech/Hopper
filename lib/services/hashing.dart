import 'dart:io';

import 'package:crypto/crypto.dart';

/// Collects the result of a chunked MD5 (used by every copy that checks files).
class DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Thrown when a copy or check is stopped part-way.
class CopyStopped implements Exception {
  const CopyStopped();
}

/// MD5 of a file, read in 4 MB chunks. [onBytes] reports progress; if
/// [cancelled] returns true it stops with [CopyStopped].
Future<String> md5OfFile(String path, {void Function(int)? onBytes, bool Function()? cancelled}) async {
  final sink = DigestSink();
  final hasher = md5.startChunkedConversion(sink);
  final f = await File(path).open();
  try {
    while (true) {
      if (cancelled?.call() ?? false) throw const CopyStopped();
      final bytes = await f.read(4 * 1024 * 1024);
      if (bytes.isEmpty) break;
      hasher.add(bytes);
      onBytes?.call(bytes.length);
    }
  } finally {
    await f.close();
  }
  hasher.close();
  return sink.value.toString();
}
