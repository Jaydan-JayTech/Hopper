part of '../room_screens.dart';

// Pro design, step 1: the cards, with a details panel for the selected card.

class ProCardsStep extends StatelessWidget {
  const ProCardsStep({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final cont = state.continuing;
    final shown =
        state.cards.where((x) => x.scanning || x.files.isNotEmpty).toList();
    final empty =
        state.cards.where((x) => !x.scanning && x.files.isEmpty).toList();
    final toCopy = state.roomCardsToCopy.length;
    final reading = state.cardsReading;
    final selected = shown.contains(state.selected)
        ? state.selected
        : (shown.isEmpty ? null : shown.first);
    final readingCount = shown.where((x) => x.scanning).length;

    final String status;
    if (reading) {
      status =
          'Waiting for $readingCount card${readingCount == 1 ? '' : 's'} to finish reading';
    } else if (toCopy == 0) {
      status = cont == null
          ? 'No photos, video or audio found yet.'
          : 'Waiting for the extra card…';
    } else {
      status =
          '$toCopy card${toCopy == 1 ? '' : 's'} ready · ${state.roomFiles} files · ${formatBytes(state.roomBytes)}';
    }

    return Stack(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(30, 26, 30, 22),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      cont == null
                          ? 'Step 1 of 3'
                          : 'Adding to shoot ${cont.shootCode}',
                      style: body(13, c.muted, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                      cont == null
                          ? 'Your cards'
                          : (toCopy > 0
                              ? 'Found it. Ready to add.'
                              : 'Put the extra card in'),
                      style: display(34, c.ink)),
                  const SizedBox(height: 4),
                  Text(
                    cont == null
                        ? shown.isEmpty
                            ? 'Put in every card from this shoot. Hopper names each camera for you.'
                            : 'Hopper found ${shown.length} card${shown.length == 1 ? '' : 's'}${readingCount > 0 ? ' and $readingCount ${readingCount == 1 ? 'is' : 'are'} still reading' : ''}. Tap a card to see its details.'
                        : 'It goes in the same folder with the same code: ${cont.projectName.replaceAll(RegExp(r'[\\/]'), ' / ')}',
                    style: body(14, c.soft),
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 420,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        mainAxisExtent: 214,
                      ),
                      itemCount: shown.length + 1,
                      itemBuilder: (context, i) => i < shown.length
                          ? PopIn(
                              key: ValueKey(shown[i].path),
                              delay: Duration(milliseconds: 50 * i),
                              child: _ProCardTile(
                                  card: shown[i],
                                  selected: shown[i] == selected),
                            )
                          : const _ProAddTile(),
                    ),
                  ),
                  if (empty.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                        'Nothing to copy on: ${empty.map((e) => e.volumeName).join(', ')}',
                        style: body(13, c.muted)),
                  ],
                  const SizedBox(height: 14),
                  const SpaceNote(),
                  Container(
                    padding: const EdgeInsets.only(top: 14),
                    decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: c.line))),
                    child: Row(children: [
                      ChunkyButton(
                        label: cont == null
                            ? 'Continue'
                            : 'Copy into ${cont.shootCode}',
                        kind: ButtonStyleKind.primary,
                        height: 48,
                        onPressed:
                            toCopy > 0 && !reading ? state.roomNext : null,
                      ),
                      if (cont == null && state.settings.findFootage) ...[
                        const SizedBox(width: 10),
                        ChunkyButton(
                            label: 'More for an earlier shoot',
                            onPressed: () => state.startFind(forAdd: true)),
                      ],
                      if (cont != null) ...[
                        const SizedBox(width: 10),
                        ChunkyButton(
                            label: 'Cancel',
                            kind: ButtonStyleKind.quiet,
                            onPressed: state.roomDone),
                      ],
                      const SizedBox(width: 16),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(status,
                              textAlign: TextAlign.right,
                              style: body(13, reading ? c.warnInk : c.soft,
                                  weight: FontWeight.w600)),
                        ),
                      ),
                    ]),
                  ),
                ]),
          ),
        ),
        _ProCardDetails(card: selected),
      ]),
      if (state.askSameShoot && !reading)
        const Positioned.fill(child: _SameShootQuestion()),
    ]);
  }
}

/// Up to three frames from the card's footage (or tints while there are none).
class _ProThumbs extends StatefulWidget {
  const _ProThumbs({required this.card});
  final SourceCard card;
  @override
  State<_ProThumbs> createState() => _ProThumbsState();
}

