part of '../find_screens.dart';

// Step 1: typing the shoot code with three boxes (colour, animal, number).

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
              decoration: BoxDecoration(color: c.panel, 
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
              decoration: BoxDecoration(color: c.panel, 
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
        if (state.findForAdd) ...[
          Text('MORE FOR AN EARLIER SHOOT', style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
          const SizedBox(height: 6),
        ],
        FadeSlideIn(child: Text(state.findForAdd ? 'Which shoot is this for?' : 'What’s your shoot code?', style: display(46, c.ink, height: 1))),
        const SizedBox(height: 6),
        Text(
          state.findForAdd
              ? 'Type that shoot’s code. The card goes into the same folder, in its own camera folder.'
              : 'Tap each box, then pick. It’s on your photo, your receipt, or the card.',
          style: body(17, c.soft),
        ),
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
                    child: Row(children: [
                      if (locked > 0) ...[
                        CountdownRing(
                          seconds: locked,
                          total: state.findLockTotalSeconds,
                          color: c.warnInk,
                          track: c.warnInk.withValues(alpha: 0.2),
                          size: 56,
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          locked > 0 ? 'Too many wrong codes. Wait for the ring, or ask a staff member.' : state.findError,
                          style: body(14, c.warnInk, weight: FontWeight.w600),
                        ),
                      ),
                    ]),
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
                    child: Text('No names or logins. 3 wrong codes and it makes you wait. Last $findDays days only.',
                        style: body(12, c.muted, height: 1.4)),
                  ),
                  const SizedBox(width: 10),
                  ChunkyButton(label: state.findForAdd ? 'Back, it’s a new shoot' : 'Back', kind: ButtonStyleKind.quiet, height: 44, onPressed: state.endFind),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
