import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../models.dart';
import '../services/find.dart';
import '../services/room.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'room_screens.dart';
import 'staff_pin.dart';

/// "Find my footage": a student gets an earlier shoot back with its code,
/// then opens it or takes it to their own computer.
/// No names or logins. 3 wrong codes locks it for a minute; only the last
/// 30 days; Hopper never deletes or moves footage on the server.
class FindFlow extends StatelessWidget {
  const FindFlow({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final steps = [
      ('code', 'Your code'),
      ('forgot', 'Can’t remember'),
      if (state.found != null) ('found', 'Your footage'),
      if (state.found != null) ('take', 'Take it home'),
    ];
    return Column(children: [
      RoomTopBar(
        middle: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (id, label) in steps)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: AnimatedContainer(
                duration: Motion.d(context, 200),
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: state.findStep == id ? c.ink : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: state.findStep == id ? null : Border.all(color: c.line, width: 2),
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(label, style: body(14, state.findStep == id ? c.inkOnInk : c.soft, weight: FontWeight.w600)),
                ),
              ),
            ),
        ]),
      ),
      Expanded(
        child: AnimatedSwitcher(
          duration: Motion.d(context, 300),
          transitionBuilder: Motion.screenTransition,
          child: switch (state.findStep) {
            'forgot' => const _ForgotStep(key: ValueKey('forgot')),
            'found' => const _FoundStep(key: ValueKey('found')),
            'take' => _TakeStep(key: ValueKey('take-${state.takeStep}')),
            _ => const _CodeStep(key: ValueKey('code')),
          },
        ),
      ),
    ]);
  }
}

// =====================================================================
// Step 1: the code (three boxes, no scrolling)
// =====================================================================

