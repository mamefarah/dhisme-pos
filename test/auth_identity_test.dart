import 'package:dhisme_pos/core/utils/auth_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthIdentity', () {
    test('normalizes and converts valid usernames to synthetic internal emails', () {
      expect(
        AuthIdentity.toInternalEmail('  Super.Admin_01 '),
        'super.admin_01@local.dhisme.pos',
      );
      expect(
        AuthIdentity.resolveLoginEmail('root-admin'),
        'root-admin@local.dhisme.pos',
      );
    });

    test('passes regular emails through unchanged (trimmed)', () {
      expect(
        AuthIdentity.resolveLoginEmail('  owner@example.com  '),
        'owner@example.com',
      );
    });

    test('rejects invalid usernames', () {
      expect(AuthIdentity.isValidUsername('ab'), isFalse);
      expect(AuthIdentity.isValidUsername('-badstart'), isFalse);
      expect(AuthIdentity.isValidUsername('.badstart'), isFalse);
      expect(AuthIdentity.isValidUsername('has space'), isFalse);
      expect(AuthIdentity.isValidUsername('bad!char'), isFalse);
      expect(AuthIdentity.isValidUsername('a' * 33), isFalse);
      expect(() => AuthIdentity.toInternalEmail('ab'), throwsFormatException);
    });

    test('detects reserved internal email domain case-insensitively', () {
      expect(
        AuthIdentity.isReservedInternalEmail('admin@local.dhisme.pos'),
        isTrue,
      );
      expect(
        AuthIdentity.isReservedInternalEmail('ADMIN@LOCAL.DHISME.POS '),
        isTrue,
      );
      expect(
        AuthIdentity.isReservedInternalEmail('owner@dhisme.pos'),
        isFalse,
      );
      expect(
        AuthIdentity.isReservedInternalEmail('owner@example.com'),
        isFalse,
      );
    });
  });
}
