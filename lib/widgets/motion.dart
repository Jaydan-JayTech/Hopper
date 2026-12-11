import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';

/// Global switch from Settings ("Reduce motion"). The computer's own
/// accessibility setting is respected too.
class Motion {
  static bool reduce = false;

  static bool off(BuildContext context) => reduce || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  static Duration d(BuildContext context, int ms) => off(context) ? Duration.zero : Duration(milliseconds: ms);

  /// Screen changes: slide in from the right, fade.
  static Widget screenTransition(Widget child, Animation<double> anim) {
    final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0.035, 0), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}

/// Runs a one-off animation after an optional delay.
abstract class _OneShot<T extends StatefulWidget> extends State<T> with SingleTickerProviderStateMixin {
  late final AnimationController ctl;
  Timer? _delay;

  Duration get duration;
  Duration get delay;

  @override
  void initState() {
    super.initState();
    ctl = AnimationController(vsync: this, duration: duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ctl.status == AnimationStatus.dismissed && _delay == null) {
      if (Motion.off(context)) {
        ctl.value = 1;
      } else if (delay == Duration.zero) {
        ctl.forward();
      } else {
        _delay = Timer(delay, () {
          if (mounted) ctl.forward();
        });
      }
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    ctl.dispose();
    super.dispose();
  }
}

/// Rises into place and fades in. Use [delay] to stagger lists.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delay = Duration.zero, this.dy = 14});
  final Widget child;
  final Duration delay;
  final double dy;
  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends _OneShot<FadeSlideIn> {
  @override
  Duration get duration => const Duration(milliseconds: 320);
  @override
  Duration get delay => widget.delay;

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: ctl, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: a,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, (1 - a.value) * widget.dy), child: child),
      ),
    );
  }
}

/// Pops up with a little overshoot (cards going in, ticks).
class PopIn extends StatefulWidget {
  const PopIn({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;
  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends _OneShot<PopIn> {
  @override
  Duration get duration => const Duration(milliseconds: 380);
  @override
  Duration get delay => widget.delay;

  @override
  Widget build(BuildContext context) {
    final scale = Tween<double>(begin: 0.85, end: 1).animate(CurvedAnimation(parent: ctl, curve: Curves.easeOutBack));
    final fade = CurvedAnimation(parent: ctl, curve: const Interval(0, 0.5));
    return FadeTransition(opacity: fade, child: ScaleTransition(scale: scale, child: widget.child));
  }
}

/// The "Safe to format" stamp: thumps down from big to normal.
class StampIn extends StatefulWidget {
  const StampIn({super.key, required this.child, this.delay = const Duration(milliseconds: 250)});
  final Widget child;
  final Duration delay;
  @override
  State<StampIn> createState() => _StampInState();
}

class _StampInState extends _OneShot<StampIn> {
  @override
  Duration get duration => const Duration(milliseconds: 420);
  @override
  Duration get delay => widget.delay;

  @override
  Widget build(BuildContext context) {
    final scale = Tween<double>(begin: 2.4, end: 1).animate(CurvedAnimation(parent: ctl, curve: Curves.easeOutBack));
    final fade = CurvedAnimation(parent: ctl, curve: const Interval(0, 0.35));
    return FadeTransition(opacity: fade, child: ScaleTransition(scale: scale, child: widget.child));
  }
}

/// A small dot that gently pulses while something is working.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, required this.color, this.size = 10});
  final Color color;
  final double size;
  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.off(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size * 1.8,
      height: widget.size * 1.8,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return Stack(alignment: Alignment.center, children: [
            Container(
              width: widget.size * (1 + 0.8 * t),
              height: widget.size * (1 + 0.8 * t),
              decoration: BoxDecoration(color: widget.color.withValues(alpha: 0.35 * (1 - t)), shape: BoxShape.circle),
            ),
            Container(width: widget.size, height: widget.size, decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle)),
          ]);
        },
      ),
    );
  }
}

