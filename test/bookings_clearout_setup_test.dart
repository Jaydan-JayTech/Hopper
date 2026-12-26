// Bookings, server clear-out and joining other computers (1.16).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/services/clear_out.dart';
import 'package:hopper/services/library.dart';
import 'package:hopper/services/room.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/services/shared_setup.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('bookings', () {
    test('every week and this-week-only both work, and save back the same', () {
      final wed = DateTime(2027, 1, 13); // a Wednesday
      final list = [
        RoomBooking(1, 10 * 60, 12 * 60, 'L3 Media Y1'),
        RoomBooking(3, 14 * 60, 16 * 60, 'L2 Creative', date: wed),
      ];
      final text = bookingsText(list, now: DateTime(2027, 1, 11));
      expect(text,
          'Mon 10:00-12:00 L3 Media Y1\n2027-01-13 14:00-16:00 L2 Creative');
      final back = parseBookings(text);
      expect(back.length, 2);
      expect(back[1].everyWeek, isFalse);
      // Wednesday 13th: booked. Wednesday 20th: free (it was this week only).
      expect(roomAvailability(text, DateTime(2027, 1, 13, 14, 30)).$1, isFalse);
      expect(roomAvailability(text, DateTime(2027, 1, 13, 14, 30)).$2,
          'Booked until 16:00 · L2 Creative');
      expect(roomAvailability(text, DateTime(2027, 1, 20, 14, 30)).$1, isTrue);
      expect(roomAvailability(text, DateTime(2027, 1, 18, 9)).$2,
          'Room free until 10:00');
    });

    test('old one-off bookings are tidied away after a week', () {
      final text = bookingsText([
        RoomBooking(3, 600, 700, 'Old', date: DateTime(2026, 12, 2)),
        RoomBooking(2, 600, 700, 'Weekly'),
      ], now: DateTime(2027, 1, 11));
      expect(text, 'Tue 10:00-11:40 Weekly');
    });

    test('Hopper Board’s old weekly lines still read the same', () {
      expect(
          parseBookings('Tue 10:00-12:00 Creative Media L2').single.weekday, 2);
    });
  });

  group('clear-out', () {
    late Directory tmp;
    late String server;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('hopper_clear_');
      server = p.join(tmp.path, 'Hopper');
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    Shoot shoot(String rel, DateTime date, String code,
        {bool apprentice = false}) {
      final path = p.join(server, rel);
      Directory(p.join(path, 'Video')).createSync(recursive: true);
      File(p.join(path, 'Video', 'C0001.MP4')).writeAsStringSync('x');
      return Shoot(
          path: path,
          date: date,
          code: code,
          title: '',
          preset: apprentice ? 'Apprenticeship' : 'Interview',
          course: 'L3 Media Y1');
    }

    test('off by default: nothing goes, no warnings', () {
      final c = ClearOut(ClearOutPolicy());
      final s = shoot('L3 Media Y1/Interview/2020-01-01 RED-FOX-10',
          DateTime(2020), 'RED-FOX-10');
      expect(c.leavesOn(s), isNull);
      expect(c.due([s], DateTime(2027)), isEmpty);
      expect(c.run(server, [s], now: DateTime(2027)), 0);
      expect(Directory(s.path).existsSync(), isTrue);
    });

    test(
        'old course shoots go to _Deleted; apprenticeships and kept shoots never do',
        () {
      final now = DateTime(2027, 1, 12);
      final old = shoot('L3 Media Y1/Interview/2026-01-02 RED-FOX-10',
          DateTime(2026, 1, 2), 'RED-FOX-10');
      final kept = shoot('L3 Media Y1/Interview/2026-01-05 BLUE-OWL-22',
          DateTime(2026, 1, 5), 'BLUE-OWL-22');
      final young = shoot('L3 Media Y1/Interview/2026-11-01 PINK-CAT-33',
          DateTime(2026, 11, 1), 'PINK-CAT-33');
      final app = shoot('Apprenticeships/Love is Love/2025-01-01 GOLD-BEE-44',
          DateTime(2025, 1, 1), 'GOLD-BEE-44',
          apprentice: true);
      final c = ClearOut(
          ClearOutPolicy(on: true, keepDays: 365, keep: {'BLUE-OWL-22'}));
      expect(c.leavesOn(app), isNull);
      expect(c.leavesOn(kept), isNull);
      expect(c.due([old, kept, young, app], now).map((e) => e.code),
          ['RED-FOX-10']);
      expect(c.run(server, [old, kept, young, app], now: now), 1);
      expect(Directory(old.path).existsSync(), isFalse);
      expect(
          File(p.join(server, '_Deleted', '2027-01-12', 'L3 Media Y1',
                  'Interview', '2026-01-02 RED-FOX-10', 'Video', 'C0001.MP4'))
              .existsSync(),
          isTrue);
      for (final s in [kept, young, app]) {
        expect(Directory(s.path).existsSync(), isTrue, reason: s.code);
      }
      // Running again (or on another computer) does nothing more.
      expect(c.run(server, [old, kept, young, app], now: now), 0);
    });

    test('students are warned in the last 2 weeks only', () {
      final s = shoot('L3 Media Y1/Interview/2026-01-20 RED-FOX-10',
          DateTime(2026, 1, 20), 'RED-FOX-10');
      final c = ClearOut(ClearOutPolicy(on: true, keepDays: 365, warnDays: 14));
      expect(c.leavesOn(s), DateTime(2027, 1, 20));
      expect(c.warning(s, DateTime(2027, 1, 1)), isNull);
      expect(c.warning(s, DateTime(2027, 1, 8)), DateTime(2027, 1, 20));
    });

    test('the rules are saved on the server for every computer', () {
      ClearOutPolicy(on: true, keepDays: 730, warnDays: 28, keep: {'A-B-01'})
          .save(server);
      final back = ClearOutPolicy.load(server);
      expect(back.on, isTrue);
      expect(back.keepDays, 730);
      expect(back.warnDays, 28);
      expect(back.keep, {'A-B-01'});
      expect(ClearOutPolicy.describe(730), '2 years');
    });

    test('preview counts this month and next month', () {
      final a = shoot('X/Interview/2026-01-03 RED-FOX-10', DateTime(2026, 1, 3),
          'RED-FOX-10')
        ..bytes = 5;
      final b = shoot('X/Interview/2026-02-10 RED-FOX-11',
          DateTime(2026, 2, 10), 'RED-FOX-11')
        ..bytes = 7;
      final (now, next, bytes) =
          ClearOut.preview([a, b], 365, {}, DateTime(2027, 1, 1));
      expect(now, 1);
      expect(next, 1);
      expect(bytes, 7);
    });

    test('Find my footage never lists _Deleted', () async {
      shoot('_Deleted/2027-01-12/2026-01-02 RED-FOX-10', DateTime(2026, 1, 2),
          'RED-FOX-10');
      shoot('2026-12-02 PINK-CAT-33', DateTime(2026, 12, 2), 'PINK-CAT-33');
      final found = await findShoots(server, const []);
      expect(found.map((e) => e.code), ['PINK-CAT-33']);
    });
  });

  group('join the other Hopper computers', () {
    late Directory tmp;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('hopper_join_');
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test(
        'a set-up computer is found, and its setup copied (PIN, courses, look)',
        () async {
      final server = p.join(tmp.path, 'server', 'Hopper');
      final stats = p.join(tmp.path, 'staff', 'Stats');
      Directory(server).createSync(recursive: true);
      final first = Settings();
      await first.load();
      first
        ..mainDestination = server
        ..statsFolder = stats
        ..setupDone = true
        ..deviceMode = 'room'
        ..roomName = 'Podcast Room'
        ..design = 'pro'
        ..courses = ['L3 Media Y1', 'L2 Creative']
        ..projects = ['Love is Love']
        ..staffPinHash = Settings.hashPin('2468');
      SharedSetup.register(first, id: 'PODCAST-MAC');
      SharedSetup.publish(first);

      // Nothing secret on the server itself.
      for (final f in Directory(p.join(server, '.hopper'))
          .listSync(recursive: true)
          .whereType<File>()) {
        expect(f.readAsStringSync(), isNot(contains(first.staffPinHash)),
            reason: f.path);
      }

      final found = SharedSetup.find(server, except: 'EDIT-PC');
      expect(found.computers.map((e) => e.name), ['Podcast Room']);
      expect(found.setup, isNotNull);

      final second = Settings();
      await second.load();
      SharedSetup.apply(found.setup!, second, statsFolder: found.statsFolder);
      expect(second.statsFolder, stats);
      expect(second.courses, ['L3 Media Y1', 'L2 Creative']);
      expect(second.projects, ['Love is Love']);
      expect(second.design, 'pro');
      expect(second.checkPin('2468'), isTrue);
    });

    test('no other computers: nothing found', () {
      final server = p.join(tmp.path, 'empty');
      Directory(server).createSync();
      final found = SharedSetup.find(server);
      expect(found.any, isFalse);
      expect(found.setup, isNull);
    });
  });
}
