import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class CheckoutAttempt {
  const CheckoutAttempt({
    required this.operationKey,
    required this.kind,
    required this.items,
    required this.payments,
    required this.discount,
    this.customerId,
    this.reason,
  });

  final String operationKey;
  final String kind;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> payments;
  final String discount;
  final String? customerId;
  final String? reason;
}

/// Keeps the exact request payload locally until the server confirms it.
/// Retrying this payload after an app restart is safe because the same
/// operation key is sent to the idempotent RPC.
class CheckoutAttemptStore {
  static const _storageKey = 'dhisme.pending_checkout_attempt.v1';

  Future<void> save({
    required String operationKey,
    required String kind,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> payments,
    required String discount,
    String? customerId,
    String? reason,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _storageKey,
        jsonEncode({
          'operation_key': operationKey,
          'kind': kind,
          'items': items,
          'payments': payments,
          'discount': discount,
          'customer_id': customerId,
          'reason': reason,
          'saved_at': DateTime.now().toUtc().toIso8601String(),
        }));
  }

  Future<CheckoutAttempt?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null) return null;
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return CheckoutAttempt(
        operationKey: map['operation_key'] as String,
        kind: map['kind'] as String,
        items: (map['items'] as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList(),
        payments: (map['payments'] as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList(),
        discount: map['discount'] as String,
        customerId: map['customer_id'] as String?,
        reason: map['reason'] as String?,
      );
    } catch (_) {
      await clear();
      return null;
    }
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}
