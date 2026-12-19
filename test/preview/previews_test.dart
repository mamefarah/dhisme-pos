import 'dart:io';

import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/features/dashboard/screens/dashboard_screen.dart';
import 'package:dhisme_pos/features/sales/screens/pos_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_data.dart';
import 'fakes.dart';
import 'harness.dart';

final _out = Platform.environment['PREVIEW_OUT'];

Widget _app(Widget home) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: withAndroid(AppTheme.light()),
    home: home);


late HttpServer _photos;

Future<String> _servePhotos() async {
  _photos = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  _photos.listen((req) async {
    req.response.persistentConnection = false;
    final file = File('test/fixtures/product_photos${req.uri.path}');
    if (file.existsSync()) {
      req.response.headers.contentType = ContentType('image', 'png');
      await req.response.addStream(file.openRead());
    } else {
      req.response.statusCode = 404;
    }
    await req.response.close();
  });
  return 'http://127.0.0.1:${_photos.port}';
}

Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label);

Future<void> _fillCart(WidgetTester tester) async {
  const wanted = {'p-cement': 2, 'p-paint': 1, 'p-rebar': 3};
  for (final entry in wanted.entries) {
    final item = find.byKey(ValueKey('product-${entry.key}'));
    for (var i = 0; i < 12 && item.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(GridView), const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    for (var n = 0; n < entry.value; n++) {
      await tester.tap(item);
      await tester.pump();
    }
  }
  await tester.tap(find.textContaining('Cart (3)').last);
  await tester.pumpAndSettle();
  await tester.enterText(
      find.byWidgetPredicate((w) =>
          w is TextField && (w.keyboardType.decimal ?? false) && w.decoration?.suffixText == 'ETB'),
      '230');
  await tester.pumpAndSettle();
}

Future<PosScreen> _pos(FakeSalesRepository sales, String base) async => PosScreen(
    profile: demoSeller,
    productRepository: FakeProductRepository(buildDemoProducts(photoBase: base), demoCategories),
    customerRepository: FakeCustomerRepository(demoCustomers),
    salesRepository: sales);

void main() {
  setUpAll(loadAndroidFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('en');
  });

  tearDownAll(() async => _photos.close(force: true));
  final skip = _out == null ? 'set PREVIEW_OUT to write screenshots' : null;

  late String photoBase;
  setUpAll(() async {
    HttpOverrides.global = null;
    photoBase = await _servePhotos();
  });

  testWidgets('after: owner dashboard', (tester) async {
    final key = GlobalKey();
    await pumpPhone(
        tester,
        _app(DashboardScreen(
            profile: demoOwner,
            repository: FakeDashboardRepository(demoOwnerStats),
            notificationsRepository: FakeNotificationsRepository())),
        boundaryKey: key);
    await savePng(tester, key, '$_out/01_dashboard.png');
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    await savePng(tester, key, '$_out/01b_dashboard_scrolled.png');
  }, skip: skip != null);

  testWidgets('after: pos products and cart', (tester) async {
    final key = GlobalKey();
    final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
    await pumpPhone(tester, _app(await _pos(sales, photoBase)), boundaryKey: key);
    await _settleImages(tester);
    await savePng(tester, key, '$_out/02_pos_products.png');
    await _fillCart(tester);
    await savePng(tester, key, '$_out/03_pos_cart.png');
  }, skip: skip != null);

  for (final lang in ['en', 'so']) {
    testWidgets('after: payment and receipt ($lang)', (tester) async {
      await AppLanguage.instance.setLanguage(lang);
      final so = lang == 'so';
      final key = GlobalKey();
      final sales = FakeSalesRepository(sale: demoSale(), store: demoStore);
      await pumpPhone(tester, _app(await _pos(sales, photoBase)), boundaryKey: key);
      await _settleImages(tester);
      await _fillCart(tester);
      await tester.tap(find.text(so ? 'Sii wad bixinta' : 'Continue to payment'));
      await tester.pumpAndSettle();
      if (!so) await savePng(tester, key, '$_out/04_payment_choose.png');
      await tester.tap(find.text(so ? 'Isku dhafan' : 'Mixed payment'));
      await tester.pumpAndSettle();
      final cash = _field(so ? 'Caddaan' : 'Cash');
      final mobile = _field(so ? 'Dhijitaal' : 'Mobile');
      for (var i = 0; i < 6 && mobile.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      await tester.enterText(cash, '5000');
      await tester.enterText(mobile, '6540');
      await tester.pumpAndSettle();
      await tester.tap(cash);
      await setKeyboard(tester, open: true);
      await savePng(tester, key, '$_out/05_payment_mixed_keyboard_$lang.png');
      await tester.tap(find.textContaining(so ? 'Dhammee' : 'Complete').hitTestable());
      await tester.pumpAndSettle();
      await setKeyboard(tester, open: false);
      await savePng(tester, key, '$_out/07_receipt_$lang.png');
      expect(sales.cashSaleCalls, hasLength(1));
    }, skip: skip != null);
  }
}
