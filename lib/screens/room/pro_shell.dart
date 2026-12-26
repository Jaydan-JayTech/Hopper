part of '../room_screens.dart';

// Pro design: a sidebar with the steps down the left, like an editing app.
// Every room step (cards, what you filmed, copying, done) sits inside it.

/// Lets the classic top bar hide itself inside the Pro sidebar layout.
class _InProShell extends InheritedWidget {
  const _InProShell({required super.child});
  @override
  bool updateShouldNotify(_InProShell oldWidget) => false;
}

class ProShell extends StatelessWidget {
  const ProShell({super.key, required this.step, required this.child});

  /// 0 cards, 1 what you filmed, 2 copy and check, 3 done (all 3 ticked).
  final int step;
  final Widget child;

  static bool inShell(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_InProShell>() != null;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return _InProShell(
      child: Container(
        color: c.bg,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _ProSidebar(step: step),
          Expanded(child: child),
        ]),
      ),
    );
  }
}

class _ProSidebar extends StatelessWidget {
  const _ProSidebar({required this.step});
  final int step;

  // Three steps, matching "Step 1 of 3" on the screens. Done is the screen
  // after them, so on it all three are ticked.
  static const _steps = ['Cards', 'What you filmed', 'Copy and check'];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final space = state.mainSpace;
    final dest = state.settings.mainDestination;

    Widget stepRow(int i) {
      final active = i == step;
      final done = i < step;
      return Semantics(
        label:
            '${_steps[i]}${active ? ', current step' : done ? ', done' : ''}',
        child: ExcludeSemantics(
          child: Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
                color: active ? c.lineSoft : null,
                borderRadius: rad(8)),
            child: Row(children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active ? c.accent : (done ? c.success : null),
                  border: active || done ? null : Border.all(color: c.edge),
                ),
                child: done
                    ? Icon(Icons.check, size: 14, color: c.bg)
                    : Text('${i + 1}',
                        style: body(12, active ? c.onAccent : c.muted,
                            weight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(_steps[i],
                    style: body(14, active || done ? c.ink : c.muted,
                        weight: active ? FontWeight.w700 : FontWeight.w500)),
              ),
            ]),
          ),
        ),
      );
    }

    return Container(
      width: 236,
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
      decoration: BoxDecoration(
          color: const Color(0xFF1B1C20),
          border: Border(right: BorderSide(color: c.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
          child: Row(children: [
            const LogoMark(),
            const SizedBox(width: 10),
            Text('Hopper', style: body(17, c.ink, weight: FontWeight.w700)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 18),
          child: Text(state.settings.roomName,
              overflow: TextOverflow.ellipsis,
              style: body(12, c.muted, weight: FontWeight.w600)),
        ),
        for (var i = 0; i < _steps.length; i++) stepRow(i),
        const Spacer(),
        if (state.settings.onAirButton) ...[
          const Align(alignment: Alignment.centerLeft, child: OnAirPill()),
          const SizedBox(height: 12),
        ],
        if (dest.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: c.panel,
                borderRadius: rad(10),
                border: Border.all(color: c.line)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // "Server", not the folder's name: a folder called Hopper read
              // like the app's name.
              Text('Server',
                  semanticsLabel: 'Server, ${p.basename(dest)}',
                  style: body(13, c.ink, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                  state.serverDown
                      ? (state.holding ? 'Down · keeping it here' : 'Can’t reach it')
                      : space == null
                          ? 'Checking space…'
                          : '${formatBytes(space.$1)} free',
                  style: body(12, state.serverDown ? c.danger : c.soft)),
              if (space != null && space.$2 > 0) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: rad(9),
                  child: LinearProgressIndicator(
                    value: (1 - space.$1 / space.$2).clamp(0.0, 1.0),
                    minHeight: 5,
                    backgroundColor: c.line,
                    color: space.$1 / space.$2 < 0.15 ? c.danger : c.success,
                  ),
                ),
              ],
            ]),
          ),
        const SizedBox(height: 8),
        ChunkyButton(
            label: 'Staff',
            kind: ButtonStyleKind.quiet,
            height: 40,
            onPressed: () => openStaffMenu(context, state)),
      ]),
    );
  }
}
