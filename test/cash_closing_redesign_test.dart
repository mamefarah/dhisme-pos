import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/core/theme/app_theme.dart';
import 'package:dhisme_pos/core/widgets/etb_total_bar.dart';
import 'package:dhisme_pos/core/widgets/status_chip.dart';
import 'package:dhisme_pos/features/cash_closing/data/cash_closing_repository.dart';
import 'package:dhisme_pos/features/cash_closing/screens/owner_cash_closings_screen.dart';
import 'package:dhisme_pos/features/cash_closing/screens/submit_cash_closing_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview/demo_data.dart';
import 'preview/harness.dart';

Widget _app(Widget home) => MaterialApp(theme: withAndroid(AppTheme.light()), home: home);

class _FakeClosings extends CashClosingRepository {
  _FakeClosings({this.rows = const []});
  final List<Map<String, dynamic>> rows;

  @override
  Future<Map<String, dynamic>?> todayClosing() async => null;

  @override
  Future<Map<String, double>> todayStats() async =>
      {'cash': 5423.20, 'bank': 3300, 'mobile_money': 2099.75, 'credit': 0};

  @override
  Future<List<Map<String, dynamic>>> listClosings({String? status}) async =>
      rows.where((r) => status == null || r['status'] == status).toList();
}

final _submitted = <String, dynamic>{
  'id': 'cl-1',
  'status': 'submitted',
  'closing_date': '2026-12-20',
  'created_at': '2026-12-20T18:40:00',
  'expected_cash': 5423.20,
  'actual_cash': 5400.00,
  'cash_difference': -23.20,
  'bank_total': 3300.0,
  'mobile_money_total': 2099.75,
  'profiles': {'full_name': 'Staging Seller - Cabdiraxmaan Maxamed Xasan'},
};

void main() {
  setUpAll(loadAndroidFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('en');
  });

  group('submit', () {
    Future<void> pump(WidgetTester tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(SubmitCashClosingScreen(profile: demoSeller, repository: _FakeClosings())));
      await tester.pumpAndSettle();
    }

    testWidgets('expected cash is shown as the total bar', (tester) async {
      await pump(tester);
      final bar = tester.widget<EtbTotalBar>(find.byType(EtbTotalBar));
      expect(bar.cents, 542320);
    });

    testWidgets('difference updates live while counting', (tester) async {
      await pump(tester);
      final field = find.byType(TextFormField).first;

      await tester.enterText(field, '5423.20');
      await tester.pump();
      expect(find.widgetWithText(StatusChip, 'Exact match'), findsOneWidget);

      await tester.enterText(field, '5400');
      await tester.pump();
      expect(find.widgetWithText(StatusChip, 'Short by ETB 23.20'), findsOneWidget);

      await tester.enterText(field, '5450');
      await tester.pump();
      expect(find.widgetWithText(StatusChip, 'Over by ETB 26.80'), findsOneWidget);
    });

    for (final lang in ['en', 'so']) {
      testWidgets('fits at 360dp ($lang)', (tester) async {
        await AppLanguage.instance.setLanguage(lang);
        await pump(tester);
        await tester.enterText(find.byType(TextFormField).first, '5400');
        await tester.pump();
        expect(tester.takeException(), isNull);
        final submit = find.byType(FilledButton);
        await tester.ensureVisible(submit);
        expect(tester.getSize(submit).height, greaterThanOrEqualTo(48));
      });
    }
  });

  group('owner review', () {
    testWidgets('closing card uses status chips and 48dp actions', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(OwnerCashClosingsScreen(profile: demoOwner, repository: _FakeClosings(rows: [_submitted]))));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(StatusChip, 'Waiting for review'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Short by ETB 23.20'), findsOneWidget);
      for (final label in ['Approve', 'Reject']) {
        expect(tester.getSize(find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).height,
            greaterThanOrEqualTo(48));
      }
      expect(tester.getSize(find.widgetWithText(ChoiceChip, 'All')).height, greaterThanOrEqualTo(48));
    });

    testWidgets('submit time is shown in the phone\'s local time', (tester) async {
      // Supabase returns timestamptz in UTC; showing it raw put a 20:34
      // submission at 17:34 on a phone in East Africa Time.
      const utc = '2026-12-20T17:34:00+00:00';
      final local = DateTime.parse(utc).toLocal();
      final hhmm = '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
      configurePhone(tester);
      await tester.pumpWidget(_app(OwnerCashClosingsScreen(profile: demoOwner, repository: _FakeClosings(rows: [{..._submitted, 'created_at': utc}]))));
      await tester.pumpAndSettle();
      expect(find.textContaining('submitted $hhmm'), findsOneWidget);
    });

    testWidgets('empty list explains what is waiting', (tester) async {
      configurePhone(tester);
      await tester.pumpWidget(_app(OwnerCashClosingsScreen(profile: demoOwner, repository: _FakeClosings())));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.point_of_sale_outlined), findsOneWidget);
      expect(find.textContaining('No closings waiting'), findsOneWidget);
    });
  });
}