/// Chunky progress bar that glides to new values and has a soft moving shine.
class ShimmerBar extends StatefulWidget {
  const ShimmerBar({super.key, required this.fraction, required this.color, this.height = 22, this.shine = true});
  final double fraction;
  final Color color;
  final double height;
  final bool shine;
  @override
  State<ShimmerBar> createState() => _ShimmerBarState();
}

class _ShimmerBarState extends State<ShimmerBar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ShimmerBar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final want = widget.shine && widget.fraction > 0 && widget.fraction < 1 && !Motion.off(context);
    if (want && !_c.isAnimating) _c.repeat();
    if (!want && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final f = widget.fraction.clamp(0.0, 1.0);
    return Container(
      height: widget.height,
      decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.ink, width: 2)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: f),
          duration: Motion.d(context, 350),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: v,
              heightFactor: 1,
              child: LayoutBuilder(builder: (context, box) {
                return Stack(clipBehavior: Clip.hardEdge, children: [
                  Positioned.fill(child: ColoredBox(color: widget.color)),
                  if (_c.isAnimating)
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _c,
                        builder: (context, _) => Align(
                          alignment: Alignment(-1.8 + 3.6 * _c.value, 0),
                          child: SizedBox(
                            width: box.maxWidth * 0.3 + 30,
                            height: double.infinity,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: [
                                  Colors.white.withValues(alpha: 0),
                                  Colors.white.withValues(alpha: 0.4),
                                  Colors.white.withValues(alpha: 0),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// A number that counts smoothly to its new value (e.g. "62%").
class CountText extends StatelessWidget {
  const CountText({super.key, required this.value, required this.style, this.suffix = ''});
  final double value;
  final TextStyle style;
  final String suffix;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: Motion.d(context, 400),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Text('${v.round()}$suffix', style: style),
      );
}

/// A strip of text that scrolls slowly from right to left, looping (the room
/// screen's bottom banner). With Reduce motion on it just sits still.
class Marquee extends StatefulWidget {
  const Marquee({super.key, required this.items, required this.style, this.gap = 56, this.pixelsPerSecond = 40});
  final List<String> items;
  final TextStyle style;
  final double gap;
  final double pixelsPerSecond;

  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  double _width = 0;

  String get _text => widget.items.join('     ');

  void _measure() {
    final tp = TextPainter(text: TextSpan(text: _text, style: widget.style), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    final w = tp.width + widget.gap;
    if (w != _width) {
      _width = w;
      _c.duration = Duration(milliseconds: (w / widget.pixelsPerSecond * 1000).round().clamp(4000, 600000));
      if (!Motion.off(context)) _c.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
  }

  @override
  void didUpdateWidget(Marquee old) {
    super.didUpdateWidget(old);
    if (old.items.join() != widget.items.join()) _measure();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = Text(_text, maxLines: 1, softWrap: false, style: widget.style);
    final copies = _width <= 0 ? 2 : (MediaQuery.sizeOf(context).width / _width).ceil() + 1;
    if (Motion.off(context)) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: 32), child: Align(alignment: Alignment.centerLeft, child: line));
    }
    return ClipRect(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) => OverflowBox(
          alignment: Alignment.centerLeft,
          maxWidth: double.infinity,
          child: Transform.translate(offset: Offset(32 - _c.value * _width, 0), child: child),
        ),
        // Enough copies to fill the screen, so the loop never shows a gap.
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < copies; i++) ...[line, SizedBox(width: widget.gap)],
        ]),
      ),
    );
  }
}

/// A ring that empties as a wait runs out, with the time left in the middle.
class CountdownRing extends StatelessWidget {
  const CountdownRing({super.key, required this.seconds, required this.total, required this.color, required this.track, this.size = 64});
  final int seconds;
  final int total;
  final Color color;
  final Color track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final frac = total <= 0 ? 0.0 : (seconds / total).clamp(0.0, 1.0).toDouble();
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        SizedBox.expand(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: frac),
            duration: Motion.d(context, 900),
            builder: (context, v, _) => CircularProgressIndicator(value: v, strokeWidth: 6, color: color, backgroundColor: track),
          ),
        ),
        Text('$m:${s.toString().padLeft(2, '0')}', style: display(size * 0.26, color)),
      ]),
    );
  }
}
