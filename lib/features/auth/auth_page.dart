import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key});

  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _register = false;
  bool _obscure = true;
  bool _createInitialAdmin = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            final wide = viewport.maxWidth >= 860;
            final form = _buildForm(context, auth.isBusy, auth.error, wide);
            return SingleChildScrollView(
              padding: EdgeInsets.all(wide ? 32 : 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: viewport.maxHeight - (wide ? 64 : 32),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1000 : 460),
                    child: wide
                        ? IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Expanded(child: _HeroPanel()),
                                const SizedBox(width: 16),
                                Expanded(child: Card(child: form)),
                              ],
                            ),
                          )
                        : form,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, bool busy, String? error, bool wide) {
    final textTheme = Theme.of(context).textTheme;
    final muted = WealthColors.of(context).muted;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: wide ? 36 : 4,
        vertical: wide ? 36 : 8,
      ),
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!wide) ...[
                Row(
                  children: [
                    const AppLogo(size: 40),
                    const SizedBox(width: 12),
                    Text(
                      'WealthFlow',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
              ],
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Anmelden')),
                  ButtonSegment(value: true, label: Text('Registrieren')),
                ],
                selected: {_register},
                showSelectedIcon: false,
                onSelectionChanged: busy
                    ? null
                    : (value) {
                        ref.read(authControllerProvider.notifier).clearError();
                        setState(() => _register = value.single);
                      },
              ),
              const SizedBox(height: 28),
              Text(
                _register ? 'Konto erstellen' : 'Willkommen zurück',
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _register
                    ? 'Dein Konto liegt nur auf diesem Gerät. Das dauert '
                          'nur einen Moment.'
                    : 'Melde dich an, um deine Finanzen zu sehen.',
                style: textTheme.bodyMedium?.copyWith(color: muted),
              ),
              const SizedBox(height: 24),
              if (_register) ...[
                TextFormField(
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.name],
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 2
                      ? 'Bitte gib deinen Namen ein.'
                      : null,
                ),
                const SizedBox(height: 14),
                FutureBuilder<int>(
                  future: ref.read(databaseProvider).userCount(),
                  builder: (context, snapshot) => snapshot.data == 0
                      // A plain row instead of a list tile: list tiles
                      // misreport their height inside the wide layout.
                      ? InkWell(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusControl,
                          ),
                          onTap: () => setState(
                            () => _createInitialAdmin = !_createInitialAdmin,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Checkbox(
                                value: _createInitialAdmin,
                                onChanged: (value) => setState(
                                  () => _createInitialAdmin = value ?? false,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Erstes Konto als Administrator',
                                      ),
                                      Text(
                                        'Verwaltet später Benutzerrollen und '
                                        'gemeinsame Stammdaten.',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _emailController,
                autofocus: wide,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'E-Mail-Adresse',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
                validator: (value) => (value?.contains('@') ?? false)
                    ? null
                    : 'Ungültige E-Mail.',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _passwordController,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                autofillHints: [
                  _register
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                onFieldSubmitted: (_) => busy ? null : _submit(),
                onChanged: _register ? (_) => setState(() {}) : null,
                decoration: InputDecoration(
                  labelText: 'Passwort',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _obscure
                        ? 'Passwort anzeigen'
                        : 'Passwort verbergen',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) => _register && (value?.length ?? 0) < 10
                    ? 'Mindestens 10 Zeichen.'
                    : (value?.isEmpty ?? true)
                    ? 'Bitte gib dein Passwort ein.'
                    : null,
              ),
              if (_register) ...[
                const SizedBox(height: 10),
                _PasswordStrength(password: _passwordController.text),
              ],
              if (error != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              if (busy) ...[
                const SizedBox(height: 18),
                const LinearProgressIndicator(),
                const SizedBox(height: 6),
                Text(
                  _register
                      ? 'Passwort wird sicher verschlüsselt …'
                      : 'Passwort wird geprüft …',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: busy ? null : _submit,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _register
                            ? Icons.person_add_alt_1_rounded
                            : Icons.login_rounded,
                      ),
                label: Text(_register ? 'Konto erstellen' : 'Anmelden'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
              const SizedBox(height: 8),
              if (!_register)
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(
                      title: Text('Passwort vergessen'),
                      content: Text(
                        'Im lokalen Modus gibt es aus Sicherheitsgründen keine '
                        'Hintertür. Stelle ein verschlüsseltes Backup wieder her '
                        'oder lege ein neues lokales Profil an.',
                      ),
                    ),
                  ),
                  child: const Text('Passwort vergessen?'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final controller = ref.read(authControllerProvider.notifier);
    if (_register) {
      await controller.register(
        displayName: _nameController.text,
        email: _emailController.text,
        password: _passwordController.text,
        createInitialAdmin: _createInitialAdmin,
      );
    } else {
      await controller.login(_emailController.text, _passwordController.text);
    }
  }
}

/// Left side on wide screens: the petrol main tile of the cockpit.
class _HeroPanel extends StatelessWidget {
  const _HeroPanel();

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    Widget feature(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: colors.onHero.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            ),
            child: Icon(icon, size: 20, color: colors.onHero),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.titleSmall?.copyWith(
                    color: colors.onHero,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onHero.withValues(alpha: .78),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 560),
      padding: const EdgeInsets.all(36),
      decoration: BoxDecoration(
        color: colors.hero,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const AppLogo(size: 40),
              const SizedBox(width: 12),
              Text(
                'WealthFlow',
                style: textTheme.titleLarge?.copyWith(
                  color: colors.onHero,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Dein Geld.\nKlar im Blick.',
                style: textTheme.displaySmall?.copyWith(
                  color: colors.onHero,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 10),
              feature(
                Icons.lock_outline_rounded,
                'Lokal und verschlüsselt',
                'Deine Daten bleiben auf deinem Gerät oder deinem eigenen Server.',
              ),
              feature(
                Icons.space_dashboard_outlined,
                'Alles auf einer Startseite',
                'Konten, Depot, Haushalt und Fahrzeuge an einem Ort.',
              ),
              feature(
                Icons.bolt_rounded,
                'Schnell erfasst',
                'Eine Buchung wie „12,50 Bäcker“ ist in Sekunden eingetragen.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Simple guide while choosing a password: length and character mix.
class _PasswordStrength extends StatelessWidget {
  const _PasswordStrength({required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final checks = [
      password.length >= 10,
      password.length >= 14,
      RegExp(r'[0-9]').hasMatch(password) &&
          RegExp(r'[A-Za-zÄÖÜäöüß]').hasMatch(password),
      RegExp(r'[^A-Za-z0-9ÄÖÜäöüß]').hasMatch(password),
    ];
    final score = password.length < 10
        ? 0
        : checks.where((passed) => passed).length;
    final (label, color) = switch (score) {
      0 => ('Mindestens 10 Zeichen', colors.muted),
      1 || 2 => ('Ausreichend', colors.warning),
      3 => ('Gut', colors.income),
      _ => ('Sehr gut', colors.income),
    };
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: password.isEmpty ? 0 : (score + 1) / 5,
              minHeight: 6,
              color: color,
              backgroundColor: colors.border,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(fontSize: 12, color: color)),
      ],
    );
  }
}