class _ProThumbsState extends State<_ProThumbs> {
  static final Map<String, List<String?>> _cache = {};
  List<String?> _paths = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_ProThumbs old) {
    super.didUpdateWidget(old);
    if (old.card.files.length != widget.card.files.length) _load();
  }

  Future<void> _load() async {
    final card = widget.card;
    if (card.scanning) return;
    final pics = card.files
        .where((f) => f.kind == MediaKind.video || f.kind == MediaKind.jpeg)
        .toList();
    if (pics.isEmpty) return;
    final key = '${card.path}|${pics.length}';
    final cached = _cache[key];
    if (cached != null) {
      setState(() => _paths = cached);
      return;
    }
    final picks =
        <MediaFile>{pics.first, pics[pics.length ~/ 2], pics.last}.toList();
    final out = <String?>[];
    for (final f in picks) {
      String? t;
      try {
        t = await MediaInfo.thumbnailFor(f.path);
      } catch (_) {}
      out.add(t);
    }
    _cache[key] = out;
    if (mounted) setState(() => _paths = out);
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final card = widget.card;
    return ExcludeSemantics(
      child: Row(children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Container(
                color: card.scanning
                    ? c.lineSoft
                    : c.tints[(card.volumeName.length + i) % c.tints.length],
                child: i < _paths.length && _paths[i] != null
                    ? Image.file(File(_paths[i]!),
                        fit: BoxFit.cover,
                        cacheWidth: 360,
                        errorBuilder: (context, error, stack) => const SizedBox())
                    : card.scanning
                        ? null
                        : Center(
                            child: Icon(
                                card.isAudioOnly
                                    ? Icons.graphic_eq
                                    : Icons.videocam_outlined,
                                size: 20,
                                color: c.soft)),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class _ProCardTile extends StatelessWidget {
  const _ProCardTile({required this.card, required this.selected});
  final SourceCard card;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final done = state.alreadyInShoot(card);
    final v = card.countOf(MediaKind.video);
    final ph = card.countOf(MediaKind.raw) + card.countOf(MediaKind.jpeg);
    final a = card.countOf(MediaKind.audio);
    final parts = [
      if (v > 0) '$v clips',
      if (ph > 0) '$ph photos',
      if (a > 0) '$a audio',
      formatBytes(card.mediaBytes)
    ];
    // Every state has an icon and a word, never colour alone.
    final (IconData icon, String word, Color col) = card.scanning
        ? (Icons.hourglass_top, 'Reading…', c.warnInk)
        : done
            ? (Icons.check, 'Already copied', c.muted)
            : card.safeToFormat && card.hopperCode != null
                ? (Icons.check_circle, 'Copied before', c.soft)
                : (Icons.fiber_new, 'New', c.success);

    return Opacity(
      opacity: done ? 0.55 : 1,
      child: Semantics(
        button: true,
        selected: selected,
        label:
            '${card.label.isEmpty ? '' : '${card.label}, '}${card.model.isEmpty ? card.brand : card.model}, $word, ${parts.join(', ')}',
        child: Material(
          color: c.panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: selected
                ? BorderSide(color: c.accent, width: 2)
                : BorderSide(color: c.line),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => state.selectCard(card),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _ProThumbs(card: card)),
                    const SizedBox(height: 12),
                    Row(children: [
                      if (card.label.isNotEmpty) ...[
                        _ProNameChip(card: card),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                            card.scanning
                                ? card.volumeName
                                : (card.model.isEmpty
                                    ? card.brand
                                    : card.model),
                            overflow: TextOverflow.ellipsis,
                            style: body(15, c.ink, weight: FontWeight.w600)),
                      ),
                      Icon(icon, size: 14, color: col),
                      const SizedBox(width: 4),
                      Text(word, style: body(12, col, weight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      card.scanning
                          ? 'Reading ${card.volumeName}…'
                          : '${card.isManualFolder ? 'Folder · ' : ''}${parts.join(' · ')}',
                      overflow: TextOverflow.ellipsis,
                      style: body(13, c.soft),
                    ),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Cam A ▾": tap to rename the camera.
class _ProNameChip extends StatelessWidget {
  const _ProNameChip({required this.card});
  final SourceCard card;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    return PopupMenuButton<String>(
      tooltip: 'Change the name',
      onSelected: (v) => v == '…'
          ? _renameDialog(context, state, card)
          : state.renameCard(card, v),
      itemBuilder: (_) => [
        for (final n in _nameChoices) PopupMenuItem(value: n, child: Text(n)),
        const PopupMenuDivider(),
        const PopupMenuItem(value: '…', child: Text('Type a name…')),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 30),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
            color: c.lineSoft,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: c.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                  color: Color(state.colorFor(card)), shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(card.label, style: body(13, c.ink, weight: FontWeight.w700)),
          Icon(Icons.arrow_drop_down, size: 16, color: c.soft),
        ]),
      ),
    );
  }
}

class _ProAddTile extends StatelessWidget {
  const _ProAddTile();
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final canAdd = state.settings.allowAddFolder;
    final inner = Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(canAdd ? Icons.create_new_folder_outlined : Icons.sd_card_outlined,
          size: 26, color: c.soft),
      const SizedBox(height: 8),
      Text(canAdd ? 'Add a folder' : 'Put another card in',
          style: body(15, c.ink, weight: FontWeight.w600)),
      const SizedBox(height: 2),
      Text(
          canAdd ? 'USB stick, drive or phone' : 'Any time before you continue',
          style: body(12, c.muted)),
    ]);
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.line)),
      child: canAdd
          ? InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => addFolderFlow(context, state),
              child: Center(child: inner))
          : Center(child: inner),
    );
  }
}

