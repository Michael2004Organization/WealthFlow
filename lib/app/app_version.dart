/// Version shown in the app. The build workflow passes it with
/// `--dart-define=APP_VERSION=...`; local builds show "Entwicklung".
const appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: 'Entwicklung',
);
