import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme.dart';
import 'motion.dart';

/// A list that keeps the item being worked on in view. If someone scrolls it
/// themselves it stops following and shows "Jump to current file".
class FollowingList extends StatefulWidget {
  const FollowingList({
    super.key,
    required this.itemCount,
    required this.itemExtent,
    required this.current,
    required this.itemBuilder,
  });

  final int itemCount;
  final double itemExtent;
  final int current; // -1 = nothing in progress
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<FollowingList> createState() => _FollowingListState();
}

class _FollowingListState extends State<FollowingList> {
  final _ctl = ScrollController();
  bool _follow = true;
  int _last = -1;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _scrollToCurrent({bool animate = true}) {
    if (!_ctl.hasClients || widget.current < 0) return;
    // Keep the current file about 3 rows from the top.
    final target = ((widget.current - 3) * widget.itemExtent).clamp(0.0, _ctl.position.maxScrollExtent);
    if ((target - _ctl.offset).abs() < 1) return;
    if (animate && !Motion.off(context)) {
      _ctl.animateTo(target, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    } else {
      _ctl.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    if (_follow && widget.current != _last) {
      _last = widget.current;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _follow) _scrollToCurrent();
      });
    }
    return Stack(children: [
      NotificationListener<UserScrollNotification>(
        onNotification: (n) {
          // Only a person dragging or using the wheel sends these.
          if (n.direction != ScrollDirection.idle && _follow) setState(() => _follow = false);
          return false;
        },
        child: ListView.builder(
          controller: _ctl,
          itemCount: widget.itemCount,
          itemExtent: widget.itemExtent,
          itemBuilder: widget.itemBuilder,
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 16,
        child: IgnorePointer(
          ignoring: _follow,
          child: AnimatedOpacity(
            opacity: _follow ? 0 : 1,
            duration: Motion.d(context, 200),
            child: Center(
              child: Material(
                color: c.ink,
                shape: const StadiumBorder(),
                elevation: 0,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () {
                    setState(() => _follow = true);
                    _scrollToCurrent();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                    child: Text('↓ Jump to current file', style: body(14, c.inkOnInk, weight: FontWeight.w700)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
