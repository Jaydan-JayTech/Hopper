// Room bookings (1.16): a tap-to-book weekly timetable in staff settings.
// Tap an empty slot to book it, tap a booking to change or remove it.
// "Every week" or "This week only". Students only ever see the result
// ("Room free until 15:00", "Today in this room").
import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../services/room.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Opens the timetable. Saves into Settings when Done is pressed.
Future<void> showBookings(BuildContext context, {DateTime? now}) {
  return showDialog<void>(
    context: context,
    builder: (_) => BookingsDialog(now: now),
  );
}

const _firstHour = 8;
const _lastHour = 18; // the grid ends at 18:00
const _slotMins = 30;
const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec'
];

const _palette = [Color(0xFFFFB37A), Color(0xFF8FD3FF), Color(0xFFB9E68F), Color(0xFFE5A8FF), Color(0xFFFFE08A), Color(0xFF9FE8D6)];

/// A different colour for each course on the timetable (in A–Z order).
Color bookingColour(String label, List<String> labels) {
  if (label.isEmpty) return const Color(0xFFBFC2C8);
  final i = labels.indexOf(label);
  return _palette[(i < 0 ? label.length : i) % _palette.length];
}

class BookingsDialog extends StatefulWidget {
  const BookingsDialog({super.key, this.now});
  final DateTime? now;
  @override
  State<BookingsDialog> createState() => _BookingsDialogState();
}

