import 'dart:math';

import 'package:flutter/material.dart';

/// What the students filmed. Each preset puts the shoot in its own folder.
enum Preset { normal, podcast, interview, event, photos, film }

extension PresetInfo on Preset {
  String get label => switch (this) {
        Preset.normal => 'Normal footage',
        Preset.podcast => 'Podcast',
        Preset.interview => 'Interview',
        Preset.event => 'Event',
        Preset.photos => 'Photos',
        Preset.film => 'Short film',
      };

  String get folder => switch (this) {
        Preset.normal => 'Normal footage',
        Preset.podcast => 'Podcasts',
        Preset.interview => 'Interviews',
        Preset.event => 'Events',
        Preset.photos => 'Photos',
        Preset.film => 'Short films',
      };

  String get description => switch (this) {
        Preset.normal => 'Any shoot. Video, photos and audio sorted into folders',
        Preset.podcast => 'Cameras + audio together, checked for clipping',
        Preset.interview => 'A + B cams and mics kept together',
        Preset.event => 'Lots of cards, sorted by camera',
        Preset.photos => 'RAW + JPEG, ready for Lightroom',
        Preset.film => 'Scenes + takes, sound kept with picture',
      };

  IconData get icon => switch (this) {
        Preset.normal => Icons.movie_outlined,
        Preset.podcast => Icons.mic_none,
        Preset.interview => Icons.forum_outlined,
        Preset.event => Icons.celebration_outlined,
        Preset.photos => Icons.photo_camera_outlined,
        Preset.film => Icons.theaters_outlined,
      };

  static Preset fromLabel(String s) =>
      Preset.values.firstWhere((p) => p.label == s, orElse: () => Preset.normal);
}

const _colours = ['RED', 'ORANGE', 'YELLOW', 'GREEN', 'BLUE', 'PURPLE', 'PINK', 'BLACK'];
const _animals = ['FOX', 'OWL', 'CAT', 'DOG', 'BEAR', 'FROG', 'LION', 'DUCK', 'SHARK', 'BEE', 'WHALE', 'PANDA'];

final _rng = Random.secure();

/// A random, friendly code like ORANGE-FOX-42. No names needed.
String newShootCode() =>
    '${_colours[_rng.nextInt(_colours.length)]}-${_animals[_rng.nextInt(_animals.length)]}-${10 + _rng.nextInt(90)}';

const roomTips = [
  ('Clap once on camera before you talk.', 'It makes syncing cameras and audio much easier when you edit.'),
  ('Check your audio levels before you start.', 'If the meter hits the top, turn the gain down. Clipped sound can’t be fixed later.'),
  ('Put every card in at once.', 'Hopper copies them all together into one shoot folder.'),
  ('Take a photo of your shoot code.', 'It’s how you find your footage on any college computer.'),
  ('Don’t format a card until Hopper says it’s safe.', 'It checks every file on two drives first.'),
  ('Record a few seconds before and after.', 'It gives you room to cut in the edit.'),
  ('Keep all cameras on the same frame rate.', 'Hopper warns you if they don’t match.'),
  ('Mics on? Check the camera’s audio meter.', 'Hopper tells you if a clip has no sound at all.'),
];

/// Room bookings from the settings text, one per line:
///   "Mon 15:00-17:00 L3 Media Y1"         every week
///   "2027-01-13 14:00-16:00 L2 Creative"   that day only ("this week only")
/// Made by the tap-to-book timetable (1.16), and still readable by Hopper Board.
class RoomBooking {
  RoomBooking(this.weekday, this.startMin, this.endMin, this.label, {this.date});
  final int weekday; // 1 = Monday
  final int startMin;
  final int endMin;
  final String label;

  /// Set for a one-off booking; null for every week.
  final DateTime? date;
  bool get everyWeek => date == null;

  bool isOn(DateTime day) =>
      date == null ? day.weekday == weekday : (date!.year == day.year && date!.month == day.month && date!.day == day.day);

  bool overlaps(RoomBooking o, DateTime day) => isOn(day) && o.isOn(day) && startMin < o.endMin && o.startMin < endMin;

  String toLine() {
    final when = date == null
        ? const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][weekday - 1]
        : '${date!.year}-${_two(date!.month)}-${_two(date!.day)}';
    return '$when ${hm(startMin)}-${hm(endMin)}${label.isEmpty ? '' : ' $label'}';
  }

  String get timeText => '${hm(startMin)}–${hm(endMin)}';
}

String _two(int n) => n.toString().padLeft(2, '0');

const _days = {'mon': 1, 'tue': 2, 'wed': 3, 'thu': 4, 'fri': 5, 'sat': 6, 'sun': 7};

