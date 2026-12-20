import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/core/widgets/product_photo.dart';
import 'package:dhisme_pos/features/approvals/data/approval_repository.dart';
import 'package:dhisme_pos/features/dashboard/screens/dashboard_screen.dart';
import 'package:dhisme_pos/features/dashboard/screens/owner_home_screen.dart';
import 'package:dhisme_pos/features/products/models/product.dart';
import 'package:dhisme_pos/features/products/screens/products_screen.dart';
import 'package:dhisme_pos/features/reports/data/reports_repository.dart';
import 'package:dhisme_pos/features/reports/screens/reports_screen.dart';
import 'package:dhisme_pos/features/sales/screens/pos_screen.dart';
import 'package:dhisme_pos/features/sales/screens/sales_history_screen.dart';
import 'package:dhisme_pos/features/suppliers/screens/suppliers_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview/demo_data.dart';
import 'preview/fakes.dart';
import 'preview/harness.dart';

Widget _app(Widget home) => MaterialApp(theme: withAndroid(AppTheme.light()), home: home);

class _CountingProducts extends FakeProductRepository {
  _CountingProducts() : super(demoProducts, demoCategories);
  int calls = 0;

  @override
  Future<List<Product>> listProducts({String? search}) {
    calls++;
    return super.listProducts(search: search);
  }
}

class _FakeReports extends ReportsRepository {
  _FakeReports({required this.hasCost, this.count = 4});
  final bool hasCost;
  final int count;

  @override
  Future<Map<String, dynamic>> salesSummary({DateTime? from, DateTime? to}) async =>
      {'total': 12000.0, 'count': count, 'cash': 8000.0, 'bank': 0.0, 'mobile_money': 4000.0, 'credit': 0.0};

  @override
  Future<Map<String, dynamic>> profitSummary({DateTime? from, DateTime? to}) async =>
      {'total_revenue': 12000.0, 'total_cost': 9000.0, 'gross_profit': 3000.0, 'has_cost_data': hasCost};

  @override
  Future<List<Map<String, dynamic>>> topProducts({DateTime? from, DateTime? to, int limit = 10}) async => const [];
}

class _FakeApprovals extends ApprovalRepository {
  _FakeApprovals(this.count);
  final int count;

  @override
  Future<int> pendingCount() async => count;
}

