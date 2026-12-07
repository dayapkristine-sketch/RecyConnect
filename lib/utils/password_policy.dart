/// One password rule for registration and for "Change password"
/// (PIT security item 5), so both screens accept and reject the same values.
const String kPasswordRuleText =
    'Use 8+ characters, one capital letter and one number';

/// Returns null when [value] is acceptable, otherwise the rule text.
String? validatePassword(String? value) {
  final v = value ?? '';
  if (v.length < 8 ||
      !v.contains(RegExp(r'[A-Z]')) ||
      !v.contains(RegExp(r'[0-9]'))) {
    return kPasswordRuleText;
  }
  return null;
}
