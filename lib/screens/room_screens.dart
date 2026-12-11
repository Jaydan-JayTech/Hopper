import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../app_state.dart';
import '../models.dart';
import '../services/room.dart';
import '../services/system.dart';
import '../services/updater.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'find_screens.dart';
import 'folder_picker.dart';
import 'settings_dialog.dart';
import 'staff_pin.dart';

// =====================================================================
// Shared bits
// =====================================================================

/// Staff button: PIN, then a small menu.
Future<void> openStaffMenu(BuildContext context, AppState state) async {
  if (!await askStaffPin(context, state.settings)) return;
  if (!context.mounted) return;
  final c = HopperColors.of(context);
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text('Staff', style: display(24, c.ink)),
      children: [
        if (state.settings.staffPinHash.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('No staff PIN yet. Set one in Settings so students can’t get in here.',
                style: body(13, c.danger, weight: FontWeight.w600)),
          ),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'dashboard'), child: Text('Staff dashboard', style: body(16, c.ink, weight: FontWeight.w600))),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'classic'), child: Text('Pro offload screen', style: body(16, c.ink, weight: FontWeight.w600))),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'settings'), child: Text('Settings', style: body(16, c.ink, weight: FontWeight.w600))),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: body(16, c.muted))),
      ],
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'dashboard':
      state.unlockStaff(dashboard: true);
    case 'classic':
      state.unlockStaff();
    case 'settings':
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SettingsDialog(settings: state.settings, updater: state.updater, ffmpeg: state.ffmpeg),
      );
      state.onSettingsChanged();
  }
}

class RoomTopBar extends StatefulWidget {
  const RoomTopBar({super.key, this.middle});
  final Widget? middle;
  @override
  State<RoomTopBar> createState() => _RoomTopBarState();
}

class _RoomTopBarState extends State<RoomTopBar> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));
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
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: BoxDecoration(color: c.bg, border: Border(bottom: BorderSide(color: c.ink, width: 2))),
      child: Row(children: [
        const LogoMark(),
        const SizedBox(width: 10),
        Text('Hopper', style: display(22, c.ink)),
        const SizedBox(width: 12),
        Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(999)),
          child: Center(widthFactor: 1, child: Text('TRIAL', style: body(12, c.onAccent, weight: FontWeight.w700))),
        ),
        Container(width: 2, height: 22, margin: const EdgeInsets.symmetric(horizontal: 14), color: c.line),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(state.settings.roomName.toUpperCase(),
              overflow: TextOverflow.ellipsis, style: mono(14, c.ink, weight: FontWeight.w600, letterSpacing: 1)),
        ),
        if (widget.middle != null) ...[const SizedBox(width: 24), widget.middle!],
        const Spacer(),
        if (state.showWhatsNewNote) ...[
          InkWell(
            onTap: () => SystemTools.openFile(state.releasePageUrl),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line, width: 2)),
              child: Center(widthFactor: 1, child: Text('Updated to $appVersion · What’s new', style: body(13, c.soft, weight: FontWeight.w600))),
            ),
          ),
          const SizedBox(width: 12),
        ],
        ChunkyButton(label: 'Staff', height: 38, kind: ButtonStyleKind.quiet, onPressed: () => openStaffMenu(context, state)),
      ]),
    );
  }
}

/// The big clock card on the room screen, with when the room is free.
class RoomClock extends StatefulWidget {
  const RoomClock({super.key});
  @override
  State<RoomClock> createState() => _RoomClockState();
}

class _RoomClockState extends State<RoomClock> {
  Timer? _t;
  static const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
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
    final now = DateTime.now();
    final (free, text) = roomAvailability(state.settings.bookings, now);
    final next = nextBookingLabel(state.settings.bookings, now);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line, width: 2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text.rich(TextSpan(style: display(68, c.ink, height: 1), children: [
            TextSpan(text: twoDigits(now.hour)),
            TextSpan(text: ':', style: TextStyle(color: now.second.isEven ? c.ink : c.ink.withValues(alpha: 0.25))),
            TextSpan(text: twoDigits(now.minute)),
          ])),
          const Spacer(),
          Text('${_days[now.weekday - 1]}\n${now.day} ${_months[now.month - 1]}', textAlign: TextAlign.right, style: body(14, c.soft, height: 1.35)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: free ? c.success : c.accent, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Flexible(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: text, style: body(15, c.ink, weight: FontWeight.w600)),
                if (next != null) TextSpan(text: ' · then $next', style: body(15, c.soft)),
              ]),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ]),
      ]),
    );
  }
}

