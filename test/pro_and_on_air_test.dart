// Checks for 1.9: the Pro design's outlines and ON AIR's rules.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/services/room.dart';
import 'package:hopper/services/stats_store.dart';
import 'package:hopper/theme.dart';

void main() {
  group('ON AIR turns itself off', () {
    final since = DateTime(2026, 12, 13, 14, 0);

    test('stays on while recording', () {
      expect(
        onAirShouldStop(since: since, now: since.add(const Duration(minutes: 40)), autoOff: true, offOnCard: true, cardsIn: false),
        isFalse,
      );
    });

    test('after 2 hours, if that is switched on', () {
      final later = since.add(onAirLimit);
      expect(onAirShouldStop(since: since, now: later, autoOff: true, offOnCard: false, cardsIn: false), isTrue);
      expect(onAirShouldStop(since: since, now: later, autoOff: false, offOnCard: false, cardsIn: false), isFalse);
    });

    test('when a card goes in, if that is switched on', () {
      expect(onAirShouldStop(since: since, now: since, autoOff: false, offOnCard: true, cardsIn: true), isTrue);
      expect(onAirShouldStop(since: since, now: since, autoOff: false, offOnCard: false, cardsIn: true), isFalse);
    });
  });

  group('room status for Hopper Board', () {
    test('on air, bookings and room type survive a round trip', () {
      final s = RoomStatus(
        room: 'Podcast Room',
        state: 'idle',
        updated: DateTime(2026, 12, 13, 14, 32),
        onAirSince: DateTime(2026, 12, 13, 14, 8),
        bookings: 'Sun 15:00-17:00 L3 Media Y2',
        roomType: 'ingest',
      );
      final back = RoomStatus.fromJson(s.toJson())!;
      expect(back.onAir, isTrue);
      expect(back.onAirSince, DateTime(2026, 12, 13, 14, 8));
      expect(back.bookings, 'Sun 15:00-17:00 L3 Media Y2');
      expect(back.roomType, 'ingest');
    });

    test('files from older Hopper versions (no on-air fields) still read as off air', () {
      final back = RoomStatus.fromJson({'room': 'Media Room 2', 'state': 'copying', 'updated': '2026-12-13T14:32:00', 'progress': 0.4})!;
      expect(back.onAir, isFalse);
      expect(back.bookings, '');
    });

    test('off air never writes a start time', () {
      final j = RoomStatus(room: 'Studio', state: 'idle', updated: DateTime(2026)).toJson();
      expect(j['onAir'], isFalse);
      expect(j.containsKey('onAirSince'), isFalse);
    });
  });

  group('Pro design outlines', () {
    test('Classic keeps the chunky ink outlines', () {
      const c = HopperColors.light;
      expect(c.border(3).top.width, 3);
      expect(c.border(3).top.color, c.ink);
    });

    test('Pro uses thin grey outlines, and thin orange for emphasis', () {
      const c = HopperColors.proDark;
      expect(c.pro, isTrue);
      expect(c.border(2).top.width, 1);
      expect(c.border(2).top.color, c.edge);
      expect(c.border(3).top.color, c.accent);
      expect(c.side(3).width, 2);
    });

    test('Pro has no hard drop shadow', () {
      expect(HopperColors.proDark.shadow.a, 0);
    });

    test('Pro text is readable on its background (WCAG AA 4.5:1)', () {
      const c = HopperColors.proDark;
      double contrast(Color a, Color b) {
        final la = a.computeLuminance(), lb = b.computeLuminance();
        final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
        return (hi + 0.05) / (lo + 0.05);
      }

      for (final text in [c.ink, c.soft, c.muted]) {
        expect(contrast(text, c.bg), greaterThanOrEqualTo(4.5));
        expect(contrast(text, c.panel), greaterThanOrEqualTo(4.5));
      }
    });
  });
}
