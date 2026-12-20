import 'package:dhisme_pos/features/sales/screens/sales_history_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('summary counts only completed sales, not credit requests awaiting approval or cancelled sales', () {
    final summary = salesHistorySummary([
      {'status': 'completed', 'total_amount': 840.00},
      {'status': 'completed', 'total_amount': 823.20},
      {'status': 'draft', 'total_amount': 360.99},
      {'status': 'cancelled', 'total_amount': 500.00},
    ]);
    expect(summary.count, 2);
    expect(summary.total, closeTo(1663.20, 0.001));
  });

  test('a sale with no status counts, matching the Completed label on its tile', () {
    final summary = salesHistorySummary([
      {'status': null, 'total_amount': 100.00},
      {'total_amount': 50.00},
    ]);
    expect(summary.count, 2);
    expect(summary.total, closeTo(150.00, 0.001));
  });

  test('summary is zero when nothing is completed yet', () {
    final summary = salesHistorySummary([
      {'status': 'draft', 'total_amount': 360.99},
    ]);
    expect(summary.count, 0);
    expect(summary.total, 0);
  });
}
