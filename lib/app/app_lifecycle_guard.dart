import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../core/security/device_security.dart';
import '../core/widgets/common_widgets.dart';
import 'app_lock_screen.dart';

/// Reacts to the app leaving and returning to the foreground while a user is
/// signed in. Belongs around the app's navigator, so the lock covers every
/// page and dialog.
class AppLifecycleGuard extends ConsumerStatefulWidget {
  const AppLifecycleGuard({required this.child, super.key});

  /// Default time in the background before the lock returns; the user can
  /// choose another one in the settings ([lockDelayProvider]).
  static const lockAfter = defaultLockDelay;

  final Widget child;

  @override
  ConsumerState<AppLifecycleGuard> createState() => _AppLifecycleGuardState();
}

class _AppLifecycleGuardState extends ConsumerState<AppLifecycleGuard> {
  late final AppLifecycleListener _listener;
  Timer? _midnight;
  DateTime? _hiddenAt;
  late bool _locked;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    _scheduleMidnight();
    unawaited(
      ref.read(screenProtectionProvider.future).then(applyScreenProtection),
    );
    // A freshly entered password counts as unlocking; a restored session
    // stays covered until the PIN check below has run.
    _locked = ref.read(authControllerProvider.notifier).sessionRestored;
    if (_locked) unawaited(_lockIfPinSet());
  }

  Future<void> _lockIfPinSet() async {
    final pin = await ref.read(appPinProvider.future);
    if (!mounted) return;
    setState(() => _locked = pin != null);
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _listener.dispose();
    super.dispose();
  }

  void _onShow() {
    final hiddenAt = _hiddenAt;
    _hiddenAt = null;
    if (hiddenAt != null &&
        !_locked &&
        DateTime.now().difference(hiddenAt) >=
            (ref.read(lockDelayProvider).valueOrNull ??
                AppLifecycleGuard.lockAfter)) {
      _locked = true;
      unawaited(_lockIfPinSet());
    }
    _applyDueEntries();
    _scheduleMidnight();
    // Fetch what other devices changed in the meantime.
    unawaited(ref.read(serverSyncProvider.notifier).syncNow());
  }

  /// Bookings dated today only reach the account balance once their day has
  /// come; an app left open overnight books them right after midnight.
  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1, 0, 0, 5);
    _midnight = Timer(next.difference(now), () {
      _applyDueEntries();
      _scheduleMidnight();
    });
  }

  void _applyDueEntries() {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    unawaited(ref.read(databaseProvider).applyDueLedgerEntries(userId));
  }

  void _onHide() {
    _hiddenAt ??= DateTime.now();
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    // The app may be closed in the background; write the data file now
    // instead of waiting for the bundled update.
    unawaited(ref.read(databaseProvider).flushPendingPersist(userId));
    unawaited(ref.read(serverSyncProvider.notifier).syncNow());
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the sync with the home server running while someone is signed in.
    ref.listen(serverSyncProvider, (_, _) {});
    // Loaded early so the chosen lock time is known when the app hides.
    ref.listen(lockDelayProvider, (_, _) {});
    // The app stays mounted underneath, so locking keeps its state.
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: _locked,
          child: ExcludeFocus(
            excluding: _locked,
            child: Offstage(offstage: _locked, child: widget.child),
          ),
        ),
        if (_locked)
          Positioned.fill(
            // The guard sits above the app's navigator; the PIN field needs
            // an overlay of its own.
            child: Overlay.wrap(
              child: AppLockScreen(
                onUnlocked: () => setState(() => _locked = false),
              ),
            ),
          ),
      ],
    );
  }
}

/// Sets the currency amounts are shown in and rebuilds [child] when it
/// changes.
class CurrencyScope extends ConsumerWidget {
  const CurrencyScope({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency =
        ref.watch(preferencesProvider).valueOrNull?.currency.toUpperCase() ??
        'EUR';
    moneyCurrency = currency;
    // Amounts are formatted with the standard currency; rebuild everything
    // below when it changes.
    return KeyedSubtree(key: ValueKey(currency), child: child);
  }
}
