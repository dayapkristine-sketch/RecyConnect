import 'package:application_recyconnect/utils/password_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accepts 8+ characters with a capital letter and a number', () {
    expect(validatePassword('Recycle2026'), isNull);
  });

  test('rejects short, no-capital and no-number passwords', () {
    expect(validatePassword('Ab1'), kPasswordRuleText);
    expect(validatePassword('recycle2026'), kPasswordRuleText);
    expect(validatePassword('RecycleNow'), kPasswordRuleText);
    expect(validatePassword(null), kPasswordRuleText);
  });
}