void main() {
  setUpAll(loadAndroidFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('en');
  });

  group('inventory', () {
    testWidgets('the restock list contains everything the dashboard counts', (tester) async {
      configurePhone(tester);
      final serverCount = demoProducts.where((p) => p.currentStock <= p.minimumStock).length;
      await tester.pumpWidget(_app(ProductsScreen(
          profile: demoOwner, initialFilter: StockFilter.lowStock, repository: _CountingProducts())));
      await tester.pumpAndSettle();
      expect(serverCount, 2);
      expect(find.text('PVC Pipe 4 in'), findsOneWidget, reason: 'out of stock is part of the dashboard count');
      expect(find.text('Roofing Sheet 3 m'), findsOneWidget);
      expect(find.byType(ProductPhoto), findsNWidgets(serverCount));
    });

    testWidgets('typing a search does not reload the catalogue', (tester) async {
      configurePhone(tester);
      final repo = _CountingProducts();
      await tester.pumpWidget(_app(ProductsScreen(profile: demoOwner, repository: repo)));
      await tester.pumpAndSettle();
      for (final text in ['c', 'ce', 'cem', 'ceme', 'cement']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(repo.calls, 1);
      expect(find.text('Portland Cement 42.5 (50 kg)'), findsOneWidget);
      expect(find.text('Hollow Block 15 cm'), findsNothing);
      await tester.enterText(find.byType(TextField), 'CEM-425');
      await tester.pumpAndSettle();
      expect(find.text('Portland Cement 42.5 (50 kg)'), findsOneWidget, reason: 'SKU search still works');
    });

    testWidgets('owner sees an Add product button, seller does not', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(ProductsScreen(profile: demoOwner, repository: _CountingProducts())));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FloatingActionButton, 'Add product'), findsOneWidget);
      await tester.pumpWidget(_app(ProductsScreen(profile: demoSeller, repository: _CountingProducts())));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('stock filter chips are 48dp tap targets', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(ProductsScreen(profile: demoOwner, repository: _CountingProducts())));
      await tester.pumpAndSettle();
      for (final label in ['All', 'In Stock', 'Low or out', 'Out of Stock']) {
        final size = tester.getSize(find.ancestor(of: find.text(label), matching: find.byType(ChoiceChip)));
        expect(size.height, greaterThanOrEqualTo(48), reason: label);
      }
    });
  });

  group('reports', () {
    for (final lang in ['en', 'so']) {
      testWidgets('period chips are tappable and labelled ($lang)', (tester) async {
        await AppLanguage.instance.setLanguage(lang);
        configurePhone(tester);
        await tester.pumpWidget(_app(ReportsScreen(profile: demoOwner, repository: _FakeReports(hasCost: true))));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(find.text('Mobile Money'), findsNothing);
        expect(find.text(lang == 'so' ? 'Lacagta dhijitaalka' : 'Mobile money'), findsOneWidget);
      });
    }

    testWidgets('missing cost data is explained instead of hiding profit', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(ReportsScreen(profile: demoOwner, repository: _FakeReports(hasCost: false))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Profit is not shown'), findsOneWidget);
    });

    testWidgets('no explanation when the period simply has no sales', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(ReportsScreen(profile: demoOwner, repository: _FakeReports(hasCost: false, count: 0))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Profit is not shown'), findsNothing);
    });
  });

  group('dashboard tiles open the matching screen', () {
    Future<void> openTile(WidgetTester tester, String title) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(DashboardScreen(
          profile: demoOwner,
          repository: FakeDashboardRepository(demoOwnerStats),
          notificationsRepository: FakeNotificationsRepository())));
      await tester.pumpAndSettle();
      final tile = find.text(title);
      await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('supplier payables opens Suppliers', (tester) async {
      await openTile(tester, 'Supplier payables');
      expect(find.byType(SuppliersScreen), findsOneWidget);
    });

    for (final title in ['Daily gross profit', 'Weekly gross profit']) {
      testWidgets('$title opens Reports', (tester) async {
        await openTile(tester, title);
        expect(find.byType(ReportsScreen), findsOneWidget);
      });
    }

    testWidgets('the restock row uses the same wording as the list', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(DashboardScreen(
          profile: demoOwner,
          repository: FakeDashboardRepository(demoOwnerStats),
          notificationsRepository: FakeNotificationsRepository())));
      await tester.pumpAndSettle();
      expect(find.text('Low or out of stock'), findsOneWidget);
    });
  });

  group('owner navigation at 360dp', () {
    testWidgets('owner can open checkout from the Sales tab', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(
        _app(OwnerHomeScreen(profile: demoOwner, approvalRepository: _FakeApprovals(0))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sales'));
      await tester.pumpAndSettle();
      expect(find.byType(SalesHistoryScreen), findsOneWidget);

      await tester.tap(find.widgetWithText(FloatingActionButton, 'New sale'));
      await tester.pumpAndSettle();
      final checkout = tester.widget<PosScreen>(find.byType(PosScreen));
      expect(checkout.profile.id, demoOwner.id);
    });

    for (final lang in ['en', 'so']) {
      testWidgets('five tabs whose labels fit, with an approvals badge ($lang)', (tester) async {
        await AppLanguage.instance.setLanguage(lang);
        configurePhone(tester);
        await tester.pumpWidget(_app(OwnerHomeScreen(profile: demoOwner, approvalRepository: _FakeApprovals(3))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final destinations = find.byType(NavigationDestination);
        expect(destinations, findsNWidgets(5));
        final slot = phoneWidth / 5;
        for (final label in lang == 'so' ? ['Hoy', 'Iib', 'Alaab', 'Macmiil', 'Kale'] : ['Home', 'Sales', 'Products', 'Clients', 'More']) {
          final text = find.descendant(of: find.byType(NavigationBar), matching: find.text(label));
          expect(text, findsOneWidget, reason: label);
          expect(tester.getSize(text).width, lessThan(slot - 8), reason: '$label is clipped');
          final box = tester.getSize(find.ancestor(of: text, matching: find.byType(NavigationDestination)));
          expect(box.width, greaterThanOrEqualTo(48));
          expect(box.height, greaterThanOrEqualTo(48));
        }
        expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('3')), findsOneWidget);
      });
    }
  });
}