class _CodeStep extends StatefulWidget {
  const _CodeStep({super.key});
  @override
  State<_CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends State<_CodeStep> {
  String _active = 'colour'; // colour · word · num
  String _colour = '';
  String _word = '';
  String _num = '';
  final _typed = TextEditingController();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Keeps the "wait N seconds" countdown moving.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && AppScope.read(context).findLockSeconds > 0) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _typed.dispose();
    super.dispose();
  }

  bool get _ready => _colour.isNotEmpty && _word.isNotEmpty && _num.length == 2;
  String get _typedCode => _typed.text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '-');
  bool get _typedOk => RegExp(r'^[A-Z]+-[A-Z]+-\d{2}$').hasMatch(_typedCode);

  void _go() {
    final state = AppScope.read(context);
    if (_typedOk) {
      state.lookUpCode(_typedCode);
    } else if (_ready) {
      state.lookUpCode('$_colour-$_word-$_num');
    }
  }

  void _key(String k) {
    setState(() {
      if (k == 'C') {
        _num = '';
      } else if (k == '⌫') {
        if (_num.isNotEmpty) _num = _num.substring(0, _num.length - 1);
      } else {
        _num = (_num.length >= 2 ? '' : _num) + k;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final locked = state.findLockSeconds;

    Widget box(String id, String label, String value, Widget badge) {
      final on = _active == id;
      return Expanded(
        child: Material(
          color: c.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: on ? c.ink : c.line, width: 3)),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _active = id),
            child: AnimatedContainer(
              duration: Motion.d(context, 180),
              height: 112,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                boxShadow: on ? [BoxShadow(color: c.accent, offset: const Offset(6, 6))] : null,
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: mono(12, c.muted, weight: FontWeight.w700, letterSpacing: 1)),
                const Spacer(),
                Row(children: [
                  badge,
                  const SizedBox(width: 12),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(value, style: display(36, value.startsWith('Tap') ? c.muted : c.ink)),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      );
    }

    Widget badge(Color bg, Widget child) => Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.ink, width: 2)),
          child: Center(child: child),
        );

    Widget tile({required bool on, required VoidCallback onTap, required Widget lead, required String label}) => Material(
          color: c.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? c.ink : c.line, width: on ? 3 : 2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: on ? [BoxShadow(color: c.ink, offset: const Offset(4, 4))] : null,
              ),
              child: Row(children: [
                lead,
                const SizedBox(width: 12),
                Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(label, style: display(22, c.ink)))),
              ]),
            ),
          ),
        );

    final picker = switch (_active) {
      'colour' => GridView.builder(
          key: const ValueKey('colour'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 14, crossAxisSpacing: 14, mainAxisExtent: 92),
          itemCount: codeColours.length,
          itemBuilder: (_, i) {
            final w = codeColours[i];
            return tile(
              on: _colour == w,
              onTap: () => setState(() {
                _colour = w;
                _active = 'word';
              }),
              lead: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: Color(codeColourValues[w] ?? 0xFFFFFFFF), shape: BoxShape.circle, border: Border.all(color: c.ink, width: 2)),
              ),
              label: w,
            );
          },
        ),
      'word' => GridView.builder(
          key: const ValueKey('word'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 12, crossAxisSpacing: 14, mainAxisExtent: 74),
          itemCount: codeWords.length,
          itemBuilder: (_, i) {
            final w = codeWords[i];
            return tile(
              on: _word == w,
              onTap: () => setState(() {
                _word = w;
                _active = 'num';
              }),
              lead: Text(codeWordIcons[w] ?? '•', style: const TextStyle(fontSize: 28)),
              label: w,
            );
          },
        ),
      _ => Row(key: const ValueKey('num'), crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 360,
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.55,
              children: [
                for (final k in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '⌫', '0', 'C'])
                  Material(
                    color: c.panel,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.ink, width: 2)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _key(k),
                      child: Center(child: Text(k, style: display(28, c.ink))),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 22),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: 2)),
              child: Text('Numbers are always two digits, from 10 to 99.', style: body(15, c.soft, height: 1.5)),
            ),
          ),
        ]),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 28, 48, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FadeSlideIn(child: Text('What’s your shoot code?', style: display(46, c.ink, height: 1))),
        const SizedBox(height: 6),
        Text('Tap each box, then pick. It’s on your photo, your receipt, or the card.', style: body(17, c.soft)),
        const SizedBox(height: 20),
        Row(children: [
          box(
            'colour',
            'COLOUR',
            _colour.isEmpty ? 'Tap to pick' : _colour,
            badge(_colour.isEmpty ? c.bg : Color(codeColourValues[_colour] ?? 0xFFFFFFFF), _colour.isEmpty ? Text('?', style: display(20, c.muted)) : const SizedBox()),
          ),
          const SizedBox(width: 16),
          box(
            'word',
            'ANIMAL',
            _word.isEmpty ? 'Tap to pick' : _word,
            badge(c.bg, Text(_word.isEmpty ? '?' : (codeWordIcons[_word] ?? '•'), style: _word.isEmpty ? display(20, c.muted) : const TextStyle(fontSize: 24))),
          ),
          const SizedBox(width: 16),
          box('num', 'NUMBER', _num.isEmpty ? '··' : _num.padRight(2, '·'), badge(c.bg, Text('#', style: display(20, c.ink)))),
        ]),
        const SizedBox(height: 20),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.d(context, 220),
                transitionBuilder: Motion.screenTransition,
                layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, if (current != null) current]),
                child: picker,
              ),
            ),
            const SizedBox(width: 24),
            SizedBox(
              width: 310,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: HopperColors.dark.bg,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [BoxShadow(color: c.accent, offset: const Offset(6, 6))],
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('YOUR CODE', style: mono(12, HopperColors.dark.muted, weight: FontWeight.w600, letterSpacing: 1)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _typedOk ? _typedCode : '${_colour.isEmpty ? '···' : _colour}-${_word.isEmpty ? '···' : _word}-${_num.isEmpty ? '··' : _num}',
                        style: display(28, HopperColors.dark.accent),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 14),
                if (state.findError.isNotEmpty || locked > 0) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: c.warnBg, borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      locked > 0 ? 'Too many tries. Wait $locked seconds, or ask a staff member.' : state.findError,
                      style: body(14, c.warnInk, weight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                ChunkyButton(
                  label: state.findBusy ? 'Looking…' : 'Find it',
                  icon: Icons.arrow_forward,
                  trailingIcon: true,
                  kind: ButtonStyleKind.primary,
                  height: 68,
                  fontSize: 24,
                  expand: true,
                  onPressed: !state.findBusy && locked == 0 && (_ready || _typedOk) ? _go : null,
                ),
                const SizedBox(height: 10),
                ChunkyButton(label: 'I can’t remember it', height: 50, expand: true, onPressed: () => state.setFindStep('forgot')),
                const SizedBox(height: 14),
                TextField(
                  controller: _typed,
                  textCapitalization: TextCapitalization.characters,
                  style: mono(14, c.ink, weight: FontWeight.w600),
                  onSubmitted: (_) => _go(),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: c.panel,
                    hintText: 'Older code? Type it here',
                    hintStyle: body(14, c.muted),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.line, width: 2)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.line, width: 2)),
                  ),
                ),
                const Spacer(),
                Row(children: [
                  Expanded(
                    child: Text('No names or logins. 3 wrong codes waits a minute. Last $findDays days only.',
                        style: body(12, c.muted, height: 1.4)),
                  ),
                  const SizedBox(width: 10),
                  ChunkyButton(label: 'Back', kind: ButtonStyleKind.quiet, height: 44, onPressed: state.endFind),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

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
  final Set<String> _shown = {};

  Future<void> _unlock() async {
    final state = AppScope.read(context);
    if (state.settings.staffPinHash.isEmpty) return;
    final ok = await askStaffPin(context, state.settings);
    if (ok && mounted) setState(() => _unlocked = true);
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
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const MonoLabel('3 · A staff member unlocks it here'),
            const SizedBox(height: 6),
            Text(_unlocked ? 'Today’s shoots in this room' : 'Staff type their PIN on this screen', style: display(30, c.ink)),
            const SizedBox(height: 8),
            Text(
              _unlocked
                  ? 'Just times and cameras. The student says which is theirs, then tap Show code.'
                  : 'Then today’s shoots in this room appear. Staff can also do this from their office (Footage → Show code).',
              style: body(16, c.soft, height: 1.5),
            ),
            const SizedBox(height: 16),
            if (!_unlocked)
              ChunkyButton(
                label: noPin ? 'Set a staff PIN in Settings first' : 'Staff: unlock with PIN',
                icon: Icons.lock_open,
                kind: ButtonStyleKind.dark,
                height: 56,
                onPressed: noPin ? null : _unlock,
              )
            else if (shoots.isEmpty)
              Text('No shoots copied on this computer today.', style: body(15, c.muted))
            else
              Expanded(
                child: ListView(children: [
                  for (final r in shoots)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: _shown.contains(r.code) ? c.ink : c.line, width: 2)),
                        child: Row(children: [
                          SizedBox(width: 72, child: Text('${twoDigits(r.time.hour)}:${twoDigits(r.time.minute)}', style: display(22, c.ink))),
                          Expanded(
                            child: Text(
                              r.cameras.isNotEmpty ? r.cameras.join(' · ') : '${r.cards} card${r.cards == 1 ? '' : 's'} · ${r.preset}',
                              overflow: TextOverflow.ellipsis,
                              style: body(15, c.ink),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _shown.contains(r.code)
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(color: HopperColors.dark.bg, borderRadius: BorderRadius.circular(10)),
                                  child: Text(r.code, style: display(18, HopperColors.dark.accent)),
                                )
                              : ChunkyButton(
                                  label: 'Show code',
                                  height: 40,
                                  onPressed: () {
                                    state.logStaffShowed(r.code);
                                    setState(() => _shown.add(r.code));
                                  },
                                ),
                        ]),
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
              'Hopper recognises footage it has already copied. Put the same card in and the code shows here. There’s also a small ${AppStateCodeFile.name} file on the card you can open on any computer.',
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
                      decoration: BoxDecoration(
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

/// Name of the small file Hopper leaves on cards.
class AppStateCodeFile {
  static const name = 'HOPPER-CODE.txt';
}

// =====================================================================
// Your footage
// =====================================================================

class _FoundStep extends StatefulWidget {
  const _FoundStep({super.key});
  @override
  State<_FoundStep> createState() => _FoundStepState();
}

class _FoundStepState extends State<_FoundStep> {
  MediaKind? _tab; // null = all

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final s = state.found;
    if (s == null) return const SizedBox();
    final files = state.foundFiles;
    int count(Set<MediaKind> k) => files.where((f) => k.contains(f.kind)).length;
    final photoKinds = {MediaKind.raw, MediaKind.jpeg};
    final shown = files.where((f) {
      if (_tab == null) return true;
      if (_tab == MediaKind.raw) return photoKinds.contains(f.kind);
      return f.kind == _tab;
    }).toList();
    final tabs = <(MediaKind?, String)>[
      (null, 'All · ${files.length}'),
      if (count({MediaKind.video}) > 0) (MediaKind.video, 'Video · ${count({MediaKind.video})}'),
      if (count(photoKinds) > 0) (MediaKind.raw, 'Photos · ${count(photoKinds)}'),
      if (count({MediaKind.audio}) > 0) (MediaKind.audio, 'Audio · ${count({MediaKind.audio})}'),
    ];
    final rec = s.record;
    final meta = [
      if (s.course.isNotEmpty) s.course,
      s.preset,
      '${s.cameras.length} card${s.cameras.length == 1 ? '' : 's'}',
      '${s.files} files',
      formatBytes(s.bytes),
    ].join(' · ');
    final videoDir = p.join(s.path, 'Video');

    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 28, 48, 26),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    'FOUND IT · ${s.date.day} ${_months[s.date.month - 1].toUpperCase()} ${s.date.year}${rec == null || rec.room.isEmpty ? '' : ' · ${rec.room.toUpperCase()}'}',
                    style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1),
                  ),
                  const SizedBox(height: 4),
                  Text(s.title.isEmpty ? s.code : s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(50, c.ink, height: 1)),
                  const SizedBox(height: 6),
                  Text(meta, style: body(16, c.soft)),
                ]),
              ),
              const SizedBox(width: 16),
              StampIn(
                child: Transform.rotate(
                  angle: -0.05,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: c.success, width: 3)),
                    child: Column(children: [
                      Text(s.code, style: display(20, c.success)),
                      Text(s.hasProblem ? 'see a staff member' : '✓ on the college server', style: body(12, c.success, weight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (k, label) in tabs)
                Material(
                  color: _tab == k ? c.ink : c.panel,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999), side: BorderSide(color: _tab == k ? c.ink : c.line, width: 2)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => setState(() => _tab = k),
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Center(widthFactor: 1, child: Text(label, style: body(14, _tab == k ? c.inkOnInk : c.ink, weight: FontWeight.w600))),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text('No files here.', style: body(15, c.muted)))
                  : GridView.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        mainAxisExtent: 150,
                      ),
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _FileTile(file: shown[i], color: _camColor(shown[i].camera)),
                    ),
            ),
            const SizedBox(height: 6),
            Text('Tap a file to play or view it.', style: body(13, c.muted)),
          ]),
        ),
        const SizedBox(width: 30),
        SizedBox(
          width: 340,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const MonoLabel('What now?'),
            const SizedBox(height: 12),
            _BigAction(
              icon: Icons.folder_open_outlined,
              title: SystemTools.isMac ? 'Open in Finder' : 'Open in File Explorer',
              sub: 'Copy or drag what you need from there.',
              primary: true,
              onTap: () => SystemTools.openFolder(s.path),
            ),
            const SizedBox(height: 12),
            _BigAction(
              icon: Icons.laptop_mac,
              title: 'Take it to my computer',
              sub: 'Copy it to this computer or your SSD to edit. Every file checked.',
              onTap: state.startTakeHome,
            ),
            const SizedBox(height: 12),
            if (Directory(videoDir).existsSync())
              _BigAction(
                icon: Icons.movie_outlined,
                title: 'Open the Video folder',
                sub: 'Drag it into Premiere or Resolve.',
                onTap: () => SystemTools.openFolder(videoDir),
              ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: 2)),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: 'Nothing is moved: ', style: body(13, c.ink, weight: FontWeight.w700)),
                TextSpan(text: 'Hopper only ever copies. Please don’t delete or rename files on the server.', style: body(13, c.soft, height: 1.45)),
              ])),
            ),
            const Spacer(),
            ChunkyButton(label: 'Done, close this', height: 54, expand: true, onPressed: state.endFind),
            const SizedBox(height: 6),
            Text('Closes by itself after 3 minutes.', textAlign: TextAlign.center, style: body(12, c.muted)),
          ]),
        ),
      ]),
    );
  }

  static const _palette = [0xFF3D6FD9, 0xFF1F7A4D, 0xFFB5459B, 0xFF1F8A8A, 0xFF8A6D1F];
  Color _camColor(String cam) {
    if (cam.toLowerCase().startsWith('audio')) return const Color(0xFFFF6B2C);
    final m = RegExp(r'^Cam ([A-Z])').firstMatch(cam);
    if (m != null) return Color(_palette[(m.group(1)!.codeUnitAt(0) - 65) % _palette.length]);
    return Color(_palette[cam.length % _palette.length]);
  }
}

