import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ParkedCart {
  const ParkedCart(
      {required this.id,
      required this.label,
      required this.items,
      required this.customerId,
      required this.discount,
      required this.createdAt});

  final String id;
  final String label;
  final List<Map<String, dynamic>> items;
  final String? customerId;
  final String discount;
  final String createdAt;
}

class ParkedCartStore {
  static const _key = 'dhisme.parked_carts.v1';

  Future<List<ParkedCart>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List).map((value) {
        final map = Map<String, dynamic>.from(value as Map);
        return ParkedCart(
          id: map['id'] as String,
          label: map['label'] as String,
          items: (map['items'] as List)
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList(),
          customerId: map['customer_id'] as String?,
          discount: map['discount'] as String,
          createdAt: map['created_at'] as String,
        );
      }).toList();
    } catch (_) {
      await clear();
      return const [];
    }
  }

  Future<void> save(
      {required String label,
      required List<Map<String, dynamic>> items,
      String? customerId,
      required String discount}) async {
    final carts = await list();
    final next = [
      ParkedCart(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        label: label.trim().isEmpty ? 'Parked cart' : label.trim(),
        items: items,
        customerId: customerId,
        discount: discount,
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      ...carts,
    ].take(20).toList();
    await _write(next);
  }

  Future<void> remove(String id) async {
    final carts = await list();
    await _write(carts.where((cart) => cart.id != id).toList());
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }

  Future<void> _write(List<ParkedCart> carts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key,
        jsonEncode(carts
            .map((cart) => {
                  'id': cart.id,
                  'label': cart.label,
                  'items': cart.items,
                  'customer_id': cart.customerId,
                  'discount': cart.discount,
                  'created_at': cart.createdAt,
                })
            .toList()));
  }
}
