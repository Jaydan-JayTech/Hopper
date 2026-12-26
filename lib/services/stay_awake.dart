import 'dart:ffi';
import 'dart:io';

/// Keeps the screen on and the computer awake while Hopper is copying,
/// checking or moving files. Everything that copies calls [hold] when it
/// starts and [release] when it stops; the computer goes back to its normal
/// sleep settings once nothing is holding it.
///
/// Mac: runs the system's own `caffeinate` tool, tied to Hopper so it stops
/// even if Hopper is closed. (The build also turns off App Nap for Hopper, so
/// macOS doesn't slow it down in the background.)
/// Windows: asks Windows directly (SetThreadExecutionState).
class StayAwake {
  StayAwake._();

  static int _holds = 0;
  static Process? _caffeinate;

  /// True while something is holding the computer awake.
  static bool get on => _holds > 0;

  static Future<void> hold() async {
    _holds++;
    if (_holds == 1) await _start();
  }

  static Future<void> release() async {
    if (_holds == 0) return;
    _holds--;
    if (_holds == 0) await _stop();
  }

  static Future<void> _start() async {
    try {
      if (Platform.isMacOS) {
        // -d display, -i idle sleep, -m disk, -s system (on power), -u user active.
        _caffeinate = await Process.start(
            '/usr/bin/caffeinate', ['-dimsu', '-w', '$pid']);
      } else if (Platform.isWindows) {
        _windows(_esContinuous | _esSystemRequired | _esDisplayRequired);
      }
    } catch (_) {
      // Not being able to stay awake must never stop a copy.
    }
  }

  static Future<void> _stop() async {
    try {
      if (Platform.isMacOS) {
        _caffeinate?.kill();
        _caffeinate = null;
      } else if (Platform.isWindows) {
        _windows(_esContinuous);
      }
    } catch (_) {}
  }

  // ---- Windows ---------------------------------------------------------------

  static const _esContinuous = 0x80000000;
  static const _esSystemRequired = 0x00000001;
  static const _esDisplayRequired = 0x00000002;

  static int Function(int)? _setState;

  static void _windows(int flags) {
    _setState ??= DynamicLibrary.open('kernel32.dll')
        .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
            'SetThreadExecutionState');
    _setState!(flags);
  }
}
