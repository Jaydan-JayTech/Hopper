// Checks for the logic that has to be right: shoot codes, folder names,
// layouts, bookings and version numbers. GitHub runs these on every upload.
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/services/find.dart';
import 'package:hopper/services/library.dart';
import 'package:hopper/services/planner.dart';
import 'package:hopper/services/room.dart';
import 'package:hopper/services/settings.dart';
import 'package:hopper/services/updater.dart';

void main() {
  group('shoot codes', () {
    test('look like COLOUR-ANIMAL-NN and use the keypad words', () {
      for (var i = 0; i < 500; i++) {
        final code = newShootCode();
        final parts = code.split('-');
        expect(parts.length, 3, reason: code);
        expect(codeColours.contains(parts[0]), isTrue, reason: code);
        expect(codeWords.contains(parts[1]), isTrue, reason: code);
        final n = int.parse(parts[2]);
        expect(n >= 10 && n <= 99, isTrue, reason: code);
      }
    });

    test('every colour and animal has a picture or swatch', () {
      for (final c in codeColours) {
        expect(codeColourValues.containsKey(c), isTrue, reason: c);
      }
      for (final w in codeWords) {
        expect(codeWordIcons.containsKey(w), isTrue, reason: w);
      }
    });

    test('8 colours x 12 animals x 90 numbers', () {
      expect(codeColours.length * codeWords.length * 90, 8640);
    });
  });

  group('shoot folder names', () {
    test('date, code and title', () {
      final m = shootFolderRe.firstMatch('2026-12-11 PINK-BEE-26 - Lunch Break')!;
      expect(m.group(1), '2026');
      expect(m.group(4), 'PINK-BEE-26');
      expect(m.group(5), 'Lunch Break');
    });

    test('no title', () {
      final m = shootFolderRe.firstMatch('2026-12-11 YELLOW-BEE-14')!;
      expect(m.group(4), 'YELLOW-BEE-14');
      expect(m.group(5), isNull);
    });

    test('By day layout prefix', () {
      final m = shootFolderRe.firstMatch('Day 3 - 2026-12-11 RED-FOX-42 - Interview')!;
      expect(m.group(4), 'RED-FOX-42');
      expect(m.group(5), 'Interview');
    });

    test('ignores other folders', () {
      expect(shootFolderRe.hasMatch('Cam A - Sony A7 IV'), isFalse);
      expect(shootFolderRe.hasMatch('_Hopper Reports'), isFalse);
      expect(shootFolderRe.hasMatch('2026-12-11 notes'), isFalse);
    });
  });

  group('camera folders', () {
    test('found whatever the layout', () {
      expect(cameraOf(['Cam A - Sony', 'C0001.MP4']), 'Cam A - Sony'); // Simple
      expect(cameraOf(['Video', 'Cam A - Sony', 'C0001.MP4']), 'Cam A - Sony'); // Sorted by type
      expect(cameraOf(['01 Footage', 'Cam B - Canon', 'MVI_1.MP4']), 'Cam B - Canon'); // Editor-ready
      expect(cameraOf(['Photos', 'Cam B', 'RAW', 'IMG_1.CR3']), 'Cam B');
      expect(cameraOf(['C0001.MP4']), ''); // loose file
    });

    test('camera index for each layout', () {
      expect(cameraIndexFor('simple'), 0);
      expect(cameraIndexFor('days'), 0);
      expect(cameraIndexFor('organised'), 1);
      expect(cameraIndexFor('editor'), 1);
    });

    test('every layout has a name and a description', () {
      for (final l in ['simple', 'organised', 'editor', 'days']) {
        expect(layoutNames.containsKey(l), isTrue, reason: l);
        expect(layoutDescriptions.containsKey(l), isTrue, reason: l);
      }
    });
  });

  group('room bookings', () {
    const bookings = 'Mon 15:00-17:00 L3 Media Y1\nTue 09:00-12:00';
    final monday10 = DateTime(2026, 12, 14, 10, 0); // a Monday

    test('free before a booking', () {
      expect(roomAvailability(bookings, monday10), (true, 'Room free until 15:00'));
      expect(nextBookingLabel(bookings, monday10), 'L3 Media Y1');
    });

    test('booked during a booking', () {
      expect(roomAvailability(bookings, DateTime(2026, 12, 14, 15, 30)), (false, 'Booked until 17:00 · L3 Media Y1'));
    });

    test('free all day when nothing is booked', () {
      expect(roomAvailability(bookings, DateTime(2026, 12, 16, 10, 0)), (true, 'Room free'));
    });

    test('bad lines are ignored', () {
      expect(parseBookings('nonsense\nMon 17:00-15:00 backwards').isEmpty, isTrue);
    });
  });

  group('updates', () {
    test('version numbers compare properly', () {
      expect(Updater.isNewer('v1.7.0', '1.6.0'), isTrue);
      expect(Updater.isNewer('1.10.0', '1.9.0'), isTrue);
      expect(Updater.isNewer('1.6.0', '1.7.0'), isFalse);
      expect(Updater.isNewer('1.7.0', '1.7.0'), isFalse);
    });
  });

  group('take it home', () {
    test('folder names are safe on Windows and Mac', () {
      expect(safeFolder('Lunch: Break/2?'), 'Lunch- Break-2-');
    });

    test('checks there is room (with a little spare)', () {
      final place = TakePlace('SSD', 'E:', 'E:\\', 10 * 1024 * 1024 * 1024, 100 * 1024 * 1024 * 1024, 'E:\\');
      expect(place.fits(5 * 1024 * 1024 * 1024), isTrue);
      expect(place.fits(10 * 1024 * 1024 * 1024), isFalse);
      expect(place.used, closeTo(0.9, 0.001));
    });
  });

  group('safe names (security)', () {
    test('".." and dot-only names can\'t step outside a folder', () {
      expect(safeName('..'), '');
      expect(safeName('.'), '');
      expect(safeName('../..'), '..-'); // slash replaced, trailing dots dropped
      expect(safeName('a/../b'), 'a-..-b');
    });

    test('Windows-safe: no separators, trailing dots or reserved names', () {
      expect(safeName('Cam A.'), 'Cam A');
      expect(safeName('  Lunch   Break  '), 'Lunch Break');
      expect(safeName(r'a\b:c*d'), 'a-b-c-d');
      expect(safeName('CON'), '_CON');
      expect(safeName('com1'), '_com1');
    });

    test('long names are cut to 64 characters', () {
      expect(safeName('x' * 200).length, 64);
    });
  });

  group('staff PIN (security)', () {
    test('hashes are salted, so the same PIN never looks the same twice', () {
      final a = Settings.hashPin('1234');
      final b = Settings.hashPin('1234');
      expect(a.startsWith(r'pbkdf2$'), isTrue);
      expect(a == b, isFalse);
      expect(a.contains('1234'), isFalse);
    });
  });

  group('going back to an older version', () {
    test('the PIN can be saved in the old format older versions read', () {
      expect(Settings.legacyPinHash('1234'), 'dcccb670939193052cd69c090ebf829d08711fcba22f7ae9d7fc0fec263858a7');
    });
  });
}
