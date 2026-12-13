part of '../room_screens.dart';

// ON AIR: a button for rooms where people record (podcast room, studio).
// Hopper writes on/off to the stats folder; Hopper Board turns the door
// and corridor screens red. Nothing about who is in the room is saved.

const onAirRed = Color(0xFFE5372B);

/// Asks for the PIN (if staff turned that on), counts down, then goes on air.
Future<void> startOnAir(BuildContext context, AppState state) async {
  if (state.settings.onAirNeedsPin && !await askStaffPin(context, state.settings, title: 'Go on air')) return;
  if (!context.mounted) return;
  if (state.settings.onAirCountdown && !Motion.reduce) {
    final go = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _OnAirCountdown(),
    );
    if (go != true) return; // Cancel or closed: stay off air.
  }
  state.goOnAir();
}

/// "Stop, we're off air?" Off air straight away, no PIN needed.
void stopOnAir(AppState state) => state.goOffAir();

String onAirElapsed(DateTime since) {
  final d = DateTime.now().difference(since);
  final h = d.inHours;
  final m = twoDigits(d.inMinutes % 60);
  final s = twoDigits(d.inSeconds % 60);
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Rebuilds every second while on air, for the running timer.
class _Ticker extends StatefulWidget {
  const _Ticker({required this.builder});
  final WidgetBuilder builder;
  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// Small pill for the top bar: "Go on air", or "ON AIR · 12:43" (tap to stop).
class OnAirPill extends StatelessWidget {
  const OnAirPill({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final since = state.onAirSince;
    if (since == null) {
      return Semantics(
        button: true,
        label: 'Go on air',
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => startOnAir(context, state),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.pro ? c.edge : c.line, width: c.pro ? 1 : 2),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const ExcludeSemantics(child: _Dot(color: onAirRed, size: 10)),
              const SizedBox(width: 8),
              Text('Go on air', style: body(13, c.ink, weight: FontWeight.w700)),
            ]),
          ),
        ),
      );
    }
    return _Ticker(
      builder: (context) => Semantics(
        button: true,
        liveRegion: true,
        label: 'On air for ${onAirElapsed(since)}. Tap to stop.',
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => _confirmStop(context, state),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: onAirRed, borderRadius: BorderRadius.circular(999)),
            child: ExcludeSemantics(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const PulseDot(color: Colors.white, size: 10),
                const SizedBox(width: 8),
                Text('ON AIR · ${onAirElapsed(since)}',
                    style: body(13, Colors.white, weight: FontWeight.w800).copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    )),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmStop(BuildContext context, AppState state) async {
    final c = HopperColors.of(context);
    final stop = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Finished recording?', style: display(24, c.ink)),
        content: Text('The door and corridor screens go back to normal.', style: body(15, c.soft)),
        actions: [
          ChunkyButton(label: 'Keep recording', kind: ButtonStyleKind.quiet, onPressed: () => Navigator.pop(ctx, false)),
          ChunkyButton(label: 'Stop, we’re off air', kind: ButtonStyleKind.primary, onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (stop == true) stopOnAir(state);
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.size});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// The big panel on the Pro dashboard.
class OnAirPanel extends StatelessWidget {
  const OnAirPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final since = state.onAirSince;
    if (since == null) {
      return _panel(
        c,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Recording in here?', style: body(13, c.muted, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Tell the corridor', style: display(26, c.ink)),
          const SizedBox(height: 8),
          Text('Turns the door and corridor screens red so nobody walks in mid-take.', style: body(14, c.soft, height: 1.5)),
          const Spacer(),
          Semantics(
            button: true,
            label: 'Go on air',
            child: Material(
              color: c.lineSoft,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: onAirRed, width: 2)),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => startOnAir(context, state),
                child: SizedBox(
                  height: MediaQuery.sizeOf(context).height < 800 ? 72 : 92,
                  child: ExcludeSemantics(
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const _Dot(color: onAirRed, size: 18),
                      const SizedBox(width: 14),
                      Flexible(child: Text('Go on air', style: display(26, c.ink, weight: FontWeight.w800))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(_offRules(state.settings), style: body(12, c.muted, height: 1.4)),
        ]),
      );
    }
    return _Ticker(
      builder: (context) => Container(
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: onAirRed,
          borderRadius: BorderRadius.circular(18),
          boxShadow: Motion.reduce ? null : [BoxShadow(color: onAirRed.withValues(alpha: 0.45), blurRadius: 36)],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(state.settings.roomName, style: body(13, Colors.white.withValues(alpha: 0.85), weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            label: 'On air',
            child: ExcludeSemantics(
              child: Row(children: [
                const PulseDot(color: Colors.white, size: 20),
                const SizedBox(width: 14),
                Flexible(child: Text('ON AIR', style: display(56, Colors.white, weight: FontWeight.w800, height: 1))),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(onAirElapsed(since),
              style: display(40, Colors.white).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 4),
          Text('Door and corridor screens are red.', style: body(14, Colors.white.withValues(alpha: 0.9))),
          const Spacer(),
          Semantics(
            button: true,
            label: 'Stop, we’re off air',
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => stopOnAir(state),
                child: SizedBox(
                  height: 68,
                  child: ExcludeSemantics(
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(width: 16, height: 16, decoration: BoxDecoration(color: onAirRed, borderRadius: BorderRadius.circular(3))),
                      const SizedBox(width: 12),
                      Flexible(child: Text('Stop, we’re off air', style: display(22, onAirRed, weight: FontWeight.w800))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  static String _offRules(Settings s) {
    final parts = [
      if (s.onAirAutoOff) 'after 2 hours',
      if (s.onAirOffOnCard) 'when a card goes in',
    ];
    if (parts.isEmpty) return 'Stays on until someone presses Stop.';
    return 'Turns itself off ${parts.join(', or ')}.';
  }

  Widget _panel(HopperColors c, Widget child) => Container(
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(18), border: c.border(2)),
        child: child,
      );
}

/// 3, 2, 1 before going on air. Pops true to go on air, false to cancel.
class _OnAirCountdown extends StatefulWidget {
  const _OnAirCountdown();
  @override
  State<_OnAirCountdown> createState() => _OnAirCountdownState();
}

class _OnAirCountdownState extends State<_OnAirCountdown> {
  int _n = 3;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_n <= 1) {
        _t?.cancel();
        Navigator.pop(context, true);
      } else {
        setState(() => _n--);
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Dialog(
      backgroundColor: c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: onAirRed, width: 2)),
      child: SizedBox(
        width: 360,
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Going on air in', style: body(15, c.soft)),
            Semantics(
              liveRegion: true,
              child: Text('$_n', style: display(140, onAirRed, weight: FontWeight.w800, height: 1)),
            ),
            const SizedBox(height: 8),
            ChunkyButton(label: 'Cancel', kind: ButtonStyleKind.quiet, onPressed: () => Navigator.pop(context, false)),
          ]),
        ),
      ),
    );
  }
}