// =====================================================================
// Take it to my computer: where → copy + check → done
// =====================================================================

class _TakeStep extends StatelessWidget {
  const _TakeStep({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return switch (state.takeStep) {
      'copy' => const _TakeCopying(),
      'done' => const _TakeDone(),
      _ => const _TakeWhere(),
    };
  }
}

String _camName(String cam) => cam.isEmpty ? 'Other files' : cam;

class _TakeWhere extends StatelessWidget {
  const _TakeWhere();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final s = state.found;
    if (s == null) return const SizedBox();
    final bytes = state.takeBytes;
    final place = state.takePlace;
    final canGo = place != null && place.fits(bytes) && state.takeSelected.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 28, 48, 24),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FadeSlideIn(child: Text('Where are you editing?', style: display(44, c.ink, height: 1))),
            const SizedBox(height: 8),
            Text('The server’s too slow to edit from. Hopper copies your shoot somewhere fast and checks every file.', style: body(16, c.soft)),
            const SizedBox(height: 16),
            if (state.takeError != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: c.warnBg, borderRadius: BorderRadius.circular(12)),
                child: Text(state.takeError!, style: body(14, c.warnInk, weight: FontWeight.w600)),
              ),
              const SizedBox(height: 12),
            ],
            Expanded(
              child: ListView(children: [
                for (final t in state.takePlaces)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _PlaceTile(place: t, selected: place?.path == t.path, bytes: bytes, onTap: () => state.pickTakePlace(t)),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              ChunkyButton(
                label: 'Choose another folder…',
                icon: Icons.folder_outlined,
                height: 46,
                onPressed: () async {
                  final dir = await getDirectoryPath(confirmButtonText: 'Copy here');
                  if (dir != null) await state.addTakeFolder(dir);
                },
              ),
              const SizedBox(width: 10),
              ChunkyButton(label: 'Look for drives again', icon: Icons.refresh, kind: ButtonStyleKind.quiet, height: 46, onPressed: state.refreshTakePlaces),
            ]),
          ]),
        ),
        const SizedBox(width: 30),
        SizedBox(
          width: 380,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.ink, width: 2)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const MonoLabel('What’s coming'),
                const SizedBox(height: 6),
                Text(s.title.isEmpty ? s.code : s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(24, c.ink)),
                Text('${s.code} · ${formatBytes(bytes)}', style: body(14, c.soft)),
                const SizedBox(height: 12),
                for (final (cam, size) in state.takeCameraSizes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => state.toggleTakeCamera(cam),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: c.lineSoft, width: 2)),
                        child: Row(children: [
                          Icon(state.takeCameras.contains(cam) ? Icons.check_box : Icons.check_box_outline_blank, color: c.ink),
                          const SizedBox(width: 10),
                          Expanded(child: Text(_camName(cam), overflow: TextOverflow.ellipsis, style: body(14, c.ink, weight: FontWeight.w600))),
                          Text(formatBytes(size), style: body(13, c.muted)),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => state.setTakeEditor(!state.takeEditor),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: 2)),
                child: Row(children: [
                  Icon(state.takeEditor ? Icons.check_box : Icons.check_box_outline_blank, color: c.ink),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Make an editing folder (Footage, Audio, Photos, Graphics, Project, Exports)', style: body(14, c.ink)),
                  ),
                ]),
              ),
            ),
            const Spacer(),
            ChunkyButton(
              label: place == null
                  ? 'Pick where it goes'
                  : !place.fits(bytes)
                      ? 'Not enough room there'
                      : 'Copy ${formatBytes(bytes)}',
              icon: Icons.arrow_forward,
              trailingIcon: true,
              kind: ButtonStyleKind.primary,
              height: 70,
              fontSize: 22,
              expand: true,
              onPressed: canGo ? state.runTakeHome : null,
            ),
            const SizedBox(height: 10),
            ChunkyButton(label: 'Back to my footage', height: 48, expand: true, onPressed: () => state.setFindStep('found')),
          ]),
        ),
      ]),
    );
  }
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({required this.place, required this.selected, required this.bytes, required this.onTap});
  final TakePlace place;
  final bool selected;
  final int bytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final ok = place.fits(bytes);
    final isComputer = place.volumePath == null && place.name == 'This computer';
    final (tag, tagBg, tagFg) = !ok
        ? ('Not enough room', c.warnBg, c.warnInk)
        : isComputer
            ? ('Fastest', c.successSoft, c.successInk)
            : place.volumePath != null
                ? ('Take it with you', c.successSoft, c.successInk)
                : ('Your folder', c.bg, c.soft);
    return Opacity(
      opacity: ok ? 1 : 0.55,
      child: Material(
        color: c.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: selected ? c.ink : c.line, width: selected ? 3 : 2)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: ok ? onTap : null,
          child: AnimatedContainer(
            duration: Motion.d(context, 180),
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: selected ? [BoxShadow(color: c.accent, offset: const Offset(5, 5))] : null,
            ),
            child: Row(children: [
              Icon(isComputer ? Icons.computer : (place.volumePath != null ? Icons.usb : Icons.folder_outlined), size: 34, color: c.ink),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(place.name, style: display(21, c.ink)),
                  Text(
                    '${place.sub}${place.free == null ? '' : ' · ${formatBytes(place.free!)} free'}',
                    overflow: TextOverflow.ellipsis,
                    style: body(13, c.soft),
                  ),
                  if (place.total != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(value: place.used, minHeight: 8, color: ok ? c.ink : c.warnInk, backgroundColor: c.line),
                    ),
                  ],
                ]),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: tagBg, borderRadius: BorderRadius.circular(999)),
                child: Text(tag, style: body(12, tagFg, weight: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TakeCopying extends StatelessWidget {
  const _TakeCopying();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final prog = state.takeProgress;
    final pct = ((prog?.fraction ?? 0) * 100).floor();
    final place = state.takePlace;
    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 32, 48, 26),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('SERVER → ${(place?.name ?? '').toUpperCase()}', style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              CountText(value: pct.toDouble(), suffix: '%', style: display(110, c.ink, height: 0.95)),
              const SizedBox(width: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(prog?.phase == 'checking' ? 'checking' : 'copied', style: display(24, c.soft)),
              ),
            ]),
            const SizedBox(height: 16),
            ShimmerBar(fraction: prog?.fraction ?? 0, color: c.ink),
            const SizedBox(height: 22),
            Expanded(
              child: ListView(children: [
                for (final e in (prog?.cameraState.entries ?? const <MapEntry<String, String>>[]))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.lineSoft, width: 2)),
                      child: Row(children: [
                        Expanded(child: Text(_camName(e.key), style: body(15, c.ink, weight: FontWeight.w600))),
                        _StateBadge(state: e.value),
                      ]),
                    ),
                  ),
              ]),
            ),
            Row(children: [
              ChunkyButton(label: 'Stop', height: 50, onPressed: state.cancelTakeHome),
              const SizedBox(width: 14),
              Expanded(child: Text('Pulled the drive out by mistake? Put it back and press Copy again. It carries on from where it got to.', style: body(14, c.soft))),
            ]),
          ]),
        ),
        const SizedBox(width: 30),
        SizedBox(
          width: 340,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: HopperColors.dark.bg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [BoxShadow(color: c.accent, offset: const Offset(6, 6))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('HOW IT KEEPS IT SAFE', style: mono(12, HopperColors.dark.muted, letterSpacing: 1)),
              const SizedBox(height: 12),
              for (final t in [
                'Copies, never moves. The server copy stays put.',
                'Checks every file matches (MD5), like the card copy.',
                'Checked there’s room before it started.',
                'Half-copied files never look finished.',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('✓  $t', style: body(15, HopperColors.dark.ink, height: 1.45)),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.state});
  final String state;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final (text, bg, fg) = switch (state) {
      'checked' => ('Checked', c.successSoft, c.successInk),
      'copying' => ('Copying', c.accentSoft, c.ink),
      'problem' => ('Problem', c.warnBg, c.warnInk),
      _ => ('Waiting', c.bg, c.soft),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: body(12, fg, weight: FontWeight.w700)),
    );
  }
}

