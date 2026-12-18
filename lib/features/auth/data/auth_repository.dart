import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/supabase_service.dart';
import '../../../core/utils/auth_identity.dart';
import '../../../core/utils/password_policy.dart';
import '../models/app_profile.dart';

class AuthRepository {
  Stream<AuthState> get authStateChanges => sb.auth.onAuthStateChange;
  bool get hasSession => sb.auth.currentSession != null;
  String? get currentUserId => sb.auth.currentUser?.id;
  Map<String, dynamic>? get currentUserMetadata => sb.auth.currentUser?.userMetadata;

  Future<void> signIn(String identifier, String password) async {
    final String resolvedEmail;
    try {
      resolvedEmail = AuthIdentity.resolveLoginEmail(identifier);
    } on FormatException catch (e) {
      throw AuthException(e.message);
    }
    await sb.auth.signInWithPassword(email: resolvedEmail, password: password);
  }

  Future<void> signOut() => sb.auth.signOut();

  Future<AppProfile?> currentProfile() async {
    if (sb.auth.currentUser == null) return null;
    final result = await sb.rpc('get_my_profile_v2');
    if (result == null) return null;
    return AppProfile.fromMap(Map<String, dynamic>.from(result as Map));
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
    required String storeName,
    String? phone,
    String? storePhone,
    String? storeAddress,
  }) {
    _enforceNotReservedEmail(email);
    _enforcePasswordPolicy(password);
    return sb.auth.signUp(
      email: email.trim(),
      password: password,
      data: {
        'full_name': fullName.trim(),
        'store_name': storeName.trim(),
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        if (storePhone != null && storePhone.trim().isNotEmpty) 'store_phone': storePhone.trim(),
        if (storeAddress != null && storeAddress.trim().isNotEmpty) 'store_address': storeAddress.trim(),
        'signup_type': 'owner',
      },
    );
  }

  Future<void> registerOwner({
    required String fullName,
    required String storeName,
    String? phone,
    String? storePhone,
    String? storeAddress,
  }) =>
      sb.rpc('register_owner', params: {
        'p_full_name': fullName,
        'p_store_name': storeName,
        'p_phone': phone,
        'p_store_phone': storePhone,
        'p_store_address': storeAddress,
      });

  Future<AuthResponse> signUpEmployee({
    required String email,
    required String password,
    required String fullName,
    required String inviteCode,
    String? phone,
  }) {
    _enforceNotReservedEmail(email);
    _enforcePasswordPolicy(password);
    return sb.auth.signUp(
      email: email.trim(),
      password: password,
      data: {
        'full_name': fullName.trim(),
        'invite_code': inviteCode.trim().toUpperCase(),
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        'signup_type': 'employee',
      },
    );
  }

  Future<void> registerWithInvite({
    required String fullName,
    required String inviteCode,
    String? phone,
  }) =>
      sb.rpc('register_with_invite', params: {
        'p_full_name': fullName,
        'p_invite_code': inviteCode,
        'p_phone': phone,
      });

  /// Calls the `admin-reset-password` Edge Function (requires active `super_admin` JWT).
  /// Returns `true` if existing sessions were revoked.
  Future<bool> adminResetPassword({
    required String targetUserId,
    required String newPassword,
  }) async {
    _enforcePasswordPolicy(newPassword);

    try {
      final response = await sb.functions.invoke(
        'admin-reset-password',
        body: {
          'target_user_id': targetUserId,
          'new_password': newPassword,
        },
      );

      final data = response.data;
      final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};

      if (response.status >= 400 || map['ok'] == false) {
        final errorMessage = map['error'] as String? ?? 'Could not reset password.';
        throw AuthException(errorMessage, statusCode: response.status.toString());
      }

      return map['sessions_revoked'] as bool? ?? false;
    } on FunctionException catch (e) {
      final details = e.details;
      final errorMessage = details is Map && details['error'] is String
          ? details['error'] as String
          : (e.reasonPhrase ?? 'Could not reset password.');
      throw AuthException(errorMessage, statusCode: e.status.toString());
    }
  }

  void _enforceNotReservedEmail(String email) {
    if (!AuthIdentity.isReservedInternalEmail(email)) return;
    throw const AuthException(
      'This email domain is reserved for internal administrator accounts.',
    );
  }

  void _enforcePasswordPolicy(String password) {
    final issue = PasswordPolicy.validate(password);
    if (issue == null) return;
    throw const AuthException(
      'Password policy requires at least 12 characters with uppercase, lowercase, a number, and a symbol.',
    );
  }
}
