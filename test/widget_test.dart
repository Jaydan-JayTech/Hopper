import 'package:flutter_test/flutter_test.dart';
import 'package:hopper/services/planner.dart';
import 'package:hopper/services/system.dart';

void main() {
  test('safe folder names', () {
    expect(safeName('Open: Day / 2'), 'Open- Day - 2');
  });

  test('date format', () {
    expect(formatDate(DateTime(2026, 12, 9), 'DD-MM-YYYY'), '09-12-2026');
  });

  test('bytes', () {
    expect(formatBytes(46200000000), '46.2 GB');
  });
}
