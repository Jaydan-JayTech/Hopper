part of '../room_screens.dart';

// Step 3: the report after copying, with health checks and the shoot code.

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
    _idle ??= Timer(const Duration(minutes: 2), () {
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
            : r.held
                ? 'Copied. Keep the card.'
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
          child: Text(
              safe
                  ? '✓ Copied + checked in ${formatDuration(r.took)}'
                  : r.held && r.failed == 0 && !r.cancelled
                      ? 'Kept on this computer for now'
                      : 'Finished with problems',
              style: body(14, safe ? c.successInk : c.warnInk, weight: FontWeight.w600)),
        ),
      ),
      Expanded(
        child: Padding(
          padding: MediaQuery.sizeOf(context).height < 800 ? const EdgeInsets.fromLTRB(32, 20, 32, 20) : const EdgeInsets.fromLTRB(44, 36, 44, 36),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(36, 32, 36, 28),
                decoration: BoxDecoration(
                  color: c.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: c.border(2),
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
                      if (r.held) const HeldNote(),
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
              // Done always stays in view; everything above it scrolls on small screens.
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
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
                  decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(16), border: c.border(2)),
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
              ]),
              ),
              ),
                const SizedBox(height: 12),
                ChunkyButton(label: 'Done', height: 52, kind: ButtonStyleKind.dark, expand: true, onPressed: state.roomDone),
                const SizedBox(height: 6),
                Text('Hopper $appVersion', textAlign: TextAlign.center, style: mono(11, c.muted)),
              ]),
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
