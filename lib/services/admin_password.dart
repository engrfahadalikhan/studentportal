import 'login_store.dart';

/// Built-in admin password. It is NOT in the source code: it is given at build
/// time from the local, git-ignored secrets.json:
///
///   flutter build apk --release --dart-define-from-file=secrets.json
///
/// A build without it has no built-in admin password at all: only a password
/// the admin set on the device (Change password) works, and an empty password
/// never unlocks anything.
const String kDefaultAdminPassword = String.fromEnvironment('ADMIN_PASSWORD');

/// The admin password that works right now: the admin's own (changed) password,
/// else the built-in one. Empty means none is set.
String expectedAdminPassword() =>
    LoginStore.instance.passwordOverride('admin') ?? kDefaultAdminPassword;

/// True only when [typed] matches a non-empty admin password.
bool isAdminPassword(String typed) {
  final want = expectedAdminPassword();
  return want.isNotEmpty && typed == want;
}

/// Same check against the built-in password only (apps without logins).
bool isBuiltInAdminPassword(String typed) =>
    kDefaultAdminPassword.isNotEmpty && typed == kDefaultAdminPassword;