class _StepChips extends StatelessWidget {
  const _StepChips({required this.active});
  final int active;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    const labels = ['Cards', 'What you filmed', 'Copy + check'];
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 3; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: i < active ? c.successSoft : (i == active ? c.ink : Colors.transparent),
            borderRadius: BorderRadius.circular(999),
            border: i > active ? Border.all(color: c.line, width: 2) : null,
          ),
          child: Text(i < active ? '✓ ${labels[i]}' : '${i + 1} ${labels[i]}',
              style: body(14, i < active ? c.successInk : (i == active ? c.inkOnInk : c.soft), weight: FontWeight.w600)),
        ),
      ],
    ]);
  }
}

// =====================================================================
// Room flow
// =====================================================================

class RoomFlow extends StatelessWidget {
  const RoomFlow({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.finding) return const FindFlow();
    if (!state.roomHasCards && state.continuing == null) {
      return Theme(data: buildTheme(Brightness.dark), child: const AttractScreen());
    }
    return state.roomStep == RoomStep.cards ? const CardsStep() : const WhatStep();
  }
}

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
                      alignment: Alignment.topLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: 660,
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('GOT FOOTAGE?', style: mono(14, c.accent, weight: FontWeight.w600, letterSpacing: 2)),
                            const SizedBox(height: 10),
                            Text('Pop a card\nin. That’s it.', style: display(96, c.ink, height: 0.94)),
                            const SizedBox(height: 20),
                            Text(
                              'Any camera, any recorder. Hopper copies it to the server, checks every file and tells you when your card is safe.',
                              style: body(19, c.soft, height: 1.45),
                            ),
                            const SizedBox(height: 20),
                            Wrap(spacing: 8, runSpacing: 8, children: [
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
                    if (state.settings.findFootage) ...[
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
          height: 40,
          color: c.accent,
          padding: const EdgeInsets.symmetric(horizontal: 32),
          alignment: Alignment.centerLeft,
          child: Text(
            recent.isEmpty ? '● READY FOR THE FIRST SHOOT OF THE DAY' : recent.join('     '),
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: mono(13, c.onAccent, weight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }
}

// ---------- Step 1: cards ----------

class CardsStep extends StatelessWidget {
  const CardsStep({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final cont = state.continuing;
    final shown = state.cards.where((x) => x.scanning || x.files.isNotEmpty).toList();
    final empty = state.cards.where((x) => !x.scanning && x.files.isEmpty).toList();
    final toCopy = state.roomCardsToCopy.length;
    return Column(children: [
      const RoomTopBar(middle: _StepChips(active: 0)),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(56, 40, 56, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(cont == null ? 'STEP 1 OF 3 · CARDS' : 'ADDING TO SHOOT ${cont.shootCode}', style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
            const SizedBox(height: 8),
            Text(cont == null ? 'Pop your cards in.' : 'Put the extra card in.', style: display(62, c.ink, height: 1)),
            const SizedBox(height: 12),
            Text(
              cont == null
                  ? 'Hopper names each camera for you (Cam A, Cam B…, Audio). Tap a name to change it.'
                  : 'It goes in the same folder with the same code: ${cont.projectName.replaceAll(RegExp(r'[\\/]'), ' / ')}',
              style: body(18, c.soft),
            ),
            const SizedBox(height: 26),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 300,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  mainAxisExtent: 270,
                ),
                itemCount: shown.length + 1,
                itemBuilder: (context, i) => i < shown.length
                    ? PopIn(key: ValueKey(shown[i].path), delay: Duration(milliseconds: 60 * i), child: _CardSlot(card: shown[i]))
                    : const _EmptySlot(),
              ),
            ),
            if (empty.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Nothing to copy on: ${empty.map((e) => e.volumeName).join(', ')}', style: body(14, c.muted)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              ChunkyButton(
                label: cont == null ? 'Next: what did you film?' : 'Copy into ${cont.shootCode}',
                icon: Icons.arrow_forward,
                trailingIcon: true,
                kind: ButtonStyleKind.primary,
                height: 80,
                fontSize: 26,
                onPressed: toCopy > 0 && !state.cardsReading ? state.roomNext : null,
              ),
              const SizedBox(width: 22),
              Expanded(
                child: Text(
                  state.cardsReading
                      ? 'Reading the cards…'
                      : toCopy == 0
                          ? (cont == null ? 'No photos, video or audio found yet.' : 'Waiting for the extra card…')
                          : '$toCopy card${toCopy == 1 ? '' : 's'} ready · ${state.roomFiles} files · ${formatBytes(state.roomBytes)}',
                  style: body(16, c.soft),
                ),
              ),
              if (cont != null) ChunkyButton(label: 'Cancel', height: 52, onPressed: state.roomDone),
            ]),
          ]),
        ),
      ),
    ]);
  }
}

