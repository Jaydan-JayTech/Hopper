part of '../room_screens.dart';

// Staff menu, top bar, clock and step chips used by every room screen.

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
  const RoomTopBar({super.key, this.middle, this.tools = false});
  final Widget? middle;

  /// Start screen only: the Files and Migrate buttons.
  final bool tools;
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
    // Inside the Pro sidebar layout the sidebar does this job.
    if (ProShell.inShell(context)) return const SizedBox.shrink();
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: state.onAir ? const BorderSide(color: onAirRed, width: 3) : c.side(2)),
      ),
      child: Row(children: [
        const LogoMark(),
        const SizedBox(width: 10),
        Text('Hopper', style: display(22, c.ink)),
        const SizedBox(width: 12),
        Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(color: c.accent, borderRadius: rad(999)),
          child: Center(widthFactor: 1, child: Text(c.pro ? 'Trial' : 'TRIAL', style: body(12, c.onAccent, weight: FontWeight.w700))),
        ),
        Container(width: c.pro ? 1 : 2, height: 22, margin: const EdgeInsets.symmetric(horizontal: 14), color: c.line),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: c.pro
              ? Text(state.settings.roomName, overflow: TextOverflow.ellipsis, style: body(14, c.soft, weight: FontWeight.w600))
              : Text(state.settings.roomName.toUpperCase(),
                  overflow: TextOverflow.ellipsis, style: mono(14, c.ink, weight: FontWeight.w600, letterSpacing: 1)),
        ),
        if (widget.middle != null) ...[const SizedBox(width: 24), widget.middle!],
        const Spacer(),
        if (state.showWhatsNewNote) ...[
          InkWell(
            onTap: () => SystemTools.openFile(state.releasePageUrl),
            borderRadius: rad(999),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(borderRadius: rad(999), border: Border.all(color: c.line, width: 2)),
              child: Center(widthFactor: 1, child: Text('Updated to $appVersion · What’s new', style: body(13, c.soft, weight: FontWeight.w600))),
            ),
          ),
          const SizedBox(width: 12),
        ],
        if (widget.tools) ...[
          ChunkyButton(label: 'Files', icon: Icons.folder_open_outlined, height: 38, kind: ButtonStyleKind.quiet, onPressed: () => state.openTool('files')),
          const SizedBox(width: 8),
          ChunkyButton(label: 'Migrate', icon: Icons.drive_file_move_outline, height: 38, kind: ButtonStyleKind.quiet, onPressed: () => state.openTool('migrate')),
          const SizedBox(width: 12),
        ],
        if (state.settings.onAirButton) ...[const OnAirPill(), const SizedBox(width: 12)],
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
      decoration: BoxDecoration(borderRadius: rad(18), border: Border.all(color: c.line, width: 2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text.rich(TextSpan(style: display(68, c.ink, height: 1), children: [
            TextSpan(text: twoDigits(now.hour)),
            TextSpan(text: ':', style: TextStyle(color: now.second.isEven ? c.ink : c.ink.withValues(alpha: 0.55))),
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
            borderRadius: rad(999),
            border: i > active ? Border.all(color: c.line, width: 2) : null,
          ),
          child: Text(i < active ? '✓ ${labels[i]}' : '${i + 1} ${labels[i]}',
              style: body(14, i < active ? c.successInk : (i == active ? c.inkOnInk : c.soft), weight: FontWeight.w600)),
        ),
      ],
    ]);
  }
}

/// "The server is getting full": shown to students from 85% used, as long as
/// this shoot still fits. Staff see the same on the dashboard.
class SpaceNote extends StatelessWidget {
  const SpaceNote({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final space = state.mainSpace;
    if (space == null || !spaceIsGettingFull(space.$1, space.$2) || state.roomBlocker != null) return const SizedBox.shrink();
    final pct = ((usedFraction(space.$1, space.$2) ?? 0) * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: c.warnBg, borderRadius: rad(10)),
          child: Row(children: [
            Icon(Icons.storage_rounded, size: 18, color: c.warnInk),
            const SizedBox(width: 10),
            Expanded(
              child: Text('The server is getting full ($pct% used). This shoot still fits. Staff can see this too.',
                  style: body(14, c.warnInk, weight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  }
}

