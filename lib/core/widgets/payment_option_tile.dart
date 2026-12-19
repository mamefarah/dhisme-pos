import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Large, single-choice payment control (96 dp tall) with a check mark and a
/// heavier border when selected.
class PaymentOptionTile extends StatelessWidget {
  const PaymentOptionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool selected;
  /// Null disables the tile.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: subtitle == null ? title : '$title, $subtitle',
      child: ExcludeSemantics(
        child: Material(
          color: selected ? colors.amber.container : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? AppTheme.navy : const Color(0xFFC3CAD6),
              width: selected ? 2.5 : 1,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 96),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Stack(children: [
                  Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(icon, size: 34, color: AppTheme.navy),
                      const SizedBox(height: 6),
                      Text(title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.navy, height: 1.15)),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, color: Color(0xFF3F4F66), height: 1.2)),
                      ],
                    ]),
                  ),
                  if (selected)
                    const Positioned(top: 0, right: 0, child: Icon(Icons.check_circle, size: 22, color: AppTheme.navy)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
