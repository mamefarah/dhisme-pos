import 'dart:convert';
import 'dart:math' as math;

import 'package:dhisme_pos/core/widgets/status_chip.dart';
import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/core/utils/errors.dart';
import 'package:dhisme_pos/core/utils/money.dart';
import 'package:dhisme_pos/core/widgets/etb_total_bar.dart';
import 'package:dhisme_pos/core/widgets/product_photo.dart';
import 'package:dhisme_pos/features/sales/screens/pos_screen.dart';
import 'package:dhisme_pos/features/sales/screens/receipt_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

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

Finder _paymentList() =>
    find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;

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
      await tester.tap(find.textContaining('Retry ·'));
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

    Future<void> splitAndComplete(WidgetTester tester, {required String cash, required String mobile}) async {
      await tester.tap(find.text('Mixed payment'));
      await tester.pumpAndSettle();
      for (final entry in {'Cash': cash, 'Mobile': mobile}.entries) {
        final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == entry.key);
        await tester.scrollUntilVisible(field, 80, scrollable: _paymentList());
        await tester.enterText(field, entry.value);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.textContaining('Complete'));
      await tester.pumpAndSettle();
    }

    Future<TextField> splitField(WidgetTester tester, String label) async {
      final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);
      await tester.drag(_paymentList(), const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(field, 80, scrollable: _paymentList());
      return tester.widget<TextField>(field);
    }

    testWidgets('after a timeout the amounts are locked and the retry resends the identical sale', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore)
        ..failNextCashSaleWith = Exception('TimeoutException after 0:00:30');
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      await splitAndComplete(tester, cash: '1,000', mobile: '2700');

      expect(sales.cashSaleCalls, hasLength(1));
      await tester.drag(_paymentList(), const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(find.textContaining('may already be saved'), findsWidgets);
      expect((await splitField(tester, 'Mobile')).enabled, isFalse);
      expect((await splitField(tester, 'Cash')).enabled, isFalse);
      await tester.tap(find.text('Cash').first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Mobile'), findsOneWidget, reason: 'payment mode must not change while locked');

      await tester.tap(find.textContaining('Retry ·'));
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls, hasLength(2));
      final first = sales.cashSaleCalls[0], second = sales.cashSaleCalls[1];
      expect(second['idempotency_key'], first['idempotency_key']);
      expect(second['payments'], first['payments']);
      expect(second['discount'], first['discount']);
      expect((first['payments'] as List).map((p) => (p as Map)['amount']), ['1000.00', '2700.00']);
      expect(find.text('Sale completed'), findsOneWidget);
      expect(find.text('ETB 6,540.00'), findsOneWidget, reason: 'receipt shows the payments the server recorded');
    });

    testWidgets('a database rejection does not lock the sale', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore)
        ..failNextCashSaleWith = const PostgrestException(message: 'Insufficient stock for Portland Cement', code: 'P0001');
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      await tester.tap(find.textContaining('Complete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not enough stock'), findsOneWidget);
      expect(find.textContaining('Complete ·'), findsOneWidget);
      expect(find.textContaining('may already be saved'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('dhisme.pending_checkout_attempt.v1'), isNull,
          reason: 'a refused sale must not come back as "may be saved" after a restart');
      await tester.tap(find.textContaining('Complete ·'));
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls, hasLength(2));
      expect(sales.cashSaleCalls[1]['idempotency_key'], isNot(sales.cashSaleCalls[0]['idempotency_key']));
    });

    testWidgets('a gateway error page after Complete locks the sale', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore)
        ..failNextCashSaleWith = const PostgrestException(
            message: '<html><body>504 Gateway Time-out</body></html>', code: '504');
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      await tester.tap(find.textContaining('Complete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('may already be saved'), findsWidgets);
      expect(find.textContaining('Retry ·'), findsOneWidget);
    });

    testWidgets('a refusal while retrying an uncertain sale keeps it locked to the same key', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore)
        ..cashSaleFailures.addAll([
          Exception('TimeoutException after 0:00:30'),
          const PostgrestException(message: 'JWT expired', code: 'PGRST301'),
        ]);
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      await tester.tap(find.textContaining('Complete'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Retry ·'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Retry ·'), findsOneWidget,
          reason: 'an expired session says nothing about whether the first attempt was saved');
      await tester.tap(find.textContaining('Retry ·'));
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls, hasLength(3));
      expect(sales.cashSaleCalls.map((c) => c['idempotency_key']).toSet(), hasLength(1));
      expect(find.text('Sale completed'), findsOneWidget);
    });

    testWidgets('start over asks first, then unlocks with a new operation key', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore)
        ..failNextCashSaleWith = Exception('SocketException: Connection reset');
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      await tester.tap(find.textContaining('Complete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start over'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could be recorded twice'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Start over'));
      await tester.pumpAndSettle();
      expect(find.textContaining('may already be saved'), findsNothing);
      await tester.tap(find.textContaining('Complete ·'));
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls, hasLength(2));
      expect(sales.cashSaleCalls[1]['idempotency_key'], isNot(sales.cashSaleCalls[0]['idempotency_key']));
    });

    testWidgets('a double tap on Complete sends one request', (tester) async {
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await _addCementTwiceAndOpenPayment(tester);
      final complete = find.textContaining('Complete');
      await tester.tap(complete);
      await tester.tap(complete);
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls, hasLength(1));
      expect(find.text('Sale completed'), findsOneWidget);
    });

    for (final (discount, allowed) in [('74', true), ('75', false)]) {
      testWidgets('seller discount $discount on 3,700 is ${allowed ? 'allowed' : 'blocked before any network call'}', (tester) async {
        configurePhone(tester);
        final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
        await tester.pumpWidget(_app(_pos(sales)));
        await tester.pumpAndSettle();
        final cement = find.byKey(const ValueKey('product-p-cement'));
        await tester.tap(cement);
        await tester.tap(cement);
        await tester.pump();
        await tester.tap(find.textContaining('Cart (1)').last);
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byWidgetPredicate((w) => w is TextField && w.decoration?.suffixText == 'ETB'), discount);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Continue to payment'));
        await tester.pumpAndSettle();
        expect(find.text('Payment'), allowed ? findsOneWidget : findsNothing);
        expect(find.textContaining('most discount you can give is 2%'), allowed ? findsNothing : findsOneWidget);
        expect(sales.cashSaleCalls, isEmpty);
      });
    }

    testWidgets('a checkout restored after a restart is locked to the same request', (tester) async {
      SharedPreferences.setMockInitialValues({
        'dhisme.pending_checkout_attempt.v1': jsonEncode({
          'operation_key': 'sale-restored-0001',
          'kind': 'cash_sale',
          'items': [
            {'product_id': 'p-cement', 'quantity': 2}
          ],
          'payments': [
            {'payment_method': 'cash', 'amount': '3700.00', 'reference_no': null}
          ],
          'discount': '0.00',
          'customer_id': null,
          'reason': null,
        }),
      });
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Cart (1)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase'));
      await tester.pumpAndSettle();
      expect(find.text('2 bag'), findsOneWidget, reason: 'cart edits are blocked while the outcome is unknown');
      await tester.tap(find.text('Open payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Retry ·'));
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls.single['idempotency_key'], 'sale-restored-0001');
    });

    testWidgets('a restored bank sale is resent exactly as stored, reference included', (tester) async {
      final stored = {
        'operation_key': 'sale-restored-bank-0002',
        'kind': 'cash_sale',
        'items': [
          {'product_id': 'p-cement', 'quantity': 2.0}
        ],
        // Stored when the price was lower: the retry must not recompute it.
        'payments': [
          {'payment_method': 'bank', 'amount': '3650.00', 'reference_no': 'CBE-778812'}
        ],
        'discount': '50.00',
        'customer_id': null,
        'reason': null,
      };
      SharedPreferences.setMockInitialValues({'dhisme.pending_checkout_attempt.v1': jsonEncode(stored)});
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Cart (1)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Continue to payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Retry ·'));
      await tester.pumpAndSettle();
      final call = sales.cashSaleCalls.single;
      expect(call['idempotency_key'], 'sale-restored-bank-0002');
      expect(call['payments'], stored['payments']);
      expect(call['items'], stored['items']);
      expect(call['discount'], '50.00');
    });

    testWidgets('a restored sale with a product no longer listed stays locked and resends every line', (tester) async {
      SharedPreferences.setMockInitialValues({
        'dhisme.pending_checkout_attempt.v1': jsonEncode({
          'operation_key': 'sale-restored-missing-0003',
          'kind': 'cash_sale',
          'items': [
            {'product_id': 'p-cement', 'quantity': 1.0},
            {'product_id': 'p-discontinued', 'quantity': 3.0},
          ],
          'payments': [
            {'payment_method': 'cash', 'amount': '2000.00', 'reference_no': null}
          ],
          'discount': '0.00',
          'customer_id': null,
          'reason': null,
        }),
      });
      configurePhone(tester);
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
      await tester.pumpWidget(_app(_pos(sales)));
      await tester.pumpAndSettle();
      expect(find.textContaining('no longer listed'), findsOneWidget);
      await tester.tap(find.textContaining('Cart (1)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Retry ·'));
      await tester.pumpAndSettle();
      expect(sales.cashSaleCalls.single['items'], hasLength(2));
      expect(sales.cashSaleCalls.single['idempotency_key'], 'sale-restored-missing-0003');
    });
  });

  group('money input and errors', () {
    test('grouped amounts parse, decimal commas do not', () {
      expect(tryCentsFromText('5,000'), 500000);
      expect(tryCentsFromText('11,540.50'), 1154050);
      expect(tryCentsFromText('5000'), 500000);
      expect(tryCentsFromText('5,5'), isNull);
      expect(tryCentsFromText('1,00'), isNull);
      expect(tryCentsFromText('50,00,000'), isNull);
    });

    test('errors follow the app language', () async {
      const e = PostgrestException(message: 'Seller discount exceeds the 2% limit');
      expect(friendlyError(e), contains('above your limit'));
      await AppLanguage.instance.setLanguage('so');
      expect(friendlyError(e), contains('xadka'));
      expect(friendlyError(Exception('timed out')), contains('Xiriirka'));
    });

    test('only an in-flight or network failure may have been saved', () {
      expect(mayHaveBeenSaved(Exception('timed out')), isTrue);
      expect(mayHaveBeenSaved(const PostgrestException(message: 'This operation is already being processed. Wait and refresh.')), isTrue);
      expect(mayHaveBeenSaved(const PostgrestException(message: 'Insufficient stock', code: 'P0001')), isFalse);
      expect(mayHaveBeenSaved(const PostgrestException(message: 'JWT expired', code: 'PGRST301')), isFalse);
      expect(mayHaveBeenSaved(const PostgrestException(message: 'serialization failure', code: '40001')), isFalse);
    });

    test('gateway pages, truncated bodies and code-less errors may have been saved', () {
      expect(mayHaveBeenSaved(const PostgrestException(message: '<html>502 Bad Gateway</html>', code: '502')), isTrue);
      expect(mayHaveBeenSaved(const PostgrestException(message: '{"truncated', code: '200')), isTrue);
      expect(mayHaveBeenSaved(const PostgrestException(message: 'Insufficient stock')), isTrue);
    });

    test('a reused key with a different request is shown as already saved', () async {
      const e = PostgrestException(
          message: 'This retry does not match the original request for this operation key.', code: 'P0001');
      expect(mayHaveBeenSaved(e), isTrue);
      expect(friendlyError(e), contains('Check Sales history'));
      await AppLanguage.instance.setLanguage('so');
      expect(friendlyError(e), contains('Taariikhda Iibka'));
    });
  });

  group('POS checkout validation', () {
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

      for (final height in [740.0, 640.0]) {
        testWidgets('every split field and Complete are reachable with the keypad open ($lang, ${height.toInt()}dp)', (tester) async {
          await AppLanguage.instance.setLanguage(lang);
          final so = lang == 'so';
          configurePhone(tester);
          tester.view.physicalSize = Size(phoneWidth * phoneRatio, height * phoneRatio);
          final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
          await tester.pumpWidget(_app(_pos(sales)));
          await tester.pumpAndSettle();
          final cement = find.byKey(const ValueKey('product-p-cement'));
          await tester.tap(cement);
          await tester.tap(cement);
          await tester.pump();
          await tester.tap(find.textContaining('(1)').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text(so ? 'Sii wad bixinta' : 'Continue to payment'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(so ? 'Isku dhafan' : 'Mixed payment'));
          await tester.pumpAndSettle();
          await setKeyboard(tester, open: true);

          final amounts = so
              ? {'Caddaan': '1000', 'Bangiga': '700', 'Dhijitaal': '2000'}
              : {'Cash': '1000', 'Bank': '700', 'Mobile': '2000'};
          for (final entry in amounts.entries) {
            final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == entry.key);
            await tester.scrollUntilVisible(field, 80, scrollable: _paymentList());
            await tester.pumpAndSettle();
            expect(field.hitTestable(), findsOneWidget, reason: '${entry.key} field is covered');
            await tester.tap(field);
            await tester.enterText(field, entry.value);
            await tester.pumpAndSettle();
          }

          final complete = find.textContaining(so ? 'Dhammee' : 'Complete').hitTestable();
          expect(complete, findsOneWidget, reason: 'Complete is covered by the keypad');
          expect(tester.getRect(complete).bottom, lessThanOrEqualTo(height - keypadHeight));
          await tester.tap(complete);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(sales.cashSaleCalls, hasLength(1));
          expect((sales.cashSaleCalls.single['payments'] as List), hasLength(3));
        });

        testWidgets('the keyboard Next key walks Cash, Bank, Mobile in order ($lang, ${height.toInt()}dp)', (tester) async {
          await AppLanguage.instance.setLanguage(lang);
          final so = lang == 'so';
          configurePhone(tester);
          tester.view.physicalSize = Size(phoneWidth * phoneRatio, height * phoneRatio);
          final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
          await tester.pumpWidget(_app(_pos(sales)));
          await tester.pumpAndSettle();
          final cement = find.byKey(const ValueKey('product-p-cement'));
          await tester.tap(cement);
          await tester.tap(cement);
          await tester.pump();
          await tester.tap(find.textContaining('(1)').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text(so ? 'Sii wad bixinta' : 'Continue to payment'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(so ? 'Isku dhafan' : 'Mixed payment'));
          await tester.pumpAndSettle();
          await setKeyboard(tester, open: true);

          final labels = so ? ['Caddaan', 'Bangiga', 'Dhijitaal'] : ['Cash', 'Bank', 'Mobile'];
          Finder field(String label) =>
              find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);
          bool focused(String label) =>
              tester.widget<EditableText>(find.descendant(of: field(label), matching: find.byType(EditableText)))
                  .focusNode
                  .hasFocus;

          await tester.scrollUntilVisible(field(labels[0]), 80, scrollable: _paymentList());
          await tester.showKeyboard(field(labels[0]));
          await tester.pumpAndSettle();
          expect(focused(labels[0]), isTrue);
          tester.testTextInput.enterText('1000');
          await tester.testTextInput.receiveAction(TextInputAction.next);
          await tester.pumpAndSettle();
          expect(focused(labels[1]), isTrue, reason: 'Next from ${labels[0]} must reach ${labels[1]}');
          tester.testTextInput.enterText('700');
          // Reproduce the Android layout: only a sliver of the last field shows above the
          // Complete bar, so the field and the button share a reading-order row.
          final bar = tester.getRect(find.ancestor(
              of: find.textContaining(so ? 'Dhammee' : 'Complete'), matching: find.byType(Material)).first);
          final list = tester.state<ScrollableState>(_paymentList()).position;
          list.jumpTo(list.pixels + tester.getRect(field(labels[2])).top - (bar.top - 15));
          await tester.pumpAndSettle();
          expect(focused(labels[1]), isTrue);
          await tester.testTextInput.receiveAction(TextInputAction.next);
          await tester.pumpAndSettle();
          expect(focused(labels[2]), isTrue, reason: 'Next from ${labels[1]} must reach ${labels[2]}, not Complete');
          expect(field(labels[2]).hitTestable(), findsOneWidget, reason: '${labels[2]} is scrolled into view');
          final mobileTop = tester.getRect(field(labels[2])).top;
          final status = find.byType(StatusChip, skipOffstage: false).evaluate()
              .map((e) => tester.getRect(find.byWidget(e.widget, skipOffstage: false)))
              .where((r) => r.top > mobileTop)
              .toList();
          expect(status, hasLength(1), reason: 'one split status chip under ${labels[2]}');
          expect(status.single.bottom, lessThanOrEqualTo(bar.top),
              reason: 'the split status under ${labels[2]} must not hide behind Complete');
          tester.testTextInput.enterText('2000');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining(so ? 'Dhammee' : 'Complete').hitTestable());
          await tester.pumpAndSettle();
          expect((sales.cashSaleCalls.single['payments'] as List).map((p) => (p as Map)['amount']),
              ['1000.00', '700.00', '2000.00']);
        });
      }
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
      expect(find.textContaining('11,540.00'), findsWidgets);
      expect(find.text('Sale completed'), findsNothing);
    });
  });
}
