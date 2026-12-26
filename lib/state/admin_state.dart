part of '../app_state.dart';

/// Server clear-out and sharing setup between Hopper computers (1.16).
mixin AdminState on ChangeNotifier {
  Settings get settings;

  /// The clear-out rules from the server (off until staff turn it on).
  ClearOutPolicy clearPolicy = ClearOutPolicy();
  ClearOut get clearOut => ClearOut(clearPolicy);

  /// Every shoot on the server, for the staff clear-out list (loaded on demand).
  List<Shoot> serverShoots = [];
  bool serverShootsLoading = false;

  Timer? _adminTimer;

  /// At start: say this computer is here, load the rules, and clear anything
  /// due (once a day, on any computer with clear-out on).
  void startAdmin() {
    unawaited(Future(() async {
      SharedSetup.register(settings);
      reloadClearPolicy();
      await _clearIfDue();
    }));
    _adminTimer?.cancel();
    _adminTimer = Timer.periodic(const Duration(hours: 3), (_) {
      SharedSetup.register(settings);
      reloadClearPolicy();
      unawaited(_clearIfDue());
    });
  }

  void reloadClearPolicy() {
    clearPolicy = ClearOutPolicy.load(settings.mainDestination);
    notifyListeners();
  }

  void saveClearPolicy(ClearOutPolicy p) {
    p.save(settings.mainDestination);
    clearPolicy = p;
    notifyListeners();
  }

  Future<void> loadServerShoots() async {
    if (serverShootsLoading) return;
    serverShootsLoading = true;
    notifyListeners();
    try {
      final list = await findShoots(settings.mainDestination, const []);
      for (final s in list) {
        await summarise(s);
      }
      serverShoots = list;
    } catch (_) {
    } finally {
      serverShootsLoading = false;
      notifyListeners();
    }
  }

  Future<void> _clearIfDue() async {
    if (!clearPolicy.on || settings.mainDestination.isEmpty) return;
    final now = DateTime.now();
    final today = '${now.year}-${now.month}-${now.day}';
    if (settings.lastClearOut == today) return;
    try {
      final shoots = await findShoots(settings.mainDestination, const []);
      ClearOut(clearPolicy).run(settings.mainDestination, shoots, now: now);
      settings.update((s) => s.lastClearOut = today);
    } catch (_) {}
  }

  void toggleKeep(String code) {
    final p = ClearOutPolicy.load(settings.mainDestination);
    p.keep.contains(code) ? p.keep.remove(code) : p.keep.add(code);
    saveClearPolicy(p);
  }
}
