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

/// "Find my footage": a student gets an earlier shoot back with its code.
/// No names or logins. 3 wrong codes locks it for a minute; only the last
/// 30 days; the footage view can open and copy but never delete.
class FindFlow extends StatelessWidget {
  const FindFlow({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final steps = [('code', 'Your code'), ('forgot', 'Forgot it?'), ('found', 'Your footage')];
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
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: state.findStep == id ? c.ink : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: state.findStep == id ? null : Border.all(color: c.line, width: 2),
                ),
                child: Text(label, style: body(14, state.findStep == id ? c.inkOnInk : c.soft, weight: FontWeight.w600)),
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
            _ => const _CodeStep(key: ValueKey('code')),
          },
        ),
      ),
    ]);
  }
}

// ---------- Step 1: the code ----------

const _colourTints = {
  'ORANGE': 0xFFFFC9A8, 'BLUE': 0xFFBFD3F5, 'MINT': 0xFFC9EEDC, 'RED': 0xFFFFB3A1,
  'GOLD': 0xFFFFE49A, 'TEAL': 0xFFB6E2E0, 'PINK': 0xFFF7C5DC, 'GREEN': 0xFFBFE3C9,
  'SAND': 0xFFEADBC0, 'PINE': 0xFFB9D1B8, 'PLUM': 0xFFDCC4EC, 'LIME': 0xFFDDF0A8,
  'NAVY': 0xFFB8C2DE, 'RUBY': 0xFFF2B3BE, 'JADE': 0xFFAEDDC6, 'CORAL': 0xFFFFC0AE,
};

class _CodeStep extends StatefulWidget {
  const _CodeStep({super.key});
  @override
  State<_CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends State<_CodeStep> {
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

  void _go() {
    final state = AppScope.read(context);
    final typed = _typed.text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '-');
    if (RegExp(r'^[A-Z]+-[A-Z]+-\d{2}$').hasMatch(typed)) {
      state.lookUpCode(typed);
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

    Widget chip(String label, bool on, VoidCallback tap, {int? tint}) => Material(
          color: on && tint != null ? Color(tint) : c.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: on ? c.ink : c.line, width: 2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: tap,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              child: Text(label, style: body(14, on && tint != null ? const Color(0xFF16130F) : c.ink, weight: FontWeight.w700)),
            ),
          ),
        );

    Widget box(String text) => Container(
          height: 68,
          constraints: const BoxConstraints(minWidth: 140),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.ink, width: 3)),
          child: Text(text, style: display(32, text.contains('·') ? c.muted : c.ink)),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 30, 56, 26),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('FIND MY FOOTAGE', style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
              const SizedBox(height: 4),
              FadeSlideIn(child: Text('What’s your shoot code?', style: display(52, c.ink, height: 1))),
              const SizedBox(height: 8),
              Text('It’s on the photo you took at the end, or your receipt. Tap the three parts.', style: body(17, c.soft)),
              const SizedBox(height: 18),
              Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                box(_colour.isEmpty ? '·····' : _colour),
                Text('–', style: display(30, c.muted)),
                box(_word.isEmpty ? '····' : _word),
                Text('–', style: display(30, c.muted)),
                box(_num.isEmpty ? '··' : _num.padRight(2, '·')),
              ]),
              const SizedBox(height: 18),
              const MonoLabel('Colour'),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final w in codeColours) chip(w, _colour == w, () => setState(() => _colour = w), tint: _colourTints[w] ?? 0xFFFFFFFF),
              ]),
              const SizedBox(height: 16),
              const MonoLabel('Second word'),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final w in [...codeWords]..sort()) chip(w, _word == w, () => setState(() => _word = w)),
              ]),
              const SizedBox(height: 16),
              SizedBox(
                width: 420,
                child: TextField(
                  controller: _typed,
                  textCapitalization: TextCapitalization.characters,
                  style: mono(16, c.ink, weight: FontWeight.w600),
                  onSubmitted: (_) => _go(),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: c.panel,
                    hintText: 'Or type it, e.g. ORANGE-FOX-42',
                    hintStyle: body(15, c.muted),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.line, width: 2)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.line, width: 2)),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: Motion.d(context, 200),
                child: state.findError.isEmpty && locked == 0
                    ? const SizedBox(key: ValueKey('ok'), height: 0)
                    : Container(
                        key: ValueKey(state.findError + (locked > 0 ? 'l' : '')),
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: c.warnBg, borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          Icon(Icons.info_outline, color: c.warnInk),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              locked > 0 ? 'Too many tries. Wait $locked seconds, or ask a staff member.' : state.findError,
                              style: body(15, c.warnInk, weight: FontWeight.w600),
                            ),
                          ),
                        ]),
                      ),
              ),
              Wrap(spacing: 16, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ChunkyButton(
                  label: state.findBusy ? 'Looking…' : 'Find it',
                  icon: Icons.arrow_forward,
                  trailingIcon: true,
                  kind: ButtonStyleKind.primary,
                  height: 72,
                  fontSize: 24,
                  onPressed: !state.findBusy && locked == 0 && (_ready || _typed.text.trim().isNotEmpty) ? _go : null,
                ),
                ChunkyButton(label: 'I don’t know my code', height: 54, onPressed: () => state.setFindStep('forgot')),
                ChunkyButton(label: 'Back', kind: ButtonStyleKind.quiet, height: 54, onPressed: state.endFind),
              ]),
            ]),
          ),
        ),
        const SizedBox(width: 36),
        SizedBox(
          width: 320,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: HopperColors.dark.bg,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [BoxShadow(color: c.accent, offset: const Offset(6, 6))],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('NUMBER', style: mono(12, HopperColors.dark.muted, weight: FontWeight.w600, letterSpacing: 1)),
                const SizedBox(height: 4),
                Text(_num.isEmpty ? '··' : _num, textAlign: TextAlign.center, style: display(52, HopperColors.dark.accent)),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.6,
                  children: [
                    for (final k in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '⌫', '0', 'C'])
                      Material(
                        color: const Color(0xFF26221C),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFF4A443B), width: 2)),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _key(k),
                          child: Center(child: Text(k, style: display(22, HopperColors.dark.ink))),
                        ),
                      ),
                  ],
                ),
              ]),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: 2)),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: 'Kept safe: ', style: body(13, c.ink, weight: FontWeight.w700)),
                TextSpan(
                  text: 'no names or logins. 3 wrong codes and it waits a minute. Only shoots from the last $findDays days.',
                  style: body(13, c.soft, height: 1.45),
                ),
              ])),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ---------- Forgot the code ----------

