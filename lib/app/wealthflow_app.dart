import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/auth_page.dart';
import 'app_lifecycle_guard.dart';
import 'app_shell.dart';
import 'app_theme.dart';

class WealthFlowApp extends ConsumerStatefulWidget {
  const WealthFlowApp({super.key});

  @override
  ConsumerState<WealthFlowApp> createState() => _WealthFlowAppState();
}

class _WealthFlowAppState extends ConsumerState<WealthFlowApp> {
  var _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    // Signing out starts over with a new navigator, so no page or dialog of
    // the user stays open above the login.
    ref.listen(authControllerProvider.select((auth) => auth.status), (
      previous,
      next,
    ) {
      if (previous == AuthStatus.signedIn && next != AuthStatus.signedIn) {
        setState(() => _navigator = GlobalKey<NavigatorState>());
      }
    });
    final auth = ref.watch(authControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final design = ref.watch(designProvider);
    return MaterialApp(
      navigatorKey: _navigator,
      title: 'WealthFlow',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(design),
      darkTheme: AppTheme.dark(design),
      themeMode: themeMode,
      locale: const Locale('de', 'DE'),
      supportedLocales: const [Locale('de', 'DE')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Around the navigator, so the lock also covers open dialogs.
      builder: (_, child) => auth.status == AuthStatus.signedIn
          ? AppLifecycleGuard(child: child!)
          : child!,
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        child: switch (auth.status) {
          AuthStatus.loading => const _AppLoading(key: ValueKey('loading')),
          AuthStatus.signedOut => const AuthPage(key: ValueKey('auth')),
          AuthStatus.signedIn => const CurrencyScope(
            key: ValueKey('shell'),
            child: AppShell(),
          ),
        },
      ),
    );
  }
}

class _AppLoading extends StatelessWidget {
  const _AppLoading({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Icon(
                  Icons.account_balance_wallet_rounded,
                  size: 38,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'WealthFlow',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              const Text('Sichere lokale Daten werden geladen …'),
              const SizedBox(height: 20),
              const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    ),
  );
}