const _nameChoices = ['Cam A', 'Cam B', 'Cam C', 'Cam D', 'Wide', 'Host', 'Guest', 'B-roll', 'Gimbal', 'Drone', 'Audio'];

Future<void> _renameDialog(BuildContext context, AppState state, SourceCard card) async {
  final ctl = TextEditingController();
  final c = HopperColors.of(context);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Name this card', style: display(22, c.ink)),
      content: TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Slider, Close-up')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Save')),
      ],
    ),
  );
  ctl.dispose();
  if (name != null && name.trim().isNotEmpty) state.renameCard(card, name.trim());
}

class _CardSlot extends StatelessWidget {
  const _CardSlot({required this.card});
  final SourceCard card;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final audioOnly = card.isAudioOnly;
    final v = card.countOf(MediaKind.video);
    final ph = card.countOf(MediaKind.raw) + card.countOf(MediaKind.jpeg);
    final a = card.countOf(MediaKind.audio);
    final takes = card.files.where((f) => f.kind == MediaKind.audio).map((f) => p.dirname(f.relativePath)).toSet().length;
    final parts = [if (v > 0) '$v clips', if (ph > 0) '$ph photos', if (a > 0) (audioOnly && takes > 1 ? '$takes takes' : '$a audio')];
    final done = state.alreadyInShoot(card);
    final color = Color(state.colorFor(card));
    final (badge, badgeBg, badgeFg) = card.scanning
        ? ('Reading…', c.bg, c.muted)
        : done
            ? ('Already copied', c.bg, c.muted)
            : card.safeToFormat && card.hopperCode != null
                ? ('Copied as ${card.hopperCode}', c.successSoft, c.successInk)
                : card.remembered
                ? ('Remembered', c.successSoft, c.successInk)
                : ('New card', c.warnBg, c.warnInk);
    return Opacity(
      opacity: done ? 0.5 : 1,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.ink, width: 2),
          boxShadow: card.scanning || done ? null : [BoxShadow(color: color, offset: const Offset(4, 4))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (card.label.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: 'Change the name',
                onSelected: (v) {
                  if (v == '…') {
                    _renameDialog(context, state, card);
                  } else {
                    state.renameCard(card, v);
                  }
                },
                itemBuilder: (_) => [
                  for (final n in _nameChoices) PopupMenuItem(value: n, child: Text(n)),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: '…', child: Text('Type a name…')),
                ],
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9), border: Border.all(color: c.ink, width: 2)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(card.label, style: display(16, Colors.white)),
                    const SizedBox(width: 4),
                    const Icon(Icons.arrow_drop_down, size: 18, color: Colors.white),
                  ]),
                ),
              ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(999)),
              child: Text(badge, style: body(12, badgeFg, weight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 12),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: c.tints[card.volumeName.length % c.tints.length],
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.ink, width: 2),
              ),
              child: Icon(audioOnly ? Icons.graphic_eq : Icons.videocam_outlined, size: 38, color: c.ink.withValues(alpha: 0.7)),
            ),
          ),
          const SizedBox(height: 10),
          Text(card.model.isEmpty ? card.brand : card.model, overflow: TextOverflow.ellipsis, style: display(19, c.ink)),
          Text(
            card.scanning
                ? 'Reading ${card.volumeName}…'
                : '${card.isManualFolder ? 'Folder ' : ''}${card.volumeName} · ${parts.join(' · ')} · ${formatBytes(card.mediaBytes)}',
            overflow: TextOverflow.ellipsis,
            style: body(13, c.muted),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 32,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: c.ink,
                side: BorderSide(color: c.line, width: 2),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () async {
                if (card.isManualFolder) {
                  state.removeManual(card);
                  return;
                }
                final err = await state.ejectCard(card);
                if (err != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                }
              },
              icon: Icon(card.isManualFolder ? Icons.close : Icons.eject, size: 16),
              label: Text(card.isManualFolder ? 'Remove (nothing is deleted)' : 'Eject', style: body(13, c.ink, weight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Room screens: let a student add a folder from a plugged-in drive.
Future<void> addFolderFlow(BuildContext context, AppState state) async {
  final path = await pickFolderFromDrives(context, state);
  if (path == null || !context.mounted) return;
  if (state.cards.any((c) => c.path == path)) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That one’s already in the list.')));
    return;
  }
  await state.addFolderAsCard(path);
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot();
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final canAdd = state.settings.allowAddFolder;
    final inner = Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(canAdd ? Icons.create_new_folder_outlined : Icons.add, size: 36, color: canAdd ? c.ink : c.muted),
      const SizedBox(height: 8),
      Text(canAdd ? 'Add a folder' : 'Add another card', style: canAdd ? display(20, c.ink) : body(15, c.muted, weight: FontWeight.w600)),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Text(
          canAdd ? 'From a USB stick, drive or phone. Or just put another card in.' : 'any time',
          textAlign: TextAlign.center,
          style: body(13, c.muted),
        ),
      ),
    ]);
    if (!canAdd) {
      return Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line, width: 2)),
        alignment: Alignment.center,
        child: inner,
      );
    }
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.ink, width: 2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => addFolderFlow(context, state),
        child: Center(child: inner),
      ),
    );
  }
}