List<RoomBooking> parseBookings(String text) {
  final out = <RoomBooking>[];
  final re = RegExp(r'^\s*([A-Za-z]{3})\w*\s+(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*(.*)$');
  final dated = RegExp(r'^\s*(\d{4})-(\d{2})-(\d{2})\s+(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*(.*)$');
  for (final line in text.split('\n')) {
    final dm = dated.firstMatch(line);
    if (dm != null) {
      final date = DateTime(int.parse(dm.group(1)!), int.parse(dm.group(2)!), int.parse(dm.group(3)!));
      final s = int.parse(dm.group(4)!) * 60 + int.parse(dm.group(5)!);
      final e = int.parse(dm.group(6)!) * 60 + int.parse(dm.group(7)!);
      if (e > s) out.add(RoomBooking(date.weekday, s, e, dm.group(8)!.trim(), date: date));
      continue;
    }
    final m = re.firstMatch(line);
    if (m == null) continue;
    final d = _days[m.group(1)!.toLowerCase()];
    if (d == null) continue;
    final s = int.parse(m.group(2)!) * 60 + int.parse(m.group(3)!);
    final e = int.parse(m.group(4)!) * 60 + int.parse(m.group(5)!);
    if (e <= s) continue;
    out.add(RoomBooking(d, s, e, m.group(6)!.trim()));
  }
  return out;
}

/// Back to settings text. One-off bookings more than a week old are dropped.
String bookingsText(List<RoomBooking> list, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final cutoff = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 7));
  final keep = list.where((b) => b.date == null || !b.date!.isBefore(cutoff)).toList()
    ..sort((a, b) {
      if ((a.date == null) != (b.date == null)) return a.date == null ? -1 : 1;
      final d = a.date == null ? a.weekday.compareTo(b.weekday) : a.date!.compareTo(b.date!);
      return d != 0 ? d : a.startMin.compareTo(b.startMin);
    });
  return keep.map((b) => b.toLine()).join('\n');
}

String hm(int mins) => '${(mins ~/ 60).toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')}';

/// (isFree, text) e.g. (true, 'Room free until 15:00') or (false, 'Booked until 16:00 · L3 Media Y1').
(bool, String) roomAvailability(String bookingsText, DateTime now) {
  final today = parseBookings(bookingsText).where((b) => b.isOn(now)).toList()
    ..sort((a, b) => a.startMin.compareTo(b.startMin));
  final mins = now.hour * 60 + now.minute;
  for (final b in today) {
    if (mins >= b.startMin && mins < b.endMin) {
      return (false, 'Booked until ${hm(b.endMin)}${b.label.isEmpty ? '' : ' · ${b.label}'}');
    }
  }
  final next = today.where((b) => b.startMin > mins).firstOrNull;
  if (next != null) return (true, 'Room free until ${hm(next.startMin)}');
  return (true, 'Room free');
}

/// The label of the next booking today (e.g. "L3 Media Y2"), if it has one.
String? nextBookingLabel(String bookingsText, DateTime now) {
  final mins = now.hour * 60 + now.minute;
  final next = (parseBookings(bookingsText).where((b) => b.isOn(now) && b.startMin > mins).toList()
        ..sort((a, b) => a.startMin.compareTo(b.startMin)))
      .firstOrNull;
  if (next == null || next.label.isEmpty) return null;
  return next.label;
}

/// The words shoot codes are made from, for the "find my footage" keypad.
/// 8 colours × 12 animals × 90 numbers = 8,640 codes.
const codeColours = _colours;
const codeWords = _animals;

const codeColourValues = {
  'RED': 0xFFE5483B, 'ORANGE': 0xFFFF6B2C, 'YELLOW': 0xFFF2C230, 'GREEN': 0xFF2FA35B,
  'BLUE': 0xFF3D6FD9, 'PURPLE': 0xFF8A4FC9, 'PINK': 0xFFE46AA8, 'BLACK': 0xFF16130F,
};

const codeWordIcons = {
  'FOX': '🦊', 'OWL': '🦉', 'CAT': '🐱', 'DOG': '🐶', 'BEAR': '🐻', 'FROG': '🐸',
  'LION': '🦁', 'DUCK': '🦆', 'SHARK': '🦈', 'BEE': '🐝', 'WHALE': '🐳', 'PANDA': '🐼',
};

/// Folder layouts for a shoot.
///   simple    – shoot / Cam A - Sony / files            (media students)
///   organised – shoot / Video|Photos|Audio / Cam A / …
///   editor    – shoot / 01 Footage, 02 Audio, 03 Photos, 04 Graphics, 05 Project, 06 Exports
///   days      – project / Day 2 - date code / Cam A / … (like simple, one folder per day)
const layoutNames = {
  'simple': 'Simple',
  'organised': 'Sorted by type',
  'editor': 'Editor-ready',
  'days': 'By day',
};

const layoutDescriptions = {
  'simple': 'One folder per camera. Nothing else to think about.',
  'organised': 'Video, Photos and Audio, then each camera inside.',
  'editor': 'Footage, Audio, Graphics, Project and Exports, ready for Premiere or Resolve.',
  'days': 'A folder per filming day, for projects shot over weeks.',
};

/// Which part of a path inside a shoot is the camera folder for this layout.
int cameraIndexFor(String layout) => (layout == 'simple' || layout == 'days') ? 0 : 1;

/// ON AIR stops by itself after this long, in case someone forgets.
const onAirLimit = Duration(hours: 2);

/// Whether ON AIR should switch itself off now.
bool onAirShouldStop({
  required DateTime since,
  required DateTime now,
  required bool autoOff,
  required bool offOnCard,
  required bool cardsIn,
}) =>
    (autoOff && now.difference(since) >= onAirLimit) || (offOnCard && cardsIn);
