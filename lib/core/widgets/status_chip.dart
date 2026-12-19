import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum StatusTone { success, warning, danger, info, neutral }

/// Status label that always carries an icon, so meaning never depends on
/// colour alone.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.tone, this.icon});

  final String label;
  final StatusTone tone;
  final IconData? icon;

  static IconData defaultIcon(StatusTone tone) => switch (tone) {
        StatusTone.success => Icons.check_circle_outline,
        StatusTone.warning => Icons.warning_amber_rounded,
        StatusTone.danger => Icons.error_outline,
        StatusTone.info => Icons.info_outline,
        StatusTone.neutral => Icons.circle_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final (bg, fg) = switch (tone) {
      StatusTone.success => (colors.success.container, colors.success.onContainer),
      StatusTone.warning => (colors.warning.container, colors.warning.onContainer),
      StatusTone.danger => (colors.danger.container, colors.danger.onContainer),
      StatusTone.info => (colors.info.container, colors.info.onContainer),
      StatusTone.neutral => (const Color(0xFFE9EEF5), const Color(0xFF2F3E55)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon ?? defaultIcon(tone), size: 14, color: fg),
        const SizedBox(width: 4),
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
        ),
      ]),
    );
  }
}
