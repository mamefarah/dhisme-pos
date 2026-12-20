import 'package:dhisme_pos/features/dashboard/data/dashboard_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final responses = <String, Map<String, dynamic>>{
    'dashboard_stats': {
      'scope': 'store',
      'today_sales': 10822.95,
      'today_cash': 5423.20,
      'pending_approvals': 1,
      'low_stock_items': 1,
      'customer_debt': 250.00,
    },
    'owner_dashboard_v2': {
      'daily': {'net_sales': 10822.95},
      'weekly': {'net_sales': 10822.95},
      'quality_flags': {'unmatched_bank_or_mobile_payments': 14},
    },
  };

  test('owner stats include today totals and attention counts', () async {
    final called = <String>[];
    final repo = DashboardRepository(rpc: (name) async {
      called.add(name);
      return responses[name];
    });

    final stats = await repo.stats(ownerMode: true);

    expect(called, containsAll(['dashboard_stats', 'owner_dashboard_v2']));
    expect(stats['today_sales'], 10822.95);
    expect(stats['pending_approvals'], 1);
    expect(stats['low_stock_items'], 1);
    expect(stats['customer_debt'], 250.00);
    expect((stats['daily'] as Map)['net_sales'], 10822.95);
    expect(stats['quality_flags'], isNotNull);
  });

  test('seller and manager stats only call dashboard_stats', () async {
    final called = <String>[];
    final repo = DashboardRepository(rpc: (name) async {
      called.add(name);
      return responses[name];
    });

    final stats = await repo.stats();

    expect(called, ['dashboard_stats']);
    expect(stats['today_sales'], 10822.95);
  });
}
