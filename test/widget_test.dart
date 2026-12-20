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

  for (final (size, textScale) in [(const Size(411, 914), 1.0), (const Size(360, 640), 1.0), (const Size(360, 560), 2.0)]) {
    testWidgets(
      'the startup logo continues the Android splash: 155 dp at screen centre (${size.width.toInt()}x${size.height.toInt()}, text x$textScale)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = size * 2.625;
        tester.view.devicePixelRatio = 2.625;
        tester.view.padding = const FakeViewPadding(top: 63, bottom: 63);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await AppLanguage.instance.setLanguage('so');
        await tester.pumpWidget(const MaterialApp(home: StartupScreen()));
        final logo = tester.getRect(find.byKey(const ValueKey('startup-logo')));
        expect(logo.size, const Size(155, 155));
        expect(logo.center.dx, closeTo(size.width / 2, 0.5));
        expect(logo.center.dy, closeTo(size.height / 2, 0.5),
            reason: 'Android centres the splash icon on the whole window, not the safe area');
        expect(find.text('Dukaan Dhisme POS').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
