import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/core/widgets/product_photo.dart';
import 'package:dhisme_pos/core/widgets/status_chip.dart';
import 'package:dhisme_pos/features/products/screens/products_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview/demo_data.dart';
import 'preview/fakes.dart';
import 'preview/harness.dart';

Widget _app(Widget home) => MaterialApp(theme: withAndroid(AppTheme.light()), home: home);

ProductsScreen _screen(profile) =>
    ProductsScreen(profile: profile, repository: FakeProductRepository(demoProducts, demoCategories));

void main() {
  setUpAll(loadAndroidFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('en');
  });

  for (final lang in ['en', 'so']) {
    testWidgets('summary, photos and stock chips fit at 360dp ($lang)', (tester) async {
      configurePhone(tester);
      await AppLanguage.instance.setLanguage(lang);
      await tester.pumpWidget(_app(_screen(demoOwner)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining(lang == 'en' ? '9 products' : '9 alaab'), findsOneWidget);
      expect(find.textContaining(lang == 'en' ? '2 low or out' : '2 yar ama dhammaatay'), findsOneWidget);
      expect(find.byType(ProductPhoto), findsWidgets, reason: 'rows show the product photo, not a unit letter');
    });
  }

  testWidgets('low and out of stock carry an icon chip, not colour alone', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(_app(_screen(demoOwner)));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2 low or out'));
    await tester.pumpAndSettle();

    expect(find.byType(ProductPhoto), findsNWidgets(2), reason: 'tapping the summary opens the restock list');
    expect(find.widgetWithText(StatusChip, 'Out of stock'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Low stock'), findsOneWidget);
  });

  testWidgets('owner has a visible Receive stock action, seller does not', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(_app(_screen(demoOwner)));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(OutlinedButton, 'Receive stock');
    expect(button, findsOneWidget);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));

    await tester.pumpWidget(_app(_screen(demoSeller)));
    await tester.pumpAndSettle();
    expect(find.text('Receive stock'), findsNothing);
  });
}