// ---------- Step 2: what + whose ----------

class WhatStep extends StatefulWidget {
  const WhatStep({super.key});
  @override
  State<WhatStep> createState() => _WhatStepState();
}

class _WhatStepState extends State<WhatStep> {
  TextEditingController? _title;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _title ??= TextEditingController(text: AppScope.of(context).shootTitle);
  }

  @override
  void dispose() {
    _title?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final blocker = state.roomBlocker;

    return Column(children: [
      const RoomTopBar(middle: _StepChips(active: 1)),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(40, 30, 40, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 5,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Who’s it for?', style: display(36, c.ink)),
                  const SizedBox(height: 14),
                  Segmented<String>(
                    options: const [('course', 'Course'), ('project', 'Apprenticeship project'), ('none', 'Skip')],
                    value: state.audience,
                    onChanged: state.setAudience,
                    pill: false,
                    height: 46,
                    expand: true,
                  ),
                  const SizedBox(height: 14),
                  AnimatedSwitcher(
                    duration: Motion.d(context, 260),
                    transitionBuilder: Motion.screenTransition,
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topLeft,
                      children: [...previous, if (current != null) current],
                    ),
                    child: switch (state.audience) {
                      'course' => Wrap(key: const ValueKey('course'), spacing: 8, runSpacing: 8, children: [
                          for (final course in state.settings.courses)
                            _Chip(label: course, selected: state.course == course, onTap: () => state.setCourse(course)),
                        ]),
                      'project' => Column(key: const ValueKey('project'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text('Every shoot for a project goes in the same place.', style: body(14, c.soft)),
                          const SizedBox(height: 10),
                          for (final pj in state.settings.projects) _ProjectTile(name: pj),
                          _NewProject(onCreate: state.addProject),
                          if (state.project.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text('How should “${state.project}” be laid out?', style: body(14, c.muted, weight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              for (final e in layoutNames.entries)
                                Tooltip(
                                  message: layoutDescriptions[e.key] ?? '',
                                  child: _Chip(label: e.value, selected: state.shootLayout == e.key, onTap: () => state.setProjectLayout(e.key)),
                                ),
                            ]),
                            const SizedBox(height: 6),
                            Text(layoutDescriptions[state.shootLayout] ?? '', style: body(13, c.soft)),
                          ],
                        ]),
                      _ => Text('No course or project: the shoot goes in the preset’s folder.',
                          key: const ValueKey('none'), style: body(14, c.soft)),
                    },
                  ),
                  const SizedBox(height: 16),
                  HopperTextField(controller: _title!, label: 'Project title (optional)', hint: 'e.g. Lunch Break', onChanged: state.setShootTitle),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
                    decoration: BoxDecoration(color: HopperColors.dark.bg, borderRadius: BorderRadius.circular(16)),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('YOUR SHOOT CODE', style: mono(12, HopperColors.dark.muted, weight: FontWeight.w600, letterSpacing: 1)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(state.shootCode, style: display(40, HopperColors.dark.accent)),
                          ),
                          Text('Take a photo of this. It’s how you (and staff) find your footage.',
                              style: body(13, HopperColors.dark.soft)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      TextButton(
                        onPressed: state.newCode,
                        child: Text('New code', style: body(14, HopperColors.dark.ink, weight: FontWeight.w600)),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line, width: 2)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.shield_outlined, size: 20, color: c.ink),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: 'No names needed. ', style: body(13, c.ink, weight: FontWeight.w700)),
                          TextSpan(text: 'Please don’t put anyone’s name in the title. Hopper doesn’t save who you are.', style: body(13, c.soft, height: 1.4)),
                        ])),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 20),
                ]),
              ),
            ),
            const SizedBox(width: 32),
            Expanded(
              flex: 6,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('What did you film?', style: display(36, c.ink)),
                  const SizedBox(height: 14),
                  LayoutBuilder(builder: (context, box) {
                    final w = (box.maxWidth - 14) / 2;
                    return Wrap(spacing: 14, runSpacing: 14, children: [
                      for (final pr in state.enabledPresets)
                        SizedBox(width: w, child: _PresetTile(preset: pr, selected: state.preset == pr, onTap: () => state.setPreset(pr))),
                    ]);
                  }),
                ]),
              ),
            ),
          ]),
        ),
      ),
      Container(
        margin: const EdgeInsets.fromLTRB(40, 16, 40, 24),
        padding: const EdgeInsets.fromLTRB(22, 12, 12, 12),
        decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.ink, width: 2)),
        child: Row(children: [
          ChunkyButton(label: 'Back', height: 56, onPressed: state.roomBack),
          const SizedBox(width: 18),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              const MonoLabel('Your footage will go to'),
              const SizedBox(height: 4),
              Text(
                blocker ?? '${state.settings.roomName} drive / ${state.shootRelative.replaceAll(RegExp(r'[\\/]'), ' / ')}',
                overflow: TextOverflow.ellipsis,
                style: mono(14, blocker == null ? c.ink : c.danger, weight: FontWeight.w500),
              ),
            ]),
          ),
          const SizedBox(width: 18),
          ChunkyButton(
            label: 'Copy + check',
            icon: Icons.arrow_forward,
            trailingIcon: true,
            kind: ButtonStyleKind.primary,
            height: 60,
            fontSize: 22,
            onPressed: blocker == null ? state.startRoomOffload : null,
          ),
        ]),
      ),
    ]);
  }
}

