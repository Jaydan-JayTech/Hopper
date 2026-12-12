part of '../room_screens.dart';

// Step 1: cards (and folders) going in, named Cam A, Cam B, Audio…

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
    return Stack(children: [
      Column(children: [
      const RoomTopBar(middle: _StepChips(active: 0)),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(56, 40, 56, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(cont == null ? 'STEP 1 OF 3 · CARDS' : 'ADDING TO SHOOT ${cont.shootCode}', style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
            const SizedBox(height: 8),
            Text(cont == null ? 'Pop your cards in.' : (toCopy > 0 ? 'Found it. Ready to add.' : 'Put the extra card in.'), style: display(62, c.ink, height: 1)),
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
              if (cont == null) ...[
                const SizedBox(width: 16),
                _EarlierButton(onTap: () => state.startFind(forAdd: true)),
              ],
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
    ]),
      if (state.askSameShoot && !state.cardsReading) const Positioned.fill(top: 64, child: _SameShootQuestion()),
    ]);
  }
}

/// "More for an earlier shoot?" next to the Next button.
class _EarlierButton extends StatelessWidget {
  const _EarlierButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Material(
      color: c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.ink, width: 3)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          height: 80,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(18)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('More for an earlier shoot?', style: body(17, c.ink, weight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('Have your shoot code ready', style: body(13, c.soft)),
          ]),
        ),
      ),
    );
  }
}

/// Asked when a card was copied on this computer earlier today.
/// It never shows the old code, because cards get shared.
class _SameShootQuestion extends StatelessWidget {
  const _SameShootQuestion();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: PopIn(
          child: Container(
            width: 620,
            padding: const EdgeInsets.all(34),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: c.ink, width: 3),
              boxShadow: [BoxShadow(color: c.ink, offset: const Offset(8, 8))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.sd_card_outlined, size: 44, color: c.ink),
              const SizedBox(height: 12),
              Text('Looks like this card was copied earlier today.', style: display(36, c.ink, height: 1.05)),
              const SizedBox(height: 10),
              Text('Is this more footage for the same shoot? You’ll need that shoot’s code.', style: body(18, c.soft, height: 1.45)),
              const SizedBox(height: 26),
              Row(children: [
                Expanded(
                  child: ChunkyButton(label: 'Yes, same shoot', kind: ButtonStyleKind.primary, height: 70, expand: true, onPressed: () => state.answerSameShoot(true)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ChunkyButton(label: 'No, a new shoot', height: 70, expand: true, onPressed: () => state.answerSameShoot(false)),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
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
          if (!card.isManualFolder)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size(0, 28)),
                onPressed: () async {
                  final ok = await askStaffPin(context, state.settings, title: 'Hide ${card.volumeName}? It’s not a card.');
                  if (ok) state.ignoreDrive(card);
                },
                child: Text('Not a card?', style: body(12, c.muted, weight: FontWeight.w600)),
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
