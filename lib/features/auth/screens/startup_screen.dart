import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/app_language.dart';
import '../../../core/theme/app_theme.dart';

class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key, this.registering = false});

  static const double _logoSize = 155;

  final bool registering;

  @override
  Widget build(BuildContext context) {
    final progressLabel = registering
        ? context.tr(
            'Dukaankaaga waa la diyaarinayaa…',
            'Setting up your store…',
          )
        : context.tr('App-ka waa la furayaa…', 'Starting the app…');
    final textTheme = Theme.of(context).textTheme;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppTheme.navy,
        // Android 12+ draws the splash logo at 155 dp in the centre of the whole window
        // (see splash_android12.png). Drawing it at the same size and position makes the
        // native-to-Flutter handoff seamless; the rest scrolls below it when space is short.
        body: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    24, 0, 24, 24 + MediaQuery.paddingOf(context).bottom),
                child: Column(
                  children: [
                    SizedBox(height: (box.maxHeight - _logoSize) / 2),
                    ClipRRect(
                      key: const ValueKey('startup-logo'),
                      borderRadius:
                          BorderRadius.circular(_logoSize * 140 / 620),
                      child: Image.asset(
                        'assets/icon/splash_logo.png',
                        width: _logoSize,
                        height: _logoSize,
                        excludeFromSemantics: true,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Dukaan Dhisme POS',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 36),
                    ExcludeSemantics(
                      child: SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(
                          color: context.appColors.amber.main,
                          strokeWidth: 2.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        progressLabel,
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: const Color(0xFFC8D3E3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
