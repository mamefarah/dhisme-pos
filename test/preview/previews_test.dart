import 'dart:async';
import 'dart:io';

import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/features/auth/screens/startup_screen.dart';
import 'package:dhisme_pos/features/dashboard/screens/dashboard_screen.dart';
import 'package:dhisme_pos/features/cash_closing/data/cash_closing_repository.dart';
import 'package:dhisme_pos/features/cash_closing/screens/owner_cash_closings_screen.dart';
import 'package:dhisme_pos/features/cash_closing/screens/submit_cash_closing_screen.dart';
import 'package:dhisme_pos/features/customers/models/customer.dart';
import 'package:dhisme_pos/features/customers/screens/customers_screen.dart';
import 'package:dhisme_pos/features/products/screens/products_screen.dart';
import 'package:dhisme_pos/features/purchases/screens/purchases_screen.dart';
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

Future<void> _cachePhotos(WidgetTester tester, String base) async {
  // Load and decode before mounting the POS. Waiting for its animated loading
  // indicators to settle in fake time can prevent the HTTP requests finishing.
  await tester.runAsync(() async {
    for (final product in buildDemoProducts(photoBase: base)) {
      final url = product.imageUrl;
      if (url == null) continue;
      final image = ResizeImage(NetworkImage(url), width: 480);
      final stream = image.resolve(ImageConfiguration.empty);
      final ready = Completer<void>();
      final listener = ImageStreamListener(
        (info, _) {
          info.dispose();
          if (!ready.isCompleted) ready.complete();
        },
        onError: (error, stackTrace) => ready.completeError(error, stackTrace),
      );
      stream.addListener(listener);
      try {
        await ready.future.timeout(const Duration(seconds: 10));
      } finally {
        stream.removeListener(listener);
      }
    }
  });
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
    await _cachePhotos(tester, photoBase);
    await pumpPhone(tester, _app(await _pos(sales, photoBase)), boundaryKey: key);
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
      await _cachePhotos(tester, photoBase);
      await pumpPhone(tester, _app(await _pos(sales, photoBase)), boundaryKey: key);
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

  testWidgets('after: branded startup', (tester) async {
    final key = GlobalKey();
    configurePhone(tester);
    await tester.pumpWidget(
      PhoneFrame(boundaryKey: key, child: _app(const StartupScreen())),
    );
    final context = tester.element(find.byType(StartupScreen));
    await tester.runAsync(() async {
      await precacheImage(const AssetImage('assets/icon/splash_logo.png'), context);
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await savePng(tester, key, '$_out/08_startup.png');
  }, skip: skip != null);

  for (final lang in ['en', 'so']) {
    testWidgets('after: purchases ($lang)', (tester) async {
      await AppLanguage.instance.setLanguage(lang);
      final key = GlobalKey();
      await pumpPhone(tester, _app(PurchasesScreen(profile: demoOwner, repository: FakePurchaseRepository(demoPurchases))), boundaryKey: key);
      await savePng(tester, key, '$_out/batch2/10_purchases_$lang.png');
    }, skip: skip != null);
  }

  testWidgets('after: purchases empty', (tester) async {
    final key = GlobalKey();
    await pumpPhone(tester, _app(PurchasesScreen(profile: demoOwner, repository: FakePurchaseRepository(const []))), boundaryKey: key);
    await savePng(tester, key, '$_out/batch2/11_purchases_empty.png');
  }, skip: skip != null);

  for (final lang in ['en', 'so']) {
    testWidgets('after: products ($lang)', (tester) async {
      await AppLanguage.instance.setLanguage(lang);
      final key = GlobalKey();
      await _cachePhotos(tester, photoBase);
      await pumpPhone(tester, _app(ProductsScreen(profile: demoOwner, repository: FakeProductRepository(buildDemoProducts(photoBase: photoBase), demoCategories))), boundaryKey: key);
      await savePng(tester, key, '$_out/batch2/20_products_$lang.png');
    }, skip: skip != null);
  }

  for (final lang in ['en', 'so']) {
    testWidgets('after: customers and debt ($lang)', (tester) async {
      await AppLanguage.instance.setLanguage(lang);
      final key = GlobalKey();
      const customers = [
        ...demoCustomers,
        Customer(id: 'c-3', storeId: demoStoreId, name: 'Jigjiga Builders', phone: '+251 915 220 104', totalBalance: 52000, creditLimit: 50000, isActive: true),
        Customer(id: 'c-4', storeId: demoStoreId, name: 'Faysal Contractors', totalBalance: 9600, creditBlocked: true, isActive: true),
      ];
      await pumpPhone(tester, _app(CustomersScreen(profile: demoOwner, repository: FakeCustomerRepository(customers))), boundaryKey: key);
      await savePng(tester, key, '$_out/batch2/30_customers_$lang.png');
    }, skip: skip != null);
  }

  for (final lang in ['en', 'so']) {
    testWidgets('after: cash closing submit and review ($lang)', (tester) async {
      await AppLanguage.instance.setLanguage(lang);
      final key = GlobalKey();
      await pumpPhone(tester, _app(SubmitCashClosingScreen(profile: demoSeller, repository: _PreviewClosings())), boundaryKey: key);
      await tester.enterText(find.byType(TextFormField).first, '5400');
      await tester.pumpAndSettle();
      await savePng(tester, key, '$_out/batch2/40_cash_submit_$lang.png');
      await pumpPhone(tester, _app(OwnerCashClosingsScreen(profile: demoOwner, repository: _PreviewClosings())), boundaryKey: key);
      await savePng(tester, key, '$_out/batch2/41_cash_review_$lang.png');
    }, skip: skip != null);
  }
}

class _PreviewClosings extends CashClosingRepository {
  @override
  Future<Map<String, dynamic>?> todayClosing() async => null;

  @override
  Future<Map<String, double>> todayStats() async =>
      {'cash': 5423.20, 'bank': 3300, 'mobile_money': 2099.75, 'credit': 0};

  @override
  Future<List<Map<String, dynamic>>> listClosings({String? status}) async => [
        {
          'id': 'cl-1',
          'status': 'submitted',
          'closing_date': '2026-12-20',
          'created_at': '2026-12-20T18:40:00',
          'expected_cash': 5423.20,
          'actual_cash': 5400.00,
          'cash_difference': -23.20,
          'bank_total': 3300.0,
          'mobile_money_total': 2099.75,
          'notes': 'Gave 23.20 change from my own pocket',
          'profiles': {'full_name': 'Abdi Warsame'},
        },
      ].where((r) => status == null || r['status'] == status).toList();
}
