import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const phoneWidth = 360.0;
const phoneHeight = 740.0;
const phoneRatio = 3.0;
const statusBarHeight = 24.0;
const gestureBarHeight = 16.0;
const keypadHeight = 268.0;

Future<void> loadAndroidFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String file) async =>
      ByteData.sublistView(await File('$dir/$file').readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final f in const [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Light.ttf',
    'Roboto-Italic.ttf',
  ]) {
    if (File('$dir/$f').existsSync()) roboto.addFont(read(f));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'));
  await icons.load();
}

ThemeData withAndroid(ThemeData base) => base.copyWith(
    platform: TargetPlatform.android,
    textTheme: base.textTheme.apply(fontFamily: 'Roboto'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Roboto'));

void configurePhone(WidgetTester tester) {
  tester.view.devicePixelRatio = phoneRatio;
  tester.view.physicalSize = const Size(phoneWidth * phoneRatio, phoneHeight * phoneRatio);
  tester.view.padding = const FakeViewPadding(
      top: statusBarHeight * phoneRatio, bottom: gestureBarHeight * phoneRatio);
  tester.view.viewPadding = tester.view.padding;
  tester.view.viewInsets = FakeViewPadding.zero;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPadding();
    tester.view.resetViewPadding();
    tester.view.resetViewInsets();
  });
}

Future<void> setKeyboard(WidgetTester tester, {required bool open}) async {
  tester.view.viewInsets = open
      ? const FakeViewPadding(bottom: keypadHeight * phoneRatio)
      : FakeViewPadding.zero;
  await tester.pumpAndSettle();
}

class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.boundaryKey, required this.child});
  final GlobalKey boundaryKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery.fromView(
        view: View.of(context),
        child: Builder(builder: (context) {
          final keyboard = MediaQuery.of(context).viewInsets.bottom > 0;
          return RepaintBoundary(
            key: boundaryKey,
            child: Stack(textDirection: TextDirection.ltr, children: [
              Positioned.fill(child: child),
              const Positioned(top: 0, left: 0, right: 0, height: statusBarHeight, child: _StatusBar()),
              if (keyboard)
                const Positioned(bottom: 0, left: 0, right: 0, height: keypadHeight, child: _MockKeypad())
              else
                Positioned(
                  bottom: 5, left: 0, right: 0,
                  child: Center(child: Container(width: 110, height: 4, decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(2)))),
                ),
            ]),
          );
        }),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar();
  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: Color(0x33000000),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('9:41', style: TextStyle(fontFamily: 'Roboto', fontSize: 12, color: Colors.white, decoration: TextDecoration.none)),
            Icon(Icons.signal_cellular_alt, size: 14, color: Colors.white),
          ]),
        ),
      );
}

class _MockKeypad extends StatelessWidget {
  const _MockKeypad();
  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      [',', '0', '.'],
    ];
    Widget key(String k) => Expanded(
          child: Container(
            margin: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: const Color(0xFFF1F3F4), borderRadius: BorderRadius.circular(12)),
            alignment: Alignment.center,
            child: Text(k, style: const TextStyle(fontFamily: 'Roboto', fontSize: 22, color: Colors.black87, decoration: TextDecoration.none)),
          ),
        );
    return ColoredBox(
      color: const Color(0xFFD7DADD),
      child: Column(children: [
        const SizedBox(height: 4),
        const Text('On-screen number pad (mock, 268 dp)', style: TextStyle(fontFamily: 'Roboto', fontSize: 10, color: Colors.black54, decoration: TextDecoration.none)),
        for (final r in rows) Expanded(child: Row(children: [for (final k in r) key(k)])),
        const SizedBox(height: gestureBarHeight),
      ]),
    );
  }
}

Future<void> pumpPhone(
  WidgetTester tester,
  Widget app, {
  required GlobalKey boundaryKey,
}) async {
  configurePhone(tester);
  await tester.pumpWidget(PhoneFrame(boundaryKey: boundaryKey, child: app));
  await tester.pumpAndSettle();
}

Future<void> savePng(WidgetTester tester, GlobalKey key, String path) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: phoneRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(path)..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Collects layout-overflow reports instead of failing the test, so a "before"
/// screenshot can show exactly what a user would see and the amount lost.
class OverflowLog {
  final List<String> pixels = [];

  void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.exceptionAsString();
      final match = RegExp(r'overflowed by ([\d.]+) pixels').firstMatch(text);
      if (match != null) {
        pixels.add(match.group(1)!);
      } else {
        previous?.call(details);
      }
    };
    addTearDown(() => FlutterError.onError = previous);
  }
}
