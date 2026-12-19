import 'package:flutter/material.dart';
import 'core/i18n/app_language.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/screens/auth_gate.dart';
import 'features/auth/screens/config_missing_screen.dart';
import 'features/auth/screens/startup_screen.dart';

class DhismePosApp extends StatefulWidget {
  const DhismePosApp({super.key, required this.isConfigured});

  final bool isConfigured;

  @override
  State<DhismePosApp> createState() => _DhismePosAppState();
}

class _DhismePosAppState extends State<DhismePosApp> {
  late final Future<void> _loadLanguage;

  @override
  void initState() {
    super.initState();
    _loadLanguage = AppLanguage.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppLanguage.instance,
      builder: (context, _) => MaterialApp(
        title: 'Dukaan Dhisme POS',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: widget.isConfigured
            ? FutureBuilder<void>(
                future: _loadLanguage,
                builder: (context, snapshot) =>
                    snapshot.connectionState == ConnectionState.done
                    ? const AuthGate()
                    : const StartupScreen(),
              )
            : const ConfigMissingScreen(),
      ),
    );
  }
}