class _ForgotStep extends StatelessWidget {
  const _ForgotStep({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    Widget hint(String label, String example) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.ink, width: 2)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: body(13, c.muted)),
              const SizedBox(height: 2),
              Text(example, style: display(20, c.ink)),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(60, 44, 60, 36),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('FORGOT YOUR CODE?', style: mono(13, c.muted, weight: FontWeight.w600, letterSpacing: 1)),
            const SizedBox(height: 8),
            FadeSlideIn(child: Text('No worries.\nAsk a staff member.', style: display(62, c.ink, height: 1))),
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Text(
                'They can look it up on the staff dashboard. Tell them roughly when you copied it, which room, and which camera.',
                style: body(19, c.soft, height: 1.5),
              ),
            ),
            const SizedBox(height: 22),
            Row(children: [
              hint('When', 'Today, after lunch'),
              const SizedBox(width: 12),
              hint('Room', state.settings.roomName.isEmpty ? 'This room' : state.settings.roomName),
              const SizedBox(width: 12),
              hint('Camera', 'e.g. Canon R6'),
            ]),
            const Spacer(),
            Wrap(spacing: 14, runSpacing: 12, children: [
              ChunkyButton(label: 'I’ve got it now', kind: ButtonStyleKind.primary, height: 64, fontSize: 22, onPressed: () => state.setFindStep('code')),
              ChunkyButton(label: 'Back', height: 64, onPressed: state.endFind),
            ]),
          ]),
        ),
        const SizedBox(width: 40),
        SizedBox(
          width: 400,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.ink, width: 2),
              boxShadow: const [BoxShadow(color: Color(0xFF3D6FD9), offset: Offset(6, 6))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const MonoLabel('For staff'),
              const SizedBox(height: 12),
              for (final (n, t) in [
                ('1', 'Open the Staff menu (or Staff mode in your office) and go to Footage.'),
                ('2', 'Search what they tell you, e.g. “today room 2 canon”.'),
                ('3', 'Pick the shoot and press Show code. It shows big on your screen.'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle),
                      child: Text(n, style: display(15, c.inkOnInk)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(t, style: body(15, c.ink, height: 1.4))),
                  ]),
                ),
              const Spacer(),
              Text('Each look-up is logged in the staff stats folder (codes only, no names).', style: body(13, c.muted, height: 1.45)),
            ]),
          ),
        ),
      ]),
    );
  }
}

// ---------- Found: the footage ----------

class _FoundStep extends StatefulWidget {
  const _FoundStep({super.key});
  @override
  State<_FoundStep> createState() => _FoundStepState();
}

class _FoundStepState extends State<_FoundStep> {
  MediaKind? _tab; // null = all

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  Future<void> _copy() async {
    final state = AppScope.read(context);
    final dest = await getDirectoryPath(confirmButtonText: 'Copy here');
    if (dest == null) return;
    await state.copyFoundTo(dest);
  }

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
    final copying = state.findCopyProgress;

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
                      alignment: Alignment.center,
                      child: Text(label, style: body(14, _tab == k ? c.inkOnInk : c.ink, weight: FontWeight.w600)),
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
            if (copying != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.ink, width: 2)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Copying to your drive… ${(copying * 100).floor()}%', style: display(18, c.ink)),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(value: copying, minHeight: 12, color: c.accent, backgroundColor: c.line),
                  ),
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerRight, child: TextButton(onPressed: state.cancelFindCopy, child: const Text('Stop'))),
                ]),
              )
            else
              _BigAction(
                icon: Icons.download_outlined,
                title: 'Copy to my drive',
                sub: 'Plug in a USB drive or SSD, then pick it.',
                onTap: _copy,
              ),
            if (state.findCopyMessage.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(state.findCopyMessage, style: body(13, c.successInk, weight: FontWeight.w600)),
            ],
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
                TextSpan(text: 'Read-only here: ', style: body(13, c.ink, weight: FontWeight.w700)),
                TextSpan(text: 'Hopper never deletes footage. Please don’t delete or rename files in the folder, other people may need them.', style: body(13, c.soft, height: 1.45)),
              ])),
            ),
            const Spacer(),
            ChunkyButton(
              label: copying != null ? 'Copying… please wait' : 'Done, close this',
              height: 54,
              expand: true,
              onPressed: copying != null ? null : state.endFind,
            ),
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
