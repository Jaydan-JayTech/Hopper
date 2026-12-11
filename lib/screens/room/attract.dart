part of '../room_screens.dart';

// The room screen shown when nobody is using Hopper.

// ---------- Attract ----------

class AttractScreen extends StatefulWidget {
  const AttractScreen({super.key});
  @override
  State<AttractScreen> createState() => _AttractScreenState();
}

class _AttractScreenState extends State<AttractScreen> {
  Timer? _t;
  int _tip = 0;

  @override
  void initState() {
    super.initState();
    _tip = DateTime.now().minute % roomTips.length;
    _t = Timer.periodic(const Duration(seconds: 10), (_) => setState(() => _tip = (_tip + 1) % roomTips.length));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final st = state.roomStats;
    final (tipTitle, tipText) = roomTips[_tip];
    final edit = state.isEditStation;
    const brands = ['Canon', 'Sony', 'Panasonic', 'Fujifilm', 'Nikon', 'Blackmagic', 'DJI', 'GoPro', 'Zoom', 'RØDE'];

    Widget stat(String label, String value, String sub, {bool hot = false}) => Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: hot ? c.accent : c.panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.ink, width: 2),
            boxShadow: hot ? [BoxShadow(color: c.shadow, offset: const Offset(4, 4))] : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: body(12, hot ? c.onAccent : c.muted, weight: FontWeight.w600)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: display(32, hot ? c.onAccent : c.ink))),
            Text(sub, style: body(13, hot ? c.onAccent : c.soft)),
          ]),
        );

    final recent = st.recent.map((r) {
      final t = DateTime.tryParse('${r['time']}');
      final when = t == null ? '' : '${twoDigits(t.hour)}:${twoDigits(t.minute)}';
      final course = '${r['course'] ?? ''}';
      return '● $when ${course.isEmpty ? '' : '${course.toUpperCase()} · '}${'${r['preset'] ?? ''}'.toUpperCase()} · ${r['safe'] == true ? 'SAFE TO FORMAT' : 'CHECKED'}';
    }).toList();

    Widget bigButton({required IconData icon, required String title, required String sub, required Color bg, required Color fg, required Color shadow, VoidCallback? onTap}) =>
        Material(
          color: bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.ink, width: 3)),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: shadow, offset: const Offset(6, 6))]),
              child: Row(children: [
                Icon(icon, size: 38, color: fg),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: display(24, fg)),
                    Text(sub, style: body(14, fg.withValues(alpha: 0.8))),
                  ]),
                ),
                if (onTap != null) Icon(Icons.arrow_forward, size: 26, color: fg),
              ]),
            ),
          ),
        );

    return Container(
      color: c.bg,
      child: Column(children: [
        const RoomTopBar(),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(48, 38, 48, 30),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // The intro shrinks to fit smaller windows instead of overflowing.
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 660,
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(edit ? 'EDITING TODAY?' : 'GOT FOOTAGE?', style: mono(14, c.accent, weight: FontWeight.w600, letterSpacing: 2)),
                            const SizedBox(height: 10),
                            Text(edit ? 'Get your footage\nonto this computer.' : 'Pop a card\nin. That’s it.', style: display(edit ? 84 : 96, c.ink, height: 0.94)),
                            const SizedBox(height: 20),
                            Text(
                              edit
                                  ? 'Type your shoot code and Hopper copies your footage here, or to your own drive, and checks every file. Ready for Premiere or Resolve.'
                                  : 'Any camera, any recorder. Hopper copies it to the server, checks every file and tells you when your card is safe.',
                              style: body(19, c.soft, height: 1.45),
                            ),
                            const SizedBox(height: 20),
                            if (!edit) Wrap(spacing: 8, runSpacing: 8, children: [
                              for (final b in brands)
                                Container(
                                  height: 30,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line, width: 2)),
                                  child: Center(widthFactor: 1, child: Text(b, style: body(13, c.soft, weight: FontWeight.w600))),
                                ),
                            ]),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(children: [
                    if (edit)
                      Expanded(
                        child: bigButton(
                          icon: Icons.search,
                          title: 'Find my footage',
                          sub: 'Type your shoot code to get started.',
                          bg: c.accent,
                          fg: c.onAccent,
                          shadow: c.ink,
                          onTap: state.startFind,
                        ),
                      ),
                    if (edit) const SizedBox(width: 18),
                    if (edit)
                      Expanded(
                        child: bigButton(
                          icon: Icons.help_outline,
                          title: 'Can’t remember it?',
                          sub: 'Put the card in, or ask a member of staff.',
                          bg: HopperColors.light.bg,
                          fg: HopperColors.light.ink,
                          shadow: const Color(0xFF3D6FD9),
                          onTap: () {
                            state.startFind();
                            state.setFindStep('forgot');
                          },
                        ),
                      ),
                    if (!edit)
                    Expanded(
                      child: bigButton(
                        icon: Icons.sd_card_outlined,
                        title: 'Copy my cards',
                        sub: state.settings.allowAddFolder
                            ? 'Just put them in. Not on a card? Tap to add a folder.'
                            : 'Just put them in. It starts by itself.',
                        bg: c.accent,
                        fg: c.onAccent,
                        shadow: c.ink,
                        onTap: state.settings.allowAddFolder ? () => addFolderFlow(context, state) : null,
                      ),
                    ),
                    if (!edit && state.settings.findFootage) ...[
                      const SizedBox(width: 18),
                      Expanded(
                        child: PopIn(
                          delay: const Duration(milliseconds: 200),
                          child: bigButton(
                            icon: Icons.search,
                            title: 'Find my footage',
                            sub: 'Get it back, or take it to your computer.',
                            bg: HopperColors.light.bg,
                            fg: HopperColors.light.ink,
                            shadow: const Color(0xFF3D6FD9),
                            onTap: state.startFind,
                          ),
                        ),
                      ),
                    ],
                  ]),
                ]),
              ),
              const SizedBox(width: 40),
              SizedBox(
                width: 380,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const RoomClock(),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: stat('THIS TERM', '${st.term}', 'offloads here')),
                    const SizedBox(width: 12),
                    Expanded(child: stat('FILES LOST', '${st.lost}', st.lost == 0 ? 'every file checked' : 'see staff', hot: st.lost == 0)),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: stat('COPIED', formatBytes(st.bytes), 'to the server')),
                    const SizedBox(width: 12),
                    Expanded(child: stat('FASTEST TODAY', st.fastest == null ? '—' : formatDuration(st.fastest!), 'for one shoot')),
                  ]),
                  const SizedBox(height: 14),
                  Flexible(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Container(
                        key: ValueKey(_tip),
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: HopperColors.light.bg,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [BoxShadow(color: c.accent, offset: const Offset(5, 5))],
                        ),
                        child: SingleChildScrollView(
                          physics: const NeverScrollableScrollPhysics(),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('TIP ${_tip + 1} OF ${roomTips.length}', style: mono(11, HopperColors.light.muted, weight: FontWeight.w700, letterSpacing: 1)),
                            const SizedBox(height: 6),
                            Text(tipTitle, style: display(20, HopperColors.light.ink, height: 1.15)),
                            const SizedBox(height: 6),
                            Text(tipText, style: body(13, HopperColors.light.soft, height: 1.45)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text.rich(TextSpan(children: [
                    TextSpan(text: 'No names, no logins. ', style: body(13, c.ink, weight: FontWeight.w700)),
                    TextSpan(text: 'You get a shoot code to find your footage later.', style: body(13, c.soft, height: 1.45)),
                  ])),
                ]),
              ),
            ]),
          ),
        ),
        Container(
          height: 44,
          color: c.accent,
          child: Marquee(
            items: recent.isEmpty ? const ['● READY FOR THE FIRST SHOOT OF THE DAY'] : recent,
            style: mono(13, c.onAccent, weight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }
}
