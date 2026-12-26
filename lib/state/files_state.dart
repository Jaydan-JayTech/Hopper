part of '../app_state.dart';

/// Files and Migrate (1.15).
mixin FilesState on ChangeNotifier {
  Settings get settings;
  bool get isRoom;
  bool get isApprenticePc;
  bool get staffUnlocked;
  Future<List<Volume>> pluggedInDrives();

  /// Which tool is open over the start screen: null, 'files' or 'migrate'.
  String? tool;

  void openTool(String which) {
    tool = which;
    notifyListeners();
  }

  void closeTool() {
    if (migrateBusy) return; // stays open while it's running
    tool = null;
    notifyListeners();
  }

  /// Full access on apprenticeship and staff computers, and for staff with
  /// the PIN. Students on room computers get the student view.
  FileAccess get fileAccess => !isRoom || isApprenticePc || staffUnlocked ? FileAccess.full : FileAccess.student;

  Future<FileOps> fileOps() async => FileOps(
        access: fileAccess,
        serverFolder: settings.mainDestination,
        drives: await pluggedInDrives(),
      );

  Migration? migration;
  bool get migrateBusy => migration != null && migration!.running;

  /// A migration that didn't finish (from Settings), if there is one.
  MigrateJob? get unfinishedMigration {
    if (settings.migrateJob.isEmpty || migrateBusy) return null;
    try {
      return MigrateJob.fromJson(jsonDecode(settings.migrateJob));
    } catch (_) {
      return null;
    }
  }

  bool migrateNotNow = false;

  void migrateLater() {
    migrateNotNow = true;
    notifyListeners();
  }

  void forgetMigration() {
    settings.update((s) => s.migrateJob = '');
    notifyListeners();
  }

  /// Starts copying (or moving) and checking. Returns a problem, or null.
  Future<String?> startMigration(MigrateJob job) async {
    if (migrateBusy) return 'Something is already being copied.';
    final ops = await fileOps();
    if (!ops.allowed(job.dest) || job.sources.any((s) => !ops.allowed(s))) {
      return 'You can only copy between the places you can see here.';
    }
    final problem = Migration.problemWith(job);
    if (problem != null) return problem;
    final m = Migration(job, onChange: notifyListeners);
    migration = m;
    tool ??= 'migrate';
    settings.update((s) => s.migrateJob = jsonEncode(job.toJson()));
    migrateNotNow = false;
    notifyListeners();
    unawaited(m.run().then((_) {
      final secs = (m.finished!.difference(m.started!).inMilliseconds / 1000);
      settings.update((s) {
        // Finished: nothing to carry on. Stopped: kept, so it can carry on later.
        if (!m.cancelled) s.migrateJob = '';
        if (secs > 20 && m.totalBytes > 0) s.migrateSpeed = (m.copiedBytes / secs).round();
      });
      notifyListeners();
    }));
    return null;
  }

  void doneWithMigration() {
    if (migrateBusy) return;
    migration = null;
    notifyListeners();
  }

  /// About how long, from the last speed (or 100 MB/s if never measured).
  Duration migrateEstimate(int bytes) {
    final speed = settings.migrateSpeed > 0 ? settings.migrateSpeed : 100 * 1000 * 1000;
    return Duration(seconds: (bytes / speed).ceil());
  }
}