class _ProjectTile extends StatelessWidget {
  const _ProjectTile({required this.name});
  final String name;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final on = state.project == name;
    final (count, newest) = state.projectInfo(name);
    final meta = count == 0
        ? 'No shoots yet'
        : '$count shoot${count == 1 ? '' : 's'}${newest == null ? '' : ' · last one ${twoDigits(newest.day)}/${twoDigits(newest.month)}'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? c.ink : c.line, width: 2)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => state.setProject(name),
          child: AnimatedContainer(
            duration: Motion.d(context, 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.panel, 
              borderRadius: BorderRadius.circular(14),
              boxShadow: on ? [BoxShadow(color: c.accent, offset: const Offset(4, 4))] : const [],
            ),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.tints[name.length % c.tints.length], borderRadius: BorderRadius.circular(10), border: Border.all(color: c.ink, width: 2)),
                child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: display(18, c.ink)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, overflow: TextOverflow.ellipsis, style: display(18, c.ink)),
                  Text(meta, style: body(13, c.muted)),
                ]),
              ),
              if (on) Icon(Icons.check_circle, color: c.ink),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NewProject extends StatefulWidget {
  const _NewProject({required this.onCreate});
  final ValueChanged<String> onCreate;
  @override
  State<_NewProject> createState() => _NewProjectState();
}

