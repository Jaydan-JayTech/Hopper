part of '../find_screens.dart';

// Your footage: files by camera, open the folder, or take it home.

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
                  if (AppScope.of(context).clearOut.warning(s, DateTime.now()) case final goes?) ...[
                    const SizedBox(height: 12),
                    LeavingSoon(goes: goes, shootDate: s.date),
                  ],
                ]),
              ),
              const SizedBox(width: 16),
              StampIn(
                child: Transform.rotate(
                  angle: -0.05,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(borderRadius: rad(10), border: Border.all(color: c.success, width: 3)),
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
                  shape: RoundedRectangleBorder(borderRadius: rad(999), side: BorderSide(color: _tab == k ? c.ink : c.line, width: 2)),
                  child: InkWell(
                    borderRadius: rad(999),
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
            if (state.settings.allowOpenFolder) ...[
            const SizedBox(height: 12),
            _BigAction(
              icon: Icons.folder_open_outlined,
              title: SystemTools.isMac ? 'Open in Finder' : 'Open in File Explorer',
              sub: 'Copy or drag what you need from there.',
              primary: true,
              onTap: () => SystemTools.openFolder(s.path),
            ),
            ],
            const SizedBox(height: 12),
            _BigAction(
              icon: Icons.laptop_mac,
              title: 'Take it to my computer',
              sub: 'Copy it to this computer or your SSD to edit. Every file checked.',
              onTap: state.startTakeHome,
            ),
            if (state.isRoom && !state.isEditStation) ...[
              const SizedBox(height: 12),
              _BigAction(
                icon: Icons.sd_card_outlined,
                title: 'Add another card to this shoot',
                sub: 'Same folder, same code. For a camera you forgot.',
                onTap: () {
                  final err = state.addCardToFoundShoot();
                  if (err != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                },
              ),
            ],
            const SizedBox(height: 12),
            if (state.settings.allowOpenFolder && Directory(videoDir).existsSync())
              _BigAction(
                icon: Icons.movie_outlined,
                title: 'Open the Video folder',
                sub: 'Drag it into Premiere or Resolve.',
                onTap: () => SystemTools.openFolder(videoDir),
              ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: rad(14), border: Border.all(color: c.line, width: 2)),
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
