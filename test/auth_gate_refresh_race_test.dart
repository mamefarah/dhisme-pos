import 'dart:async';

import 'package:dhisme_pos/features/auth/data/auth_repository.dart';
import 'package:dhisme_pos/features/auth/models/app_profile.dart';
import 'package:dhisme_pos/features/auth/screens/auth_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Reproduces opening the app after the access token expired: the first
// profile request still carries the old token and fails slowly, while the
// token refresh triggers a second request that succeeds first.
class _RacingAuth extends AuthRepository {
  final events = StreamController<AuthState>.broadcast();
  final staleRequest = Completer<AppProfile?>();
  int calls = 0;

  @override
  Stream<AuthState> get authStateChanges => events.stream;

  @override
  bool get hasSession => true;

  @override
  String? get currentUserId => 'u-1';

  @override
  Future<AppProfile?> currentProfile() {
    calls++;
    if (calls == 1) return staleRequest.future;
    return Future.value(const AppProfile(id: 'u-1', storeId: 's-1', fullName: 'Test Seller', role: 'seller', isActive: false));
  }
}

void main() {
  testWidgets('a stale failed profile load does not replace a newer success', (tester) async {
    final auth = _RacingAuth();
    await tester.pumpWidget(MaterialApp(home: AuthGate(repository: auth)));

    auth.events.add(const AuthState(AuthChangeEvent.tokenRefreshed, null));
    await tester.pumpAndSettle();
    expect(find.text('Account Deactivated'), findsOneWidget, reason: 'the refreshed request loaded the profile');

    auth.staleRequest.completeError(Exception('JWT expired (401)'));
    await tester.pumpAndSettle();

    expect(find.text('Sign-in Error'), findsNothing);
    expect(find.text('Account Deactivated'), findsOneWidget);
  });
}
