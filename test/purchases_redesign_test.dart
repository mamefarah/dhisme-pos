import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/core/widgets/status_chip.dart';
import 'package:dhisme_pos/features/auth/data/auth_repository.dart';
import 'package:dhisme_pos/features/auth/models/app_profile.dart';
import 'package:dhisme_pos/features/purchases/screens/purchases_screen.dart';
import 'package:dhisme_pos/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview/demo_data.dart';
import 'preview/fakes.dart';
import 'preview/harness.dart';

Widget _app(Widget home) => MaterialApp(theme: withAndroid(AppTheme.light()), home: home);

const _manager = AppProfile(id: 'u-manager', storeId: demoStoreId, fullName: 'Hodan Ali', role: 'manager');

class _FakeAuth extends AuthRepository {
  @override
  String? get currentUserId => 'u-test';
}

void main() {
  setUpAll(loadAndroidFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('en');
  });

  group('purchases list', () {
    for (final lang in ['en', 'so']) {
      testWidgets('cards show supplier, status and total at 360dp ($lang)', (tester) async {
        configurePhone(tester);
        await AppLanguage.instance.setLanguage(lang);
        await tester.pumpWidget(_app(PurchasesScreen(profile: demoOwner, repository: FakePurchaseRepository(demoPurchases))));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'no overflow with a long supplier name');
        expect(find.text('Dangote Cement Distributor Jigjiga Main Branch'), findsOneWidget);
        expect(find.byType(StatusChip), findsNWidgets(4), reason: 'one per card plus the not-fully-paid summary');
        expect(find.textContaining('42,500.00'), findsWidgets);
        final waiting = lang == 'en' ? '2 not fully paid' : '2 aan si buuxda loo bixin';
        expect(find.textContaining(waiting), findsOneWidget);
      });
    }

    testWidgets('empty list offers a Record purchase button to owner', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(PurchasesScreen(profile: demoOwner, repository: FakePurchaseRepository(const []))));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Record purchase'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing, reason: 'one clear action when the list is empty');
    });

    testWidgets('Refresh reloads without a debug assertion', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(PurchasesScreen(profile: demoOwner, repository: FakePurchaseRepository(demoPurchases))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('seller sees no record button on an empty list', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(PurchasesScreen(profile: demoSeller, repository: FakePurchaseRepository(const []))));
      await tester.pumpAndSettle();
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });
  });

  group('More menu', () {
    testWidgets('owner and manager can open Purchases from More, seller cannot', (tester) async {
      configurePhone(tester);
      for (final profile in [demoOwner, _manager]) {
        await tester.pumpWidget(_app(SettingsScreen(profile: profile, authRepository: _FakeAuth())));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Purchases'), 200);
        expect(find.text('Purchases'), findsOneWidget, reason: '${profile.role} needs Purchases in More');
      }
      await tester.pumpWidget(_app(SettingsScreen(profile: demoSeller, authRepository: _FakeAuth())));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('Purchases', skipOffstage: false), findsNothing);
    });
  });
}
