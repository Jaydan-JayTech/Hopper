part of '../room_screens.dart';

// The Pro design's waiting screen: a calm dashboard shown before a card goes in.
// Classic uses AttractScreen instead.

class ProDashboard extends StatefulWidget {
  const ProDashboard({super.key});
  @override
  State<ProDashboard> createState() => _ProDashboardState();
}

class _ProDashboardState extends State<ProDashboard> {
  Timer? _t;
  int _tip = 0;
  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ];
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December'
  ];

  @override
  void initState() {
    super.initState();
    _tip = DateTime.now().minute % roomTips.length;
    var ticks = 0;
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (++ticks % 180 == 0) _tip = (_tip + 1) % roomTips.length;
      });
    });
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
    final s = state.settings;
    final now = DateTime.now();
    final edit = state.isEditStation;
    final greeting = now.hour < 12
        ? 'Good morning'
        : (now.hour < 17 ? 'Good afternoon' : 'Good evening');
    final (free, freeText) = roomAvailability(s.bookings, now);
    final today = state.roomStats.recent.where((r) {
      final t = DateTime.tryParse('${r['time']}');
      return t != null &&
          t.year == now.year &&
          t.month == now.month &&
          t.day == now.day;
    }).toList();
    final (tipTitle, tipText) = roomTips[_tip];
    // Smaller windows (720p screens) get tighter spacing and no card picture.
    final compact = MediaQuery.sizeOf(context).height < 800;

    Widget tile(String label, String big, String sub, {Color? bigColor}) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            decoration: BoxDecoration(
                color: c.panel,
                borderRadius: rad(12),
                border: c.border(2)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: body(12, c.muted, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(big,
                  style: body(17, bigColor ?? c.ink, weight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(sub, style: body(13, c.soft)),
            ]),
          ),
        );

    final onAirOn = state.onAir;
    final roomTile = onAirOn
        ? tile('This room', 'In use · on air', free ? 'Recording now' : freeText, bigColor: onAirRed)
        : free
            ? tile('This room', freeText.replaceFirst('Room free', 'Free'),
                freeText.contains('until') ? 'Booked after that' : 'Nothing else booked today', bigColor: c.success)
            : tile('This room', 'Booked', freeText.replaceFirst('Booked ', ''), bigColor: c.warnInk);

    return Container(
      color: c.bg,
      child: Column(children: [
        const RoomTopBar(tools: true),
        Expanded(
          // Tiles are only as tall as what's in them. Any spare height goes in
          // even gaps between the rows, not as empty space inside the tiles.
          child: LayoutBuilder(builder: (context, box) {
            final pad = compact ? const EdgeInsets.fromLTRB(36, 16, 36, 16) : const EdgeInsets.fromLTRB(48, 28, 48, 26);
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: Padding(
            padding: pad,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${_days[now.weekday - 1]} ${now.day} ${_months[now.month - 1]}',
                                style:
                                    body(14, c.muted, weight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            Text(onAirOn ? 'Recording now' : greeting,
                                style: display(compact ? 30 : 38, c.ink)),
                          ]),
                    ),
                    Text('${twoDigits(now.hour)}:${twoDigits(now.minute)}',
                        style: display(compact ? 52 : 68, c.ink, height: 1).copyWith(
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ])),
                  ]),
                  SizedBox(height: compact ? 12 : 20),
                  const Spacer(),
                  IntrinsicHeight(
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                              flex: 5,
                              child: edit
                                  ? _EditPanel(state: state)
                                  : _CardPanel(state: state, dimmed: onAirOn, compact: compact)),
                          if (s.onAirButton) ...[
                            const SizedBox(width: 16),
                            const Expanded(flex: 4, child: OnAirPanel())
                          ],
                          if (s.findFootage && !edit) ...[
                            const SizedBox(width: 16),
                            Expanded(flex: 4, child: _FindPanel(state: state))
                          ],
                        ]),
                  ),
                  const Spacer(),
                  SizedBox(height: compact ? 12 : 16),
                  IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    roomTile,
                    const SizedBox(width: 14),
                    tile(
                        'Today in this room',
                        '${today.length} shoot${today.length == 1 ? '' : 's'}',
                        today.isEmpty
                            ? 'Ready for the first one'
                            : 'Every file checked'),
                    const SizedBox(width: 14),
                    tile('Tip', tipTitle, tipText),
                  ])),
                  const Spacer(),
                ]),
          ),
                ),
              ),
            );
          }),
        ),
      ]),
    );
  }
}

