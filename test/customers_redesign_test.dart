import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/core/widgets/status_chip.dart';
import 'package:dhisme_pos/features/customers/models/customer.dart';
import 'package:dhisme_pos/features/customers/screens/customers_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview/demo_data.dart';
import 'preview/fakes.dart';
import 'preview/harness.dart';

Widget _app(Widget home) => MaterialApp(theme: withAndroid(AppTheme.light()), home: home);

const _customers = <Customer>[
  Customer(id: 'c-1', storeId: demoStoreId, name: 'Hodan Construction and Building Materials Trading PLC', phone: '+251 911 000 001', totalBalance: 18400, isActive: true),
  Customer(id: 'c-2', storeId: demoStoreId, name: 'Mohamed Ali', totalBalance: 0, isActive: true),
  Customer(id: 'c-3', storeId: demoStoreId, name: 'Jigjiga Builders', totalBalance: 52000, creditLimit: 50000, isActive: true),
  Customer(id: 'c-4', storeId: demoStoreId, name: 'Faysal Contractors', totalBalance: 9600, creditBlocked: true, isActive: true),
];

CustomersScreen _screen() => CustomersScreen(profile: demoSeller, repository: FakeCustomerRepository(_customers));

void main() {
  setUpAll(loadAndroidFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('en');
  });

  for (final lang in ['en', 'so']) {
    testWidgets('debt summary and cards fit at 360dp ($lang)', (tester) async {
      configurePhone(tester);
      await AppLanguage.instance.setLanguage(lang);
      await tester.pumpWidget(_app(_screen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining(lang == 'en' ? '3 customers owe' : '3 macmiil ayaa deyn leh'), findsOneWidget);
      expect(find.textContaining('80,000.00'), findsOneWidget, reason: 'total owed across the list');
    });
  }

  testWidgets('Somali status labels are never cut off', (tester) async {
    configurePhone(tester);
    await AppLanguage.instance.setLanguage('so');
    await tester.pumpWidget(_app(_screen()));
    await tester.pumpAndSettle();
    for (final label in ['Xadka wuu dhaafay', 'Deynta waa la xiray']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label, skipOffstage: false));
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$label should not be cut off');
    }
  });

  testWidgets('each customer shows a status chip with an icon', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(_app(_screen()));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(StatusChip, 'Has debt'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Over credit limit'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Credit blocked'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Paid up'), findsOneWidget);
  });

  testWidgets('Record payment appears only for customers who owe', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(_app(_screen()));
    await tester.pumpAndSettle();
    final buttons = find.widgetWithText(OutlinedButton, 'Record payment', skipOffstage: false);
    expect(buttons, findsNWidgets(3));
    expect(tester.getSize(buttons.first).height, greaterThanOrEqualTo(48));
  });

  testWidgets('filter chips are 48dp and Has debt hides paid-up customers', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(_app(_screen()));
    await tester.pumpAndSettle();
    final chip = find.widgetWithText(ChoiceChip, 'Has debt');
    expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Mohamed Ali'), findsNothing);
    expect(find.text('Jigjiga Builders'), findsOneWidget);
  });
}