/// The right-hand panel: everything about the selected card.
class _ProCardDetails extends StatelessWidget {
  const _ProCardDetails({required this.card});
  final SourceCard? card;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final card = this.card;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 82, child: Text(k, style: body(13, c.soft))),
            Expanded(
                child: Text(v,
                    textAlign: TextAlign.right,
                    style: body(13, c.ink, weight: FontWeight.w600))),
          ]),
        );
    String when(DateTime t) => '${twoDigits(t.hour)}:${twoDigits(t.minute)}';

    final children = <Widget>[];
    if (card == null) {
      children.addAll([
        Text('No card yet', style: body(18, c.ink, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Put a card in and its details show here.',
            style: body(13, c.soft, height: 1.5)),
      ]);
    } else {
      final v = card.countOf(MediaKind.video);
      final ph = card.countOf(MediaKind.raw) + card.countOf(MediaKind.jpeg);
      final a = card.countOf(MediaKind.audio);
      final first = card.firstShot, last = card.lastShot;
      children.addAll([
        Text('Selected', style: body(12, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(card.label.isEmpty ? card.volumeName : card.label,
            style: display(22, c.ink)),
        const SizedBox(height: 12),
        AspectRatio(aspectRatio: 16 / 9, child: _ProThumbs(card: card)),
        const SizedBox(height: 10),
        row(
            'Camera',
            card.scanning
                ? '…'
                : (card.model.isEmpty ? card.brand : card.model)),
        if (v > 0) row('Clips', '$v'),
        if (ph > 0) row('Photos', '$ph'),
        if (a > 0) row('Audio', '$a'),
        row('Size', card.scanning ? '…' : formatBytes(card.mediaBytes)),
        if (first != null && last != null)
          row('Filmed', '${when(first)}–${when(last)}'),
        row(card.isManualFolder ? 'Folder' : 'Card', card.volumeName),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ChunkyButton(
            label: card.isManualFolder ? 'Remove' : 'Eject',
            icon: card.isManualFolder ? Icons.close : Icons.eject,
            height: 40,
            onPressed: () async {
              if (card.isManualFolder) {
                state.removeManual(card);
                return;
              }
              final messenger = ScaffoldMessenger.of(context);
              final err = await state.ejectCard(card);
              if (err != null) {
                messenger.showSnackBar(SnackBar(content: Text(err)));
              }
            },
          ),
          if (!card.isManualFolder)
            ChunkyButton(
              label: 'Not a card?',
              kind: ButtonStyleKind.quiet,
              height: 40,
              onPressed: () async {
                final ok = await askStaffPin(context, state.settings,
                    title: 'Hide ${card.volumeName}? It’s not a card.');
                if (ok) state.ignoreDrive(card);
              },
            ),
        ]),
      ]);
    }
    return Container(
      width: 290,
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
      decoration: BoxDecoration(
          color: const Color(0xFF1B1C20),
          border: Border(left: BorderSide(color: c.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: SingleChildScrollView(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children))),
        const SizedBox(height: 12),
        Text(
            'No names are saved. Your footage is found later with a shoot code.',
            style: body(12, c.muted, height: 1.5)),
      ]),
    );
  }
}
