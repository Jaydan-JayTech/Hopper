import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../screens/staff_pin.dart';
import '../theme.dart';
import 'common.dart';

/// What the lock screen shows: how far the job has got.
class BusyInfo {
  const BusyInfo(
      {required this.fraction,
      required this.title,
      this.timeLeft,
      this.detail});
  final double fraction;
  final String title; // e.g. "Copying and checking"
  final Duration? timeLeft;
  final String? detail; // e.g. "42 of 92 GB"
}

/// "Hands off": on a room computer, while Hopper is copying, checking or
/// moving files, the screen locks itself after [idle] with no touches. Taps
/// and keys then do nothing. Holding "Hold to see details" for 3 seconds
/// unlocks it for [peek]; stopping a copy still needs the staff PIN.
class HandsOffLock extends StatefulWidget {
  const HandsOffLock({
    super.key,
    required this.active,
    required this.info,
    required this.child,
    this.idle = const Duration(seconds: 10),
    this.peek = const Duration(seconds: 30),
  });

  final bool active;
  final BusyInfo Function() info;
  final Widget child;
  final Duration idle;
  final Duration peek;

  @override
  State<HandsOffLock> createState() => _HandsOffLockState();
}

class _HandsOffLockState extends State<HandsOffLock> {
  bool _locked = false;
  Timer? _timer;
  final _focus = FocusNode(debugLabel: 'hands-off');

  @override
  void initState() {
    super.initState();
    if (widget.active) _arm(widget.idle);
  }

  @override
  void didUpdateWidget(HandsOffLock old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _arm(widget.idle);
    if (!widget.active && old.active) {
      _timer?.cancel();
      _locked = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _arm(Duration after) {
    _timer?.cancel();
    _timer = Timer(after, () {
      if (!mounted || !widget.active) return;
      setState(() => _locked = true);
      _focus.requestFocus();
    });
  }

  void _activity() {
    if (widget.active && !_locked) _arm(widget.idle);
  }

  void _unlock() {
    setState(() => _locked = false);
    _arm(widget.peek);
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.active && _locked;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _activity(),
      onPointerMove: (_) => _activity(),
      child: Stack(children: [
        // Underneath stays live (progress keeps moving) but can't be touched.
        ExcludeSemantics(
          excluding: locked,
          child: AbsorbPointer(absorbing: locked, child: widget.child),
        ),
        if (locked)
          Positioned.fill(
            child: Focus(
              focusNode: _focus,
              autofocus: true,
              // Swallow every key while locked.
              onKeyEvent: (_, __) => KeyEventResult.handled,
              child: _LockScreen(info: widget.info, onUnlock: _unlock),
            ),
          ),
      ]),
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.info, required this.onUnlock});
  final BusyInfo Function() info;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final state = AppScope.of(context); // rebuilds as the copy moves on
    final i = info();
    final pct = (i.fraction * 100).clamp(0, 100).floor();
    final left = i.timeLeft;
    return Semantics(
      liveRegion: true,
      label: '${i.title}, $pct percent. Please don’t touch this computer.',
      child: ColoredBox(
        color: c.pro ? const Color(0xFF0E0F11) : c.ink,
        child: LayoutBuilder(builder: (context, box) {
          final big = box.maxHeight < 760 ? 96.0 : 128.0;
          final fg = c.pro ? c.ink : c.inkOnInk;
          return Stack(children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c.accent,
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(7),
                            bottom: Radius.circular(13)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('Hopper', style: display(20, fg)),
                    const SizedBox(width: 10),
                    Text(state.settings.roomName,
                        style: body(14, fg.withValues(alpha: 0.6))),
                  ]),
                  const SizedBox(height: 24),
                  Text('$pct%', style: display(big, fg, height: 1)),
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: rad(999),
                    child: LinearProgressIndicator(
                      value: i.fraction.clamp(0, 1),
                      minHeight: 12,
                      color: c.accent,
                      backgroundColor: fg.withValues(alpha: 0.12),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    left == null
                        ? i.title
                        : '${i.title} · ${aboutLeft(left).toLowerCase()}',
                    textAlign: TextAlign.center,
                    style: body(22, fg, weight: FontWeight.w600),
                  ),
                  if (i.detail != null) ...[
                    const SizedBox(height: 6),
                    Text(i.detail!,
                        textAlign: TextAlign.center,
                        style: body(15, fg.withValues(alpha: 0.6))),
                  ],
                  const SizedBox(height: 10),
                  Text(
                      'Please don’t touch this computer or take any cards out.',
                      textAlign: TextAlign.center,
                      style: body(15, fg.withValues(alpha: 0.75))),
                ]),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 32,
              child: Center(child: _HoldButton(onDone: onUnlock, color: fg)),
            ),
          ]);
        }),
      ),
    );
  }
}

/// Press and hold for 3 seconds. A ring fills while it's held.
class _HoldButton extends StatefulWidget {
  const _HoldButton({required this.onDone, required this.color});
  final VoidCallback onDone;
  final Color color;

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hold =
      AnimationController(vsync: this, duration: const Duration(seconds: 3))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) {
            HapticFeedback.mediumImpact();
            widget.onDone();
          }
        });

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Semantics(
      button: true,
      label: 'Hold for 3 seconds to see the details',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _hold.forward(from: 0),
        onTapUp: (_) => _hold.reverse(),
        onTapCancel: () => _hold.reverse(),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedBuilder(
            animation: _hold,
            builder: (context, _) => Container(
              width: 240,
              height: 50,
              decoration: BoxDecoration(
                borderRadius: rad(999),
                border: Border.all(color: widget.color.withValues(alpha: 0.35)),
                gradient: LinearGradient(colors: [
                  c.accent.withValues(alpha: 0.35),
                  c.accent.withValues(alpha: 0.35),
                  Colors.transparent,
                  Colors.transparent,
                ], stops: [
                  0,
                  _hold.value,
                  _hold.value,
                  1
                ]),
              ),
              alignment: Alignment.center,
              child: Text('Hold to see details',
                  style: body(15, widget.color, weight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 6),
          Text('Hold for 3 seconds',
              style: body(13, widget.color.withValues(alpha: 0.55))),
        ]),
      ),
    );
  }
}

/// The Stop button's question. On a room computer (staff not signed in) it
/// needs the staff PIN: students can watch but can't stop a copy.
Future<bool> confirmStop(BuildContext context,
    {required bool needsPin, String what = 'copying'}) async {
  final state = AppScope.of(context);
  if (needsPin) {
    return askStaffPin(context, state.settings,
        title: 'Staff PIN to stop $what');
  }
  final c = HopperColors.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.panel,
      title: Text('Stop $what?', style: display(22, c.ink)),
      content: Text(
          'Files already finished and checked stay where they are. The cards are NOT safe to format yet.',
          style: body(15, c.soft)),
      actions: [
        ChunkyButton(
            label: 'Keep going', onPressed: () => Navigator.pop(ctx, false)),
        ChunkyButton(
            label: 'Stop',
            kind: ButtonStyleKind.dark,
            onPressed: () => Navigator.pop(ctx, true)),
      ],
    ),
  );
  return ok == true;
}

/// "About 9 min left", "About 1 h 20 min left", "Under a minute left".
String aboutLeft(Duration d) {
  if (d.inSeconds < 60) return 'Under a minute left';
  if (d.inMinutes < 60) return 'About ${d.inMinutes} min left';
  final m = d.inMinutes % 60;
  return 'About ${d.inHours} h${m == 0 ? '' : ' $m min'} left';
}