class _BookingsDialogState extends State<BookingsDialog> {
  late List<RoomBooking> _list;
  late DateTime _monday;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _list = parseBookings(AppScope.of(context).settings.bookings);
    final now = widget.now ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _monday = today.subtract(Duration(days: today.weekday - 1));
  }

  DateTime _day(int i) => _monday.add(Duration(days: i));

  List<RoomBooking> _on(DateTime day) =>
      _list.where((b) => b.isOn(day)).toList();

  Future<void> _edit(DateTime day, int startMin,
      {RoomBooking? existing}) async {
    final state = AppScope.of(context);
    final result = await showDialog<_EditResult>(
      context: context,
      builder: (_) => _EditBooking(
        day: day,
        start: existing?.startMin ?? startMin,
        end: existing?.endMin ?? (startMin + 120).clamp(0, _lastHour * 60),
        label: existing?.label ?? '',
        everyWeek: existing?.everyWeek ?? true,
        courses: [...state.settings.courses, 'Apprentices'],
        existing: existing != null,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (existing != null) _list.remove(existing);
      if (result.remove) return;
      final b = RoomBooking(day.weekday, result.start, result.end, result.label,
          date: result.everyWeek ? null : day);
      // A new booking replaces anything it overlaps that day.
      _list.removeWhere((o) =>
          o.overlaps(b, day) && (o.everyWeek == b.everyWeek || !b.everyWeek));
      _list.add(b);
    });
  }

  void _save() {
    final text = bookingsText(_list, now: widget.now);
    AppScope.of(context).settings.update((s) => s.bookings = text);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final friday = _day(4);
    final rangeText =
        '${_monday.day} ${_months[_monday.month - 1]} – ${friday.day} ${_months[friday.month - 1]}';
    final labels = {for (final b in _list) b.label}
        .where((l) => l.isNotEmpty)
        .toList()
      ..sort();
    return Dialog(
      insetPadding: const EdgeInsets.all(28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                  child: Text('Room bookings · ${state.settings.roomName}',
                      style: display(24, c.ink))),
              IconButton(
                tooltip: 'Last week',
                onPressed: () => setState(
                    () => _monday = _monday.subtract(const Duration(days: 7))),
                icon: Icon(Icons.chevron_left,
                    color: c.ink, semanticLabel: 'Last week'),
              ),
              Text(rangeText, style: body(14, c.soft, weight: FontWeight.w600)),
              IconButton(
                tooltip: 'Next week',
                onPressed: () => setState(
                    () => _monday = _monday.add(const Duration(days: 7))),
                icon: Icon(Icons.chevron_right,
                    color: c.ink, semanticLabel: 'Next week'),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
                'Tap an empty time to book it. Tap a booking to change or remove it. The room screen shows “Room free until…” from this.',
                style: body(13.5, c.muted)),
            const SizedBox(height: 14),
            Expanded(
                child: _Grid(
                    days: [for (var i = 0; i < 5; i++) _day(i)],
                    on: _on,
                    onTap: _edit,
                    labels: labels)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: Wrap(spacing: 14, runSpacing: 6, children: [
                  for (final l in labels)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                              color: bookingColour(l, labels),
                              borderRadius: BorderRadius.circular(3))),
                      const SizedBox(width: 6),
                      Text(l, style: body(13, c.soft)),
                    ]),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: c.accent, width: 1.5)),
                    ),
                    const SizedBox(width: 6),
                    Text('This week only', style: body(13, c.soft)),
                  ]),
                ]),
              ),
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel')),
              const SizedBox(width: 8),
              ChunkyButton(
                  label: 'Save bookings',
                  kind: ButtonStyleKind.primary,
                  height: 44,
                  onPressed: _save),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.days, required this.on, required this.onTap, required this.labels});
  final List<String> labels;
  final List<DateTime> days;
  final List<RoomBooking> Function(DateTime) on;
  final void Function(DateTime day, int startMin, {RoomBooking? existing})
      onTap;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    const rows = (_lastHour - _firstHour) * 60 ~/ _slotMins;
    final today = DateTime.now();
    return LayoutBuilder(builder: (context, box) {
      const timeW = 52.0, headH = 30.0;
      final colW = (box.maxWidth - timeW) / days.length;
      final rowH = ((box.maxHeight - headH - 12) / rows).clamp(14.0, 40.0);
      final gridH = rowH * rows;
      double y(int mins) => (mins - _firstHour * 60) / _slotMins * rowH;
      return SingleChildScrollView(
        child: SizedBox(
          height: headH + gridH + 12,
          child: Stack(children: [
            for (var i = 0; i < days.length; i++)
              Positioned(
                left: timeW + i * colW,
                width: colW,
                top: 0,
                height: headH,
                child: Center(
                  child: Text(
                    '${_dayNames[i]} ${days[i].day}',
                    style: body(13.5, _same(days[i], today) ? c.accent : c.soft,
                        weight: FontWeight.w700),
                  ),
                ),
              ),
            for (var r = 0; r <= rows; r += 2)
              Positioned(
                left: 0,
                width: timeW - 8,
                top: headH + r * rowH - 8,
                child: Text(hm(_firstHour * 60 + r * _slotMins),
                    textAlign: TextAlign.right, style: body(12, c.muted)),
              ),
            // Empty slots: each one a tap target.
            for (var i = 0; i < days.length; i++)
              for (var r = 0; r < rows; r++)
                Positioned(
                  left: timeW + i * colW,
                  width: colW,
                  top: headH + r * rowH,
                  height: rowH,
                  child: Semantics(
                    button: true,
                    label:
                        'Book ${_dayNames[i]} ${hm(_firstHour * 60 + r * _slotMins)}',
                    child: InkWell(
                      onTap: () =>
                          onTap(days[i], _firstHour * 60 + r * _slotMins),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                                color: r.isEven ? c.line : c.lineSoft,
                                width: r.isEven ? 1 : 0.5),
                            left: BorderSide(color: c.line),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            // Bookings on top.
            for (var i = 0; i < days.length; i++)
              for (final b in on(days[i]))
                if (b.endMin > _firstHour * 60 && b.startMin < _lastHour * 60)
                  Positioned(
                    left: timeW + i * colW + 3,
                    width: colW - 6,
                    top: headH +
                        y(b.startMin.clamp(_firstHour * 60, _lastHour * 60)) +
                        1,
                    height: y(b.endMin.clamp(_firstHour * 60, _lastHour * 60)) -
                        y(b.startMin.clamp(_firstHour * 60, _lastHour * 60)) -
                        2,
                    child: _Block(
                        b: b,
                        colour: bookingColour(b.label, labels),
                        onTap: () => onTap(days[i], b.startMin, existing: b)),
                  ),
          ]),
        ),
      );
    });
  }

  static bool _same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _Block extends StatelessWidget {
  const _Block({required this.b, required this.onTap, required this.colour});
  final RoomBooking b;
  final Color colour;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final once = !b.everyWeek;
    return Semantics(
      button: true,
      label:
          '${b.label.isEmpty ? 'Booked' : b.label}, ${b.timeText}${once ? ', this week only' : ', every week'}. Change or remove.',
      child: Material(
        color: once ? c.accentSoft : colour,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side:
              once ? BorderSide(color: c.accent, width: 1.5) : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.label.isEmpty ? 'Booked' : b.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: body(
                            12.5, once ? c.accent : const Color(0xFF17181B),
                            weight: FontWeight.w700)),
                    Text(b.timeText,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: body(
                            11.5, once ? c.soft : const Color(0xFF3A3C42))),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditResult {
  _EditResult(this.start, this.end, this.label, this.everyWeek,
      {this.remove = false});
  final int start, end;
  final String label;
  final bool everyWeek;
  final bool remove;
}

class _EditBooking extends StatefulWidget {
  const _EditBooking({
    required this.day,
    required this.start,
    required this.end,
    required this.label,
    required this.everyWeek,
    required this.courses,
    required this.existing,
  });
  final DateTime day;
  final int start, end;
  final String label;
  final bool everyWeek;
  final List<String> courses;
  final bool existing;
  @override
  State<_EditBooking> createState() => _EditBookingState();
}

class _EditBookingState extends State<_EditBooking> {
  late int _start = widget.start;
  late int _end = widget.end;
  late String _label = widget.label;
  late bool _every = widget.everyWeek;
  late final _other = TextEditingController(
      text: widget.courses.contains(widget.label) ? '' : widget.label);

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Widget _stepper(String name, int value, void Function(int) set,
      {required int min, required int max}) {
    final c = HopperColors.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(name, style: body(14, c.soft)),
      const SizedBox(width: 6),
      IconButton(
        onPressed:
            value - _slotMins >= min ? () => set(value - _slotMins) : null,
        icon: Icon(Icons.remove, semanticLabel: '$name earlier', color: c.ink),
      ),
      Text(hm(value),
          style: body(16, c.ink, weight: FontWeight.w700)
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
      IconButton(
        onPressed:
            value + _slotMins <= max ? () => set(value + _slotMins) : null,
        icon: Icon(Icons.add, semanticLabel: '$name later', color: c.ink),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final d = widget.day;
    const longDays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday'
    ];
    return AlertDialog(
      title: Text('${longDays[d.weekday - 1]} · ${hm(_start)}–${hm(_end)}'),
      content: SizedBox(
        width: 400,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final course in widget.courses)
                  ChoiceChip(
                    label: Text(course),
                    selected: _label == course,
                    onSelected: (_) => setState(() {
                      _label = course;
                      _other.clear();
                    }),
                  ),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: _other,
                decoration:
                    const InputDecoration(hintText: 'Or type who it’s for'),
                onChanged: (v) => setState(() => _label = v.trim()),
              ),
              const SizedBox(height: 12),
              _stepper(
                  'Starts',
                  _start,
                  (v) => setState(() {
                        _start = v;
                        if (_end <= _start) _end = _start + _slotMins;
                      }),
                  min: _firstHour * 60,
                  max: _lastHour * 60 - _slotMins),
              _stepper('Ends', _end, (v) => setState(() => _end = v),
                  min: _start + _slotMins, max: _lastHour * 60),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Every week')),
                  ButtonSegment(value: false, label: Text('This week only'))
                ],
                selected: {_every},
                onSelectionChanged: (v) => setState(() => _every = v.first),
              ),
              if (!_every) ...[
                const SizedBox(height: 6),
                Text('Only on ${d.day} ${_months[d.month - 1]}.',
                    style: body(13, c.muted)),
              ],
            ]),
      ),
      actions: [
        if (widget.existing)
          TextButton(
            onPressed: () => Navigator.of(context)
                .pop(_EditResult(_start, _end, _label, _every, remove: true)),
            child: Text('Remove', style: TextStyle(color: c.danger)),
          ),
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.of(context)
              .pop(_EditResult(_start, _end, _label, _every)),
          child: Text(widget.existing ? 'Save' : 'Book it'),
        ),
      ],
    );
  }
}
