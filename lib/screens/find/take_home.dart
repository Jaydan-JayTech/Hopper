part of '../find_screens.dart';

// Take it to my computer: where, copy + check, done (and Premiere/Resolve).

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
                  // Hopper's own picker: plugged-in drives only, never the server
                  // or this computer's disk (the normal file window lets students
                  // wander, rename and delete).
                  final dir = await pickFolderFromDrives(context, state);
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
            Expanded(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(18), border: c.border(2)),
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
            const SizedBox(height: 14),
            const MonoLabel('Editing it now?'),
            const SizedBox(height: 6),
            for (final (id, short, name, sub) in [
              ('premiere', 'Pr', 'Premiere Pro', 'A timeline for each camera, lined up by timecode if it has it'),
              ('resolve', 'Dr', 'DaVinci Resolve', 'A timeline for each camera, lined up by timecode if it has it'),
              ('none', '—', 'Just the files', 'I’ll set my own project up'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _EditChoice(
                  short: short,
                  name: name,
                  sub: id == 'none' || state.editAppInstalled(id) ? sub : '$sub · not found on this computer',
                  selected: state.takeEditApp == id,
                  onTap: () => state.setTakeEditApp(id),
                ),
              ),
            Text('Only the footage goes in. No effects or settings, so it won’t change how you edit.', style: body(12, c.muted, height: 1.4)),
                ]),
              ),
            ),
            const SizedBox(height: 12),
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
            decoration: BoxDecoration(color: c.panel, 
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

class _EditChoice extends StatelessWidget {
  const _EditChoice({required this.short, required this.name, required this.sub, required this.selected, required this.onTap});
  final String short;
  final String name;
  final String sub;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final (bg, fg) = switch (short) {
      'Pr' => (const Color(0xFF2A1D6E), const Color(0xFF9999FF)),
      'Dr' => (const Color(0xFF1C1C1C), const Color(0xFFE8B13A)),
      _ => (c.bg, c.ink),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.d(context, 160),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: c.panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? c.ink : c.line, width: selected ? 3 : 2),
          boxShadow: selected ? [BoxShadow(color: c.accent, offset: const Offset(4, 4))] : null,
        ),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: c.border(2)),
            child: Center(child: Text(short, style: display(16, fg))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: display(16, c.ink)),
              Text(sub, style: body(12, c.soft)),
            ]),
          ),
          Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: c.ink),
        ]),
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
    final place = state.takePlace;
    if (prog == null) return const SizedBox();
    final pct = (prog.fraction * 100).floor();
    final left = prog.timeLeft;
    Widget tile(String label, String value) => Expanded(
          child: InkBox(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: body(12, c.muted, weight: FontWeight.w600)),
              FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: display(26, c.ink))),
            ]),
          ),
        );
    final files = prog.files;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(44, 30, 40, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('SERVER → ${(place?.name ?? '').toUpperCase()} · ${prog.phase == 'checking' ? 'CHECKING' : 'COPYING'} ${prog.files.isEmpty ? '' : prog.files[prog.current].name}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              CountText(value: pct.toDouble(), suffix: '%', style: display(110, c.ink, height: 0.95)),
              const SizedBox(width: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text('copied + checked', style: display(22, c.soft)),
              ),
            ]),
            const SizedBox(height: 14),
            ShimmerBar(fraction: prog.fraction, color: c.ink),
            const SizedBox(height: 16),
            Row(children: [
              tile('TIME LEFT', left == null ? '—' : formatDuration(left)),
              const SizedBox(width: 12),
              tile('SPEED', prog.speed <= 0 ? '—' : '${formatBytes(prog.speed.round())}/s'),
              const SizedBox(width: 12),
              tile('FILES', '${prog.filesDone} / ${files.length}'),
              const SizedBox(width: 12),
              tile('COPIED', '${formatBytes(prog.copiedBytes)} / ${formatBytes(prog.sizeTotal)}'),
            ]),
            const SizedBox(height: 16),
            Expanded(
              child: ListView(children: [
                for (final e in prog.cameraState.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
                      decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.lineSoft, width: 2)),
                      child: Row(children: [
                        Expanded(child: Text(_camName(e.key), overflow: TextOverflow.ellipsis, style: body(15, c.ink, weight: FontWeight.w600))),
                        SizedBox(
                          width: 160,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(value: prog.camFraction(e.key), minHeight: 8, color: c.ink, backgroundColor: c.line),
                          ),
                        ),
                        const SizedBox(width: 12),
                        _StateBadge(state: e.value),
                      ]),
                    ),
                  ),
              ]),
            ),
            Row(children: [
              ChunkyButton(
                label: 'Stop',
                height: 50,
                onPressed: () async {
                  // Room computers: students can watch, only staff can stop.
                  final room = state.isRoom && !state.staffUnlocked;
                  if (await confirmStop(context, needsPin: room, what: 'taking it home')) state.cancelTakeHome();
                },
              ),
              const SizedBox(width: 14),
              Expanded(child: Text('Pulled the drive out by mistake? Put it back and press Copy again. It carries on from where it got to.', style: body(14, c.soft))),
            ]),
          ]),
        ),
      ),
      Container(
        width: 400,
        decoration: BoxDecoration(border: Border(left: c.side(2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(children: [
              const MonoLabel('Every file'),
              const Spacer(),
              Text('Copies, never moves', style: body(12, c.muted, weight: FontWeight.w600)),
            ]),
          ),
          Expanded(
            child: FollowingList(
              itemCount: files.length,
              itemExtent: 54,
              current: prog.filesDone >= files.length ? -1 : prog.current,
              itemBuilder: (context, i) {
                final f = files[i];
                final st = prog.fileState(i);
                final (glyph, iconBg, iconFg, label, badgeBg, badgeFg) = switch (st) {
                  'done' => ('✓', c.ink, c.inkOnInk, 'Checked', c.successSoft, c.successInk),
                  'copying' => ('↓', c.accent, c.onAccent, 'Copying', c.accentSoft, c.ink),
                  'checking' => ('≈', c.accent, c.onAccent, 'Checking', c.accentSoft, c.ink),
                  'problem' => ('!', c.warnInk, c.panel, 'Problem', c.warnBg, c.warnInk),
                  _ => ('·', c.line, c.muted, 'Waiting', c.bg, c.soft),
                };
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: st == 'copying' || st == 'checking' ? c.accentSoft.withValues(alpha: 0.4) : null,
                    border: Border(bottom: BorderSide(color: c.lineSoft)),
                  ),
                  child: Row(children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(7)),
                      child: Center(child: Text(glyph, style: body(13, iconFg, weight: FontWeight.w700))),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(13, c.ink, weight: FontWeight.w600)),
                        Text('${_camName(f.camera)} · ${formatBytes(f.size)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, c.muted)),
                      ]),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(999)),
                      child: Text(label, style: body(12, badgeFg, weight: FontWeight.w700)),
                    ),
                  ]),
                );
              },
            ),
          ),
        ]),
      ),
    ]);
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
        if (state.takeProjectFile != null) ...[
          const SizedBox(height: 12),
          Text(
            state.takeEditApp == 'resolve'
                ? 'In Resolve: File › Import › Timeline… and pick ${p.basename(state.takeProjectFile!)} (tick “Automatically import source clips”). One timeline per camera.'
                : 'Premiere opens it as a new project with a timeline for each camera. If it doesn’t, use File › Import and pick ${p.basename(state.takeProjectFile!)}.',
            style: body(14, c.soft, height: 1.45),
          ),
          for (final note in state.takeProjectNotes) ...[
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ExcludeSemantics(
                child: Icon(note.startsWith('Lined up') ? Icons.sync : Icons.info_outline,
                    size: 18, color: note.startsWith('Lined up') ? c.successInk : c.warnInk),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(note,
                    style: body(14, note.startsWith('Lined up') ? c.successInk : c.warnInk, weight: FontWeight.w600, height: 1.4)),
              ),
            ]),
          ],
        ],
        if (state.takeProjectProblem != null) ...[
          const SizedBox(height: 12),
          Text('No project made: ${state.takeProjectProblem}', style: body(14, c.warnInk, weight: FontWeight.w600)),
        ],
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
          if (state.takeProjectFile != null)
            ChunkyButton(
              label: state.takeEditApp == 'resolve' ? 'Open DaVinci Resolve' : 'Open in Premiere Pro',
              icon: Icons.movie_creation_outlined,
              height: 66,
              onPressed: () async {
                final ok = await state.openTakeProject();
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Couldn’t find the app on this computer. Open it yourself and import the project file.'),
                  ));
                }
              },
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
