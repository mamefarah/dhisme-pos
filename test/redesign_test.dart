import 'dart:math' as math;

import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/core/utils/money.dart';
import 'package:dhisme_pos/core/widgets/etb_total_bar.dart';
import 'package:dhisme_pos/core/widgets/product_photo.dart';
import 'package:dhisme_pos/features/sales/screens/pos_screen.dart';
import 'package:dhisme_pos/features/sales/screens/receipt_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview/demo_data.dart';
import 'preview/fakes.dart';
import 'preview/harness.dart';

double _lum(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double contrast(Color a, Color b) {
  final x = _lum(a), y = _lum(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

Widget _app(Widget home) => MaterialApp(theme: withAndroid(AppTheme.light()), home: home);

PosScreen _pos(FakeSalesRepository sales) => PosScreen(
    profile: demoSeller,
    productRepository: FakeProductRepository(demoProducts, demoCategories),
    customerRepository: FakeCustomerRepository(demoCustomers),
    salesRepository: sales);

Future<void> _addCementTwiceAndOpenPayment(WidgetTester tester) async {
  final cement = find.byKey(const ValueKey('product-p-cement'));
  await tester.tap(cement);
  await tester.tap(cement);
  await tester.pump();
  await tester.tap(find.textContaining('Cart (1)').last);
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('Continue to payment'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAndroidFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('en');
  });

  group('colour contrast', () {
    const c = AppColors.light;
    test('status colours are readable on white and the page background', () {
      for (final t in [c.success, c.warning, c.danger, c.info]) {
        expect(contrast(t.main, Colors.white), greaterThanOrEqualTo(4.5));
        expect(contrast(t.main, AppTheme.bg), greaterThanOrEqualTo(4.5));
      }
    });
    test('text on every tone meets 4.5:1', () {
      for (final t in [c.amber, c.success, c.warning, c.danger, c.info]) {
        expect(contrast(t.onMain, t.main), greaterThanOrEqualTo(4.5));
        expect(contrast(t.onContainer, t.container), greaterThanOrEqualTo(4.5));
      }
    });
    test('amber total on the navy bar is readable', () {
      expect(contrast(c.amber.main, AppTheme.navy), greaterThanOrEqualTo(7));
    });
  });

  group('money display helpers', () {
    test('moneyPlainCents is exact', () {
      expect(moneyPlainCents(1150000), '11,500.00');
      expect(moneyPlainCents(5), '0.05');
      expect(moneyPlainCents(-12345), '-123.45');
    });
    test('displayCents tolerates report values with extra decimals', () {
      expect(displayCents(245000), 24500000);
      expect(displayCents(10.456), 1046);
    });
  });

  group('ProductPhoto', () {
    testWidgets('no URL shows initials and a no-photo label', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(body: ProductPhoto(name: 'Door Hinge 4 in'))));
      expect(find.text('DH'), findsOneWidget);
      expect(find.text('No photo'), findsOneWidget);
    });
    testWidgets('non-http URL is never fetched', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(
          body: ProductPhoto(name: 'Binding Wire', imageUrl: 'file:///etc/passwd'))));
      expect(find.byType(Image), findsNothing);
      expect(find.text('BW'), findsOneWidget);
    });
    testWidgets('a broken URL falls back to the placeholder', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(
          body: ProductPhoto(name: 'Cement', imageUrl: 'http://127.0.0.1:1/x.png'))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump();
      expect(find.text('No photo'), findsOneWidget);
    });
  });

  group('EtbTotalBar', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('huge totals never overflow at 360dp, text x$scale', (tester) async {
        configurePhone(tester);
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          builder: (c, w) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
          home: const Scaffold(
              body: EtbTotalBar(label: 'Total', cents: 98765432100, detail: 'Subtotal ETB 1 · Discount − ETB 1')),
        ));
        expect(tester.takeException(), isNull);
        expect(find.textContaining('987,654,321.00'), findsOneWidget);
      });
    }
  });

  group('POS checkout keeps its rules', () {
    testWidgets('a failed sale is retried with the same idempotency key', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore)
        ..failNextCashSaleWith = Exception('network');
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      await tester.tap(find.textContaining('Complete'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Complete'));
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls, hasLength(2));
      expect(sales.cashSaleCalls[0]['idempotency_key'], isNotNull);
      expect(sales.cashSaleCalls[0]['idempotency_key'], sales.cashSaleCalls[1]['idempotency_key']);
      final payments = sales.cashSaleCalls[1]['payments'] as List;
      expect(payments, hasLength(1));
      expect((payments.single as Map)['payment_method'], 'cash');
      expect((payments.single as Map)['amount'], '3700.00');
      expect(sales.creditRequestCalls, isEmpty);
    });

    testWidgets('credit needs a customer and a reason before anything is sent', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      await tester.tap(find.text('Credit request'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Send for Approval'));
      await tester.pumpAndSettle();
      expect(sales.creditRequestCalls, isEmpty);
      expect(sales.cashSaleCalls, isEmpty);
    });

    testWidgets('a discount larger than the sale is still rejected before any network call', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      final cement = find.byKey(const ValueKey('product-p-cement'));
      await tester.tap(cement);
      await tester.pump();
      await tester.tap(find.textContaining('Cart (1)').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byWidgetPredicate((w) => w is TextField && w.decoration?.suffixText == 'ETB'), '99999');
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Continue to payment'));
      await tester.pumpAndSettle();
      expect(find.text('Payment'), findsNothing);
      expect(sales.cashSaleCalls, isEmpty);
    });
  });

  group('payment screen on a small phone with the keypad open', () {
    for (final lang in ['en', 'so']) {
      testWidgets('no overflow, total stays visible ($lang)', (tester) async {
        await AppLanguage.instance.setLanguage(lang);
        final so = lang == 'so';
        configurePhone(tester);
        final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
        await tester.pumpWidget(_app(_pos(sales)));
        await tester.pumpAndSettle();
        final cement = find.byKey(const ValueKey('product-p-cement'));
        await tester.tap(cement);
        await tester.pump();
        await tester.tap(find.textContaining('(1)').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text(so ? 'Sii wad bixinta' : 'Continue to payment'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(so ? 'Isku dhafan' : 'Mixed payment'));
        await tester.pumpAndSettle();
        await setKeyboard(tester, open: true);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('1,850.00'), findsWidgets);
        final tile = tester.getSize(find.text(so ? 'Isku dhafan' : 'Mixed payment').first);
        expect(tile.height, greaterThan(0));
      });
    }
  });

  group('receipt', () {
    Future<void> open(WidgetTester tester, String role) async {
      configurePhone(tester);
      final profile = role == 'seller' ? demoSeller : demoOwner;
      await tester.pumpWidget(_app(ReceiptScreen(
          saleId: 's1',
          profile: profile,
          repository: FakeSalesRepository(sale: demoSale(), store: demoStore))));
      await tester.pumpAndSettle();
    }

    testWidgets('owner sees the refund button, seller does not', (tester) async {
      await open(tester, 'owner');
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.textContaining('Return / Refund'), findsOneWidget);
    });
    testWidgets('seller cannot record a refund', (tester) async {
      await open(tester, 'seller');
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.textContaining('Return / Refund'), findsNothing);
    });
    testWidgets('total is above the fold', (tester) async {
      await open(tester, 'seller');
      expect(find.textContaining('11,500.00'), findsWidgets);
      expect(find.text('Sale completed'), findsNothing);
    });
  });
}
