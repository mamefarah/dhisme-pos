import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/money.dart';

/// An ETB amount that scales down instead of truncating, so the digits are
/// never replaced by an ellipsis.
class EtbAmount extends StatelessWidget {
  const EtbAmount({
    super.key,
    required this.cents,
    required this.color,
    this.amountSize = 28,
    this.alignment = Alignment.centerLeft,
    this.unitColor,
  });

  final int cents;
  final Color color;
  final double amountSize;
  final Alignment alignment;
  final Color? unitColor;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text.rich(
        TextSpan(children: [
          TextSpan(
            text: moneyPlainCents(cents),
            style: TextStyle(fontSize: amountSize, fontWeight: FontWeight.w800, color: color, height: 1.1),
          ),
          TextSpan(
            text: ' ETB',
            style: TextStyle(fontSize: amountSize * 0.5, fontWeight: FontWeight.w700, color: unitColor ?? color, height: 1.1),
          ),
        ]),
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}

/// The checkout total, shown in one consistent place and style on every
/// checkout step.
class EtbTotalBar extends StatelessWidget {
  const EtbTotalBar({
    super.key,
    required this.label,
    required this.cents,
    this.detail,
    this.compact = false,
  });

  final String label;
  final int cents;
  final String? detail;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final amber = context.appColors.amber.main;
    final amountSize = compact ? 26.0 : 34.0;
    return Semantics(
      container: true,
      label: '$label ${moneyPlainCents(cents)} ETB',
      child: ExcludeSemantics(
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 10 : 14),
          decoration: BoxDecoration(color: AppTheme.navy, borderRadius: BorderRadius.circular(16)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(label, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: EtbAmount(
                      cents: cents,
                      color: amber,
                      amountSize: amountSize,
                      alignment: Alignment.centerRight,
                      unitColor: Colors.white,
                    ),
                  ),
                ],
              ),
              if (detail != null) ...[
                const SizedBox(height: 4),
                Text(detail!, textAlign: TextAlign.right, style: const TextStyle(color: Color(0xFFD5DCE8), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
