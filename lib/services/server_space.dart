// How full the footage drive is, and roughly when it will be full.
import 'stats_store.dart';

/// Students start seeing a "getting full" note from here.
const spaceWarnAt = 0.85;

/// How used the drive is, 0 to 1. Null if it couldn't be read.
double? usedFraction(int free, int total) =>
    total <= 0 ? null : ((total - free) / total).clamp(0.0, 1.0);

/// True when students should see the "server is getting full" note.
bool spaceIsGettingFull(int free, int total) =>
    (usedFraction(free, total) ?? 0) >= spaceWarnAt;

class SpaceForecast {
  SpaceForecast(
      {required this.used,
      required this.weeklyBytes,
      required this.weeksLeft,
      required this.biggest});

  /// 0 to 1.
  final double used;

  /// Average footage copied per week over the last 4 weeks.
  final int weeklyBytes;

  /// About how many weeks until full at that rate. Null if nothing's been copied.
  final int? weeksLeft;

  /// The courses/projects that copied the most in the last 4 weeks, biggest first.
  final List<(String, int)> biggest;
}

SpaceForecast spaceForecast(
    {required int free,
    required int total,
    required List<OffloadRecord> records,
    required DateTime now}) {
  final since = now.subtract(const Duration(days: 28));
  final recent = records.where((r) => r.time.isAfter(since)).toList();
  final bytes = recent.fold(0, (a, r) => a + r.bytes);
  final weekly = bytes ~/ 4;
  final byGroup = <String, int>{};
  for (final r in recent) {
    final g = r.course.isEmpty ? 'No course' : r.course;
    byGroup[g] = (byGroup[g] ?? 0) + r.bytes;
  }
  final biggest = byGroup.entries.map((e) => (e.key, e.value)).toList()
    ..sort((a, b) => b.$2.compareTo(a.$2));
  return SpaceForecast(
    used: usedFraction(free, total) ?? 0,
    weeklyBytes: weekly,
    weeksLeft: weekly <= 0 ? null : free ~/ weekly,
    biggest: biggest.take(3).toList(),
  );
}