class _TakeDone extends StatelessWidget {
  const _TakeDone();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final files = state.takeSelected;
    final drive = state.takePlace?.volumePath;
    return Padding(
      padding: const EdgeInsets.fromLTRB(70, 30, 70, 30),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${files.length} FILES · ${formatBytes(state.takeBytes)} · CHECKED', style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
              const SizedBox(height: 6),
              FadeSlideIn(child: Text('On your ${drive == null ? 'computer' : 'drive'}.\nGo edit.', style: display(80, c.ink, height: 0.95))),
            ]),
          ),
          StampIn(
            child: Transform.rotate(
              angle: -0.05,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.success, width: 4)),
                child: Column(children: [
                  Text('SAFE TO EDIT', style: display(30, c.success)),
                  Text('every file matches', style: body(14, c.success, weight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 26),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: HopperColors.dark.bg, borderRadius: BorderRadius.circular(16)),
          child: Text(state.takeResultPath, style: mono(15, HopperColors.dark.ink, weight: FontWeight.w600)),
        ),
        const SizedBox(height: 22),
        Wrap(spacing: 14, runSpacing: 12, children: [
          ChunkyButton(
            label: 'Open the folder',
            icon: Icons.folder_open_outlined,
            kind: ButtonStyleKind.primary,
            height: 66,
            fontSize: 20,
            onPressed: () => SystemTools.openFolder(state.takeResultPath),
          ),
          if (drive != null)
            ChunkyButton(
              label: 'Eject the drive',
              icon: Icons.eject_outlined,
              height: 66,
              onPressed: () async {
                final err = await state.ejectTakeDrive();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Ejected. You can unplug it now.')));
                }
              },
            ),
          ChunkyButton(label: 'Done', kind: ButtonStyleKind.quiet, height: 66, onPressed: state.endFind),
        ]),
      ]),
    );
  }
}

