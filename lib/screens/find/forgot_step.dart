part of '../find_screens.dart';

// Can't remember the code: card back in, check your phone, or staff unlock.

// =====================================================================
// Can't remember the code: three safe ways
// =====================================================================

class _ForgotStep extends StatefulWidget {
  const _ForgotStep({super.key});
  @override
  State<_ForgotStep> createState() => _ForgotStepState();
}

class _ForgotStepState extends State<_ForgotStep> {
  String _way = 'card';
  bool _unlocked = false;
  String? _shown; // one code at a time
  DateTime _lockAt = DateTime.now();
  Timer? _tick;

  static const _unlockFor = Duration(minutes: 1);

  Future<void> _unlock() async {
    final state = AppScope.read(context);
    if (state.settings.staffPinHash.isEmpty) return;
    final ok = await askStaffPin(context, state.settings);
    if (ok && mounted) {
      setState(() {
        _unlocked = true;
        _lockAt = DateTime.now().add(_unlockFor);
      });
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (DateTime.now().isAfter(_lockAt)) {
          _lock();
        } else {
          setState(() {});
        }
      });
    }
  }

  void _lock() {
    _tick?.cancel();
    setState(() {
      _unlocked = false;
      _shown = null;
    });
  }

  /// Any staff action keeps it unlocked for another minute.
  void _touch() => _lockAt = DateTime.now().add(_unlockFor);

  @override
  void dispose() {
    _tick?.cancel(); // leaving this screen locks it
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final ways = [
      ('card', '1', 'Put the card back in', 'If it’s not formatted, Hopper finds the code itself.', const Color(0xFF3D6FD9)),
      ('photo', '2', 'Check your phone', 'The photo of your code, or the receipt.', const Color(0xFF1F7A4D)),
      ('staff', '3', 'Ask a staff member', 'They unlock it with their PIN, here or from the office.', c.accent),
    ];

    Widget panel() {
      switch (_way) {
        case 'photo':
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const MonoLabel('2 · Check your phone'),
            const SizedBox(height: 6),
            Text('Look for a big orange code', style: display(32, c.ink)),
            const SizedBox(height: 8),
            Text(
              'At the end of every copy, Hopper asks you to photograph your code. Look in your camera roll for the day you filmed, or check the printed receipt if your room has a printer.',
              style: body(16, c.soft, height: 1.5),
            ),
            const Spacer(),
            Container(
              width: 220,
              height: 260,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: HopperColors.dark.bg, borderRadius: BorderRadius.circular(28), border: Border.all(color: c.ink, width: 4)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('YOUR SHOOT CODE', style: mono(10, HopperColors.dark.muted, letterSpacing: 1)),
                const SizedBox(height: 8),
                Text('ORANGE\nFOX-42', textAlign: TextAlign.center, style: display(24, HopperColors.dark.accent, height: 1.1)),
              ]),
            ),
          ]);
        case 'staff':
          final noPin = state.settings.staffPinHash.isEmpty;
          final shoots = state.todaysShootsHere;
          if (!_unlocked) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const MonoLabel('3 · A staff member unlocks it here'),
              const SizedBox(height: 6),
              Text('Staff type their PIN on this screen', style: display(30, c.ink)),
              const SizedBox(height: 8),
              Text(
                'Then today’s shoots in this room appear, just times and cameras. Staff can also do this from their office (Footage → Show code).',
                style: body(16, c.soft, height: 1.5),
              ),
              const SizedBox(height: 18),
              ChunkyButton(
                label: noPin ? 'Set a staff PIN in Settings first' : 'Staff: unlock with PIN',
                icon: Icons.lock_open,
                kind: ButtonStyleKind.dark,
                height: 56,
                onPressed: noPin ? null : _unlock,
              ),
            ]);
          }
          final secs = _lockAt.difference(DateTime.now()).inSeconds.clamp(0, 60);
          _StaffPick? pick;
          for (final r in shoots) {
            if (r.code == _shown) pick = _StaffPick(r.code, r.time, r.cameras.isNotEmpty ? r.cameras.join(' · ') : r.preset);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Which one is theirs?', style: display(28, c.ink))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: c.warnBg, borderRadius: BorderRadius.circular(999)),
                child: Text('🔓 Locks again in 0:${twoDigits(secs)}', style: body(13, c.warnInk, weight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              ChunkyButton(label: 'Lock now', kind: ButtonStyleKind.dark, height: 40, onPressed: _lock),
            ]),
            const SizedBox(height: 6),
            Text('Ask when they copied it and which camera, then tap it. One code shows at a time.', style: body(15, c.soft)),
            const SizedBox(height: 14),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  flex: 5,
                  child: shoots.isEmpty
                      ? Text('No shoots copied on this computer today.', style: body(15, c.muted))
                      : ListView(children: [
                          for (final r in shoots)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  _touch();
                                  if (_shown != r.code) state.logStaffShowed(r.code);
                                  setState(() => _shown = _shown == r.code ? null : r.code);
                                },
                                child: AnimatedContainer(
                                  duration: Motion.d(context, 160),
                                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                                  decoration: BoxDecoration(
                                    color: c.panel,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: _shown == r.code ? c.ink : c.line, width: _shown == r.code ? 3 : 2),
                                    boxShadow: _shown == r.code ? [BoxShadow(color: c.accent, offset: const Offset(4, 4))] : null,
                                  ),
                                  child: Row(children: [
                                    SizedBox(width: 72, child: Text('${twoDigits(r.time.hour)}:${twoDigits(r.time.minute)}', style: display(22, c.ink))),
                                    Expanded(
                                      child: Text(
                                        r.cameras.isNotEmpty ? r.cameras.join(' · ') : '${r.cards} card${r.cards == 1 ? '' : 's'} · ${r.preset}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: body(14, c.ink),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(_shown == r.code ? 'Showing →' : 'Show code', style: body(13, _shown == r.code ? c.ink : c.muted, weight: FontWeight.w700)),
                                  ]),
                                ),
                              ),
                            ),
                        ]),
                ),
                const SizedBox(width: 18),
                Expanded(
                  flex: 6,
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: HopperColors.dark.bg,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [BoxShadow(color: c.accent, offset: const Offset(6, 6))],
                    ),
                    child: pick == null
                        ? Center(child: Text('Tap a shoot on the left', style: display(24, HopperColors.dark.muted)))
                        : PopIn(
                            key: ValueKey(pick.code),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Text('YOUR SHOOT CODE', style: mono(14, HopperColors.dark.muted, weight: FontWeight.w600, letterSpacing: 3)),
                              const SizedBox(height: 10),
                              Text(codeWordIcons[pick.code.split('-').length > 1 ? pick.code.split('-')[1] : ''] ?? '🎬', style: const TextStyle(fontSize: 56)),
                              const SizedBox(height: 6),
                              FittedBox(fit: BoxFit.scaleDown, child: Text(pick.code, style: display(80, HopperColors.dark.accent, height: 1))),
                              const SizedBox(height: 10),
                              Text('copied at ${twoDigits(pick.time.hour)}:${twoDigits(pick.time.minute)} · ${pick.what}',
                                  textAlign: TextAlign.center, style: body(15, HopperColors.dark.soft)),
                              const SizedBox(height: 24),
                              ChunkyButton(
                                label: 'Open their footage',
                                icon: Icons.arrow_forward,
                                trailingIcon: true,
                                kind: ButtonStyleKind.primary,
                                height: 60,
                                fontSize: 20,
                                onPressed: () {
                                  _tick?.cancel();
                                  state.lookUpCode(pick!.code, staff: true);
                                },
                              ),
                              const SizedBox(height: 10),
                              Text('Remind them to take a photo of it.', style: body(13, HopperColors.dark.muted)),
                            ]),
                          ),
                  ),
                ),
              ]),
            ),
          ]);
        default:
          final known = state.cardsWithCodes;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const MonoLabel('1 · Put the card back in'),
            const SizedBox(height: 6),
            Text('Haven’t formatted it yet? Easy.', style: display(32, c.ink)),
            const SizedBox(height: 8),
            Text(
              'Hopper recognises footage it has already copied. Put the same card in and the code shows here. There’s also a small $hopperCodeFileName file on the card you can open on any computer.',
              style: body(16, c.soft, height: 1.5),
            ),
            const Spacer(),
            if (known.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line, width: 2)),
                child: Row(children: [
                  PulseDot(color: c.accent, size: 14),
                  const SizedBox(width: 14),
                  Expanded(child: Text('Waiting for a card…', style: display(20, c.ink))),
                ]),
              )
            else
              for (final card in known)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: HopperColors.dark.bg, borderRadius: BorderRadius.circular(18)),
                    child: Row(children: [
                      Icon(Icons.sd_card, size: 46, color: HopperColors.dark.ink),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('This card (${card.model.isEmpty ? card.volumeName : card.model}) was copied as',
                              style: body(14, HopperColors.dark.soft)),
                          const SizedBox(height: 4),
                          StampIn(child: Text(card.hopperCode!, style: display(30, HopperColors.dark.accent))),
                        ]),
                      ),
                      ChunkyButton(
                        label: 'Open my footage',
                        kind: ButtonStyleKind.primary,
                        height: 56,
                        onPressed: () => state.lookUpCode(card.hopperCode!),
                      ),
                    ]),
                  ),
                ),
          ]);
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 30, 48, 26),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 520,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FadeSlideIn(child: Text('Three ways to get it back', style: display(44, c.ink, height: 1))),
            const SizedBox(height: 8),
            Text('Tap one to see how it works.', style: body(16, c.soft)),
            const SizedBox(height: 18),
            for (final (id, n, title, sub, color) in ways)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Material(
                  color: c.panel,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: _way == id ? c.ink : c.line, width: _way == id ? 3 : 2)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _way = id),
                    child: AnimatedContainer(
                      duration: Motion.d(context, 180),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: c.panel, 
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: _way == id ? [BoxShadow(color: color, offset: const Offset(5, 5))] : null,
                      ),
                      child: Row(children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.ink, width: 2)),
                          child: Center(child: Text(n, style: display(20, Colors.white))),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(title, style: display(21, c.ink)),
                            Text(sub, style: body(14, c.soft)),
                          ]),
                        ),
                        Icon(Icons.arrow_forward, color: c.ink),
                      ]),
                    ),
                  ),
                ),
              ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: 2)),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: 'Why not just list today’s shoots? ', style: body(13, c.ink, weight: FontWeight.w700)),
                TextSpan(
                  text: 'Anyone could pick someone else’s. Each way needs the card, the photo or a staff member, so footage stays with the right person.',
                  style: body(13, c.soft, height: 1.45),
                ),
              ])),
            ),
            const SizedBox(height: 12),
            Row(children: [
              ChunkyButton(label: 'I’ve got it now', kind: ButtonStyleKind.primary, height: 52, onPressed: () => state.setFindStep('code')),
              const SizedBox(width: 10),
              ChunkyButton(label: 'Back', kind: ButtonStyleKind.quiet, height: 52, onPressed: state.endFind),
            ]),
          ]),
        ),
        const SizedBox(width: 32),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(26),
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.ink, width: 2),
              boxShadow: [BoxShadow(color: c.ink, offset: const Offset(8, 8))],
            ),
            child: AnimatedSwitcher(
              duration: Motion.d(context, 220),
              child: KeyedSubtree(key: ValueKey('$_way-$_unlocked'), child: panel()),
            ),
          ),
        ),
      ]),
    );
  }
}

/// What the staff code panel shows for one shoot.
class _StaffPick {
  _StaffPick(this.code, this.time, this.what);
  final String code;
  final DateTime time;
  final String what;
}
