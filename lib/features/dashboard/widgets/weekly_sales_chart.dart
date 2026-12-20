import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';

class SalesTrendPoint {
  const SalesTrendPoint({required this.date, required this.netSales, required this.grossProfit});

  final DateTime date;
  final double netSales;
  final double grossProfit;

  static List<SalesTrendPoint> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final points = <SalesTrendPoint>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final date = DateTime.tryParse('${item['business_date']}');
      if (date == null) continue;
      double num0(Object? v) => v is num ? v.toDouble() : 0;
      points.add(SalesTrendPoint(date: date, netSales: num0(item['net_sales']), grossProfit: num0(item['gross_profit'])));
    }
    return points;
  }
}

String _weekdayLabel(BuildContext context, DateTime date) {
  const so = ['Isn', 'Tal', 'Arb', 'Kha', 'Jim', 'Sab', 'Axa'];
  const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final index = date.weekday - 1;
  return context.tr(so[index], en[index]);
}

class WeeklySalesChart extends StatelessWidget {
  const WeeklySalesChart({super.key, required this.points, required this.weeklyNetSales});

  final List<SalesTrendPoint> points;
  final double weeklyNetSales;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final best = points.reduce((a, b) => b.netSales > a.netSales ? b : a);
    final salesLabel = context.tr('Iib saafi ah', 'Net sales');
    final profitLabel = context.tr('Faa’iido guud', 'Gross profit');
    final summary = '${context.tr('Iibka iyo faa’iidada toddobaadka', 'Weekly sales and profit')}. '
        '${context.tr('Toddobaadkan', 'This week')}: ${money(weeklyNetSales)}. '
        '${context.tr('Maalinta ugu fiican', 'Best day')}: ${_weekdayLabel(context, best.date)} ${money(best.netSales)}.';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('Iibka iyo faa’iidada toddobaadka', 'Weekly sales and profit'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.navy)),
          const SizedBox(height: 4),
          Text('${context.tr('Toddobaadkan', 'This week')}: ${money(weeklyNetSales)}',
              style: const TextStyle(fontSize: 13, color: Color(0xFF3F4F66))),
          const SizedBox(height: 10),
          Wrap(spacing: 16, runSpacing: 4, children: [
            _LegendDot(color: AppTheme.navy, label: salesLabel),
            _LegendDot(color: colors.amber.main, label: profitLabel),
          ]),
          const SizedBox(height: 12),
          Semantics(
            label: summary,
            image: true,
            child: ExcludeSemantics(
              child: SizedBox(
                height: 150,
                width: double.infinity,
                child: CustomPaint(
                  painter: _BarsPainter(
                    points: points,
                    labels: [for (final p in points) _weekdayLabel(context, p.date)],
                    salesColor: AppTheme.navy,
                    profitColor: colors.amber.main,
                    labelStyle: Theme.of(context).textTheme.labelSmall ?? const TextStyle(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('${context.tr('Maalinta ugu fiican', 'Best day')}: ${_weekdayLabel(context, best.date)} · ${money(best.netSales)}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF3F4F66))),
        ]),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF3F4F66))),
      ]);
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.points,
    required this.labels,
    required this.salesColor,
    required this.profitColor,
    required this.labelStyle,
  });

  final List<SalesTrendPoint> points;
  final List<String> labels;
  final Color salesColor;
  final Color profitColor;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    const labelHeight = 20.0;
    final chartHeight = size.height - labelHeight;
    var maxValue = 1.0;
    for (final p in points) {
      if (p.netSales > maxValue) maxValue = p.netSales;
      if (p.grossProfit > maxValue) maxValue = p.grossProfit;
    }
    final grid = Paint()
      ..color = const Color(0xFFE1E6EE)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = chartHeight - chartHeight * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final group = size.width / points.length;
    final barWidth = (group * 0.3).clamp(6.0, 22.0);
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final center = group * i + group / 2;
      final isLast = i == points.length - 1;
      void bar(double value, double x, Color color) {
        final h = (value <= 0 ? 0.0 : value / maxValue * chartHeight).clamp(0.0, chartHeight);
        if (h == 0) return;
        canvas.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTWH(x, chartHeight - h, barWidth, h),
              topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
          Paint()..color = color,
        );
      }

      bar(p.netSales, center - barWidth - 1.5, salesColor);
      bar(p.grossProfit, center + 1.5, profitColor);
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: labelStyle.copyWith(
            fontSize: 11,
            fontWeight: isLast ? FontWeight.w800 : FontWeight.w500,
            color: isLast ? AppTheme.navy : const Color(0xFF3F4F66),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: group);
      tp.paint(canvas, Offset(center - tp.width / 2, chartHeight + 5));
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.points != points || old.labels != labels || old.labelStyle != labelStyle;
}