class _BigAction extends StatelessWidget {
  const _BigAction({required this.icon, required this.title, required this.sub, required this.onTap, this.primary = false});
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final fg = primary ? c.onAccent : c.ink;
    return Material(
      color: primary ? c.accent : c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.ink, width: primary ? 3 : 2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: primary ? [BoxShadow(color: c.shadow, offset: const Offset(5, 5))] : null,
          ),
          child: Row(children: [
            Icon(icon, size: 30, color: fg),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: display(20, fg)),
                Text(sub, style: body(13, primary ? fg : c.soft)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({required this.file, required this.color});
  final FoundFile file;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final icon = switch (file.kind) {
      MediaKind.video => Icons.play_circle_outline,
      MediaKind.audio => Icons.graphic_eq,
      _ => Icons.photo_outlined,
    };
    final camShort = file.camera.split(' - ').first;
    return Material(
      color: c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.ink, width: 2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => SystemTools.openFile(file.path),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              if (file.kind == MediaKind.jpeg)
                Image.file(
                  File(file.path),
                  fit: BoxFit.cover,
                  cacheWidth: 360,
                  errorBuilder: (_, __, ___) => Container(color: c.tints[file.name.length % c.tints.length]),
                )
              else
                Container(
                  color: file.kind == MediaKind.audio ? const Color(0xFF26221C) : c.tints[file.name.length % c.tints.length],
                  child: Icon(icon, size: 36, color: file.kind == MediaKind.audio ? const Color(0xFFFF6B2C) : c.ink.withValues(alpha: 0.6)),
                ),
              if (camShort.isNotEmpty)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFF16130F), width: 2)),
                    child: Text(camShort, style: display(12, Colors.white)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(12, c.ink, weight: FontWeight.w600)),
              Text(formatBytes(file.size), style: body(12, c.muted)),
            ]),
          ),
        ]),
      ),
    );
  }
}
