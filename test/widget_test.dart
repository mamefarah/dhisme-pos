import 'package:dhisme_pos/core/i18n/app_language.dart';
import 'package:dhisme_pos/features/auth/screens/startup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'startup shows branding and localized progress on a small screen',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => AppLanguage.instance.setLanguage('so'));

      await AppLanguage.instance.setLanguage('en');
      await tester.pumpWidget(const MaterialApp(home: StartupScreen()));
      expect(find.text('Dukaan Dhisme POS'), findsOneWidget);
      expect(find.text('Starting the app…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);

      await AppLanguage.instance.setLanguage('so');
      await tester.pumpWidget(
        const MaterialApp(home: StartupScreen(registering: true)),
      );
      expect(find.text('Dukaankaaga waa la diyaarinayaa…'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
