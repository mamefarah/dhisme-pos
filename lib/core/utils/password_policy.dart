enum PasswordPolicyIssue {
  tooShort,
  missingUppercase,
  missingLowercase,
  missingDigit,
  missingSymbol,
}

class PasswordPolicy {
  const PasswordPolicy._();

  static const int minimumLength = 12;

  // Supabase Auth's "symbols" requirement accepts only these characters; any
  // other symbol would pass here and then be rejected by the server.
  static const String _symbols = r'''!@#$%^&*()_+-=[]{};'\:"|<>?,./`~''';

  static PasswordPolicyIssue? validate(String value) {
    if (value.length < minimumLength) return PasswordPolicyIssue.tooShort;
    if (!RegExp(r'[A-Z]').hasMatch(value)) return PasswordPolicyIssue.missingUppercase;
    if (!RegExp(r'[a-z]').hasMatch(value)) return PasswordPolicyIssue.missingLowercase;
    if (!RegExp(r'[0-9]').hasMatch(value)) return PasswordPolicyIssue.missingDigit;
    if (!value.split('').any(_symbols.contains)) return PasswordPolicyIssue.missingSymbol;
    return null;
  }
}