class _NewProjectState extends State<_NewProject> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line, width: 2)),
      child: Row(children: [
        Text('+', style: display(22, c.muted)),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _c,
            style: body(15, c.ink, weight: FontWeight.w500),
            decoration: InputDecoration(border: InputBorder.none, hintText: 'New project, e.g. Riverside Café advert', hintStyle: body(15, c.muted)),
            onSubmitted: (v) {
              widget.onCreate(v);
              _c.clear();
            },
          ),
        ),
        ChunkyButton(
          label: 'Start project',
          height: 40,
          kind: ButtonStyleKind.dark,
          onPressed: () {
            widget.onCreate(_c.text);
            _c.clear();
          },
        ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Material(
      color: selected ? c.ink : c.panel,
      shape: StadiumBorder(side: BorderSide(color: selected ? c.ink : c.line, width: 2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Center(widthFactor: 1, child: Text(label, style: body(14, selected ? c.inkOnInk : c.ink, weight: FontWeight.w600))),
        ),
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({required this.preset, required this.selected, required this.onTap});
  final Preset preset;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Material(
      color: c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? c.ink : c.line, width: 2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 104),
          decoration: selected
              ? BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), boxShadow: [BoxShadow(color: c.shadow, offset: const Offset(4, 4))])
              : null,
          padding: const EdgeInsets.all(16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: selected ? c.accent : c.bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.ink, width: 2),
              ),
              child: Icon(preset.icon, color: c.ink),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(preset.label, style: display(20, c.ink)),
                const SizedBox(height: 3),
                Text(preset.description, style: body(13, c.soft, height: 1.35)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------- Step 3 result: health check ----------

class RoomReportScreen extends StatefulWidget {
  const RoomReportScreen({super.key});
  @override
  State<RoomReportScreen> createState() => _RoomReportScreenState();
}

class _RoomReportScreenState extends State<RoomReportScreen> {
  Timer? _idle;
  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = AppScope.of(context);
    // If students walk away, go back to the room screen after 5 minutes.
    _idle ??= Timer(const Duration(minutes: 5), () {
      if (mounted) _state?.roomDone();
    });
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final r = state.result;
    final c = HopperColors.of(context);
    if (r == null) return const SizedBox.shrink();
    final safe = r.safeToFormat;
    final headline = r.cancelled
        ? 'Stopped early.'
        : r.failed > 0
            ? 'Something went wrong.'
            : safe
                ? 'Your footage is safe.'
                : 'Copied.';
    final sub = r.cancelled
        ? 'Not everything was copied. Keep your cards and ask a member of staff.'
        : r.failed > 0
            ? 'Some files didn’t copy properly. Don’t format your cards. Please tell a member of staff.'
            : 'Everything is on ${r.destinations.length} ${r.destinations.length == 1 ? 'drive' : 'drives'}${r.verified ? ' and checked' : ''}. Hopper also had a quick look and listen:';
    final stillIn = r.cards.where((x) => state.cards.contains(x) && !x.isManualFolder).length;

    return Column(children: [
      RoomTopBar(
        middle: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: safe ? c.successSoft : c.warnBg, borderRadius: BorderRadius.circular(999)),
          child: Text(safe ? '✓ Copied + checked in ${formatDuration(r.took)}' : 'Finished with problems',
              style: body(14, safe ? c.successInk : c.warnInk, weight: FontWeight.w600)),
        ),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(44, 36, 44, 36),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(36, 32, 36, 28),
                decoration: BoxDecoration(
                  color: c.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.ink, width: 2),
                  boxShadow: [BoxShadow(color: c.shadow, offset: const Offset(6, 6))],
                ),
                child: Stack(children: [
                  SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const MonoLabel('Health check'),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(right: 190),
                        child: Text(headline, style: display(46, c.ink, height: 1.05)),
                      ),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.only(right: 190),
                        child: Text(sub, style: body(16, c.soft, height: 1.45)),
                      ),
                      const SizedBox(height: 18),
                      if (!r.healthDone)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Row(children: [
                            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: c.accent)),
                            const SizedBox(width: 14),
                            Text('Looking and listening…', style: body(15, c.soft, weight: FontWeight.w600)),
                          ]),
                        )
                      else
                        for (var i = 0; i < r.health.length; i++)
                          FadeSlideIn(delay: Duration(milliseconds: 120 * i), child: _HealthRow(item: r.health[i])),
                    ]),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: StampIn(
                      child: Transform.rotate(
                      angle: -0.14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: safe ? c.success : c.danger, width: 4),
                        ),
                        child: Text(safe ? 'SAFE TO\nFORMAT' : 'DON’T\nFORMAT',
                            textAlign: TextAlign.center, style: display(24, safe ? c.success : c.danger, height: 1.05)),
                      ),
                    ),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 36),
            SizedBox(
              width: 380,
              child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const MonoLabel('Find it later'),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: HopperColors.dark.bg, borderRadius: BorderRadius.circular(16)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('YOUR SHOOT CODE', style: mono(12, HopperColors.dark.muted, weight: FontWeight.w600, letterSpacing: 1)),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(r.shootCode ?? '', style: display(36, HopperColors.dark.accent))),
                    const SizedBox(height: 4),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: HopperColors.dark.accent, borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.photo_camera, size: 18, color: Color(0xFF16130F)),
                        const SizedBox(width: 8),
                        Text('Take a photo of this now', style: body(14, const Color(0xFF16130F), weight: FontWeight.w700)),
                      ]),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'To get it back: tap Find my footage on a room computer.'
                      '${state.settings.writeCodeFile ? ' It’s also saved on your card as HOPPER-CODE.txt.' : ''}',
                      style: body(13, HopperColors.dark.soft, height: 1.4),
                    ),
                  ]),
                ),
                const SizedBox(height: 14),
                if (stillIn > 0)
                  ChunkyButton(
                    label: 'Eject ${stillIn == 1 ? 'the card' : 'all $stillIn cards'}',
                    icon: Icons.eject_outlined,
                    kind: ButtonStyleKind.primary,
                    height: 64,
                    fontSize: 20,
                    expand: true,
                    onPressed: () async {
                      final problems = await state.ejectShootCards();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(problems.isEmpty ? 'Cards ejected. You can take them out now.' : problems.join('\n')),
                        ));
                      }
                    },
                  ),
                if (stillIn > 0) const SizedBox(height: 12),
                ChunkyButton(
                  label: 'Add another card to this shoot',
                  icon: Icons.add_card_outlined,
                  height: 52,
                  expand: true,
                  onPressed: state.addMoreToShoot,
                ),
                const SizedBox(height: 12),
                ChunkyButton(
                  label: 'Open the folder',
                  icon: Icons.folder_open_outlined,
                  height: 52,
                  expand: true,
                  onPressed: () => SystemTools.openFolder(r.destinations.first),
                ),
                const SizedBox(height: 12),
                ChunkyButton(
                  label: 'Receipt (PDF)',
                  icon: Icons.receipt_long_outlined,
                  height: 52,
                  expand: true,
                  onPressed: r.pdfPath == null ? null : () => SystemTools.openFile(r.pdfPath!),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.ink, width: 2)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(r.feedbackEasy == null ? 'Was Hopper easy to use?' : 'Thanks for telling us!', style: display(20, c.ink)),
                    const SizedBox(height: 4),
                    Text('Anonymous. It helps us decide if the college keeps it.', style: body(13, c.muted)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: ChunkyButton(
                          label: '👍  Easy',
                          height: 48,
                          expand: true,
                          kind: r.feedbackEasy == true ? ButtonStyleKind.dark : ButtonStyleKind.secondary,
                          onPressed: () => state.setFeedback(true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ChunkyButton(
                          label: '👎  Confusing',
                          height: 48,
                          expand: true,
                          kind: r.feedbackEasy == false ? ButtonStyleKind.dark : ButtonStyleKind.secondary,
                          onPressed: () => state.setFeedback(false),
                        ),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(height: 12),
                ChunkyButton(label: 'Done', height: 52, kind: ButtonStyleKind.dark, expand: true, onPressed: state.roomDone),
                const SizedBox(height: 6),
                Text('Hopper $appVersion', textAlign: TextAlign.center, style: mono(11, c.muted)),
              ]),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({required this.item});
  final HealthItem item;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.lineSoft))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: item.ok ? c.success : const Color(0xFFFFC94D), borderRadius: BorderRadius.circular(8)),
          child: Text(item.ok ? '✓' : '!', style: body(14, item.ok ? c.panel : const Color(0xFF16130F), weight: FontWeight.w700)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.title, style: body(15, c.ink, weight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(item.detail, style: body(13, c.muted, height: 1.35)),
          ]),
        ),
      ]),
    );
  }
}
