import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/status_chip.dart';

/// Counted minus expected cash, compared in whole cents so 5,423.20 vs
/// 5,423.2 is an exact match rather than a floating-point difference.
class CashDifferenceChip extends StatelessWidget {
  const CashDifferenceChip({super.key, required this.expected, required this.counted});
  final double expected;
  final double counted;

  @override
  Widget build(BuildContext context) {
    final diffCents = (counted * 100).round() - (expected * 100).round();
    final amount = money(diffCents.abs() / 100);
    if (diffCents == 0) {
      return StatusChip(tone: StatusTone.success, label: context.tr('Isku mid', 'Exact match'));
    }
    if (diffCents < 0) {
      return StatusChip(tone: StatusTone.danger, icon: Icons.trending_down, label: context.tr('Wuu yar yahay $amount', 'Short by $amount'));
    }
    return StatusChip(tone: StatusTone.warning, icon: Icons.trending_up, label: context.tr('Wuu badan yahay $amount', 'Over by $amount'));
  }
}
