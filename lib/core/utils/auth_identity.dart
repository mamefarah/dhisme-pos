/// Helpers for mapping username-only logins to synthetic internal emails
/// hidden from the UI.
///
/// Format: `<username>@local.dhisme.pos`
/// Must stay in sync with `profiles_username_check` in migration 039.
class AuthIdentity {
  const AuthIdentity._();

  static const String internalDomain = 'local.dhisme.pos';
  static const String internalDomainSuffix = '@$internalDomain';

  static final RegExp _usernameRegex = RegExp(r'^[a-z0-9][a-z0-9._-]{2,31}$');

  static String normalizeUsername(String value) => value.trim().toLowerCase();

  static bool isValidUsername(String value) =>
      _usernameRegex.hasMatch(normalizeUsername(value));

  static bool isReservedInternalEmail(String email) {
    final normalized = email.trim().toLowerCase();
    return normalized.endsWith(internalDomainSuffix);
  }

  /// Converts a validated username to its synthetic internal email.
  /// Throws [FormatException] if [username] is invalid.
  static String toInternalEmail(String username) {
    final normalized = normalizeUsername(username);
    if (!_usernameRegex.hasMatch(normalized)) {
      throw const FormatException(
        'Username must be 3-32 characters using lowercase letters, digits, dots, underscores, or hyphens, starting with a letter or digit.',
      );
    }
    return '$normalized$internalDomainSuffix';
  }

  /// Resolves a login identifier entered by the user:
  /// - Contains `@` -> treated as a regular email (trimmed).
  /// - No `@` -> validated as a username and mapped to `<username>@local.dhisme.pos`.
  static String resolveLoginEmail(String identifier) {
    final trimmed = identifier.trim();
    if (trimmed.contains('@')) return trimmed;
    return toInternalEmail(trimmed);
  }
}