/// "Put a card in to start", with a card dropping into a slot.
class _CardPanel extends StatelessWidget {
  const _CardPanel({required this.state, required this.dimmed, this.compact = false});
  final AppState state;
  final bool dimmed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final s = state.settings;
    return AnimatedOpacity(
      duration: Motion.d(context, 250),
      opacity: dimmed ? 0.55 : 1,
      child: Container(
        constraints: BoxConstraints(minHeight: compact ? 300 : 380),
        padding: EdgeInsets.all(compact ? 22 : 30),
        decoration: BoxDecoration(
            color: c.panel,
            borderRadius: rad(18),
            border: c.border(2)),
        child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!compact) ExcludeSemantics(
                child: SizedBox(
                  width: 150,
                  height: 104,
                  child: Stack(children: [
                    Positioned.fill(
                      child: Container(
                          decoration: BoxDecoration(
                              color: c.lineSoft,
                              borderRadius: rad(14),
                              border: c.border(2))),
                    ),
                    Positioned(
                      left: 46,
                      top: 14,
                      child: Container(
                        width: 58,
                        height: 76,
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(6),
                              topRight: Radius.circular(16),
                              bottomLeft: Radius.circular(6),
                              bottomRight: Radius.circular(6)),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: 12,
                      child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                              color: c.pro ? c.edge : Colors.black,
                              borderRadius: rad(9))),
                    ),
                  ]),
                ),
              ),
              if (!compact) const SizedBox(height: 20),
              Text('Put a card in to start', style: display(compact ? 28 : 34, c.ink)),
              const SizedBox(height: 8),
              Text(
                dimmed
                    ? 'Putting a card in turns ON AIR off.'
                    : 'Hopper copies it to the server, checks every file and gives you a shoot code. No login, no names.',
                style: body(16, c.soft, height: 1.5),
              ),
              const SizedBox(height: 18),
              Wrap(spacing: 10, runSpacing: 10, children: [
                if (s.allowAddFolder)
                  ChunkyButton(
                      label: '+ Add a folder instead',
                      kind: ButtonStyleKind.secondary,
                      onPressed: () => addFolderFlow(context, state)),
                if (s.findFootage)
                  ChunkyButton(
                      label: 'More for an earlier shoot',
                      kind: ButtonStyleKind.secondary,
                      onPressed: () => state.startFind(forAdd: true)),
              ]),
            ]),
      ),
    );
  }
}

/// Edit stations: no cards here, so the main panel is about finding footage.
class _EditPanel extends StatelessWidget {
  const _EditPanel({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
          color: c.panel,
          borderRadius: rad(18),
          border: c.border(2)),
      child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Editing today?',
                style: body(14, c.muted, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Get your footage onto this computer',
                style: display(34, c.ink)),
            const SizedBox(height: 8),
            Text(
                'Type your shoot code and Hopper copies it here or to your own drive, and checks every file.',
                style: body(16, c.soft, height: 1.5)),
            const SizedBox(height: 18),
            Wrap(spacing: 10, runSpacing: 10, children: [
              ChunkyButton(
                  label: 'Find my footage',
                  kind: ButtonStyleKind.primary,
                  onPressed: state.startFind),
              ChunkyButton(
                label: 'Can’t remember my code',
                onPressed: () {
                  state.startFind();
                  state.setFindStep('forgot');
                },
              ),
            ]),
          ]),
    );
  }
}

/// "Find my footage", always in view on ingest stations.
class _FindPanel extends StatelessWidget {
  const _FindPanel({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    Widget box(String label) => Expanded(
          child: Container(
            height: 50,
            decoration: BoxDecoration(
                color: c.lineSoft,
                borderRadius: rad(10),
                border: c.border(2)),
            child: Center(
                child: Text(label,
                    style: body(13, c.muted, weight: FontWeight.w600))),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
          color: c.panel,
          borderRadius: rad(18),
          border: c.border(2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Already copied something?',
            style: body(13, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text('Find my footage', style: display(26, c.ink)),
        const SizedBox(height: 8),
        Text(
            'Type your shoot code to watch it, take it home or open it in Premiere.',
            style: body(14, c.soft, height: 1.5)),
        const SizedBox(height: 16),
        Semantics(
          button: true,
          label: 'Type your shoot code',
          child: InkWell(
            onTap: state.startFind,
            borderRadius: rad(10),
            child: ExcludeSemantics(
                child: Row(children: [
              box('Colour'),
              const SizedBox(width: 8),
              box('Animal'),
              const SizedBox(width: 8),
              box('No.')
            ])),
          ),
        ),
        const SizedBox(height: 12),
        ChunkyButton(
            label: 'Find it',
            kind: ButtonStyleKind.primary,
            expand: true,
            onPressed: state.startFind),
        const Spacer(),
        InkWell(
          onTap: () {
            state.startFind();
            state.setFindStep('forgot');
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('Lost your code? Ask a member of staff.',
                style: body(13, c.soft)),
          ),
        ),
      ]),
    );
  }
}
