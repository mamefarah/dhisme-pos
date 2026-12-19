import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/etb_total_bar.dart';
import '../../../core/widgets/product_photo.dart';
import '../../../core/widgets/status_chip.dart';
import '../../products/models/product.dart';

String formatQuantity(double v) =>
    v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

class ProductGridCard extends StatelessWidget {
  const ProductGridCard({super.key, required this.product, required this.inCart, required this.onAdd});

  final Product product;
  final double inCart;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final out = product.isOutOfStock;
    final stock = '${formatQuantity(product.currentStock)} ${product.unit}';
    final priceLabel = money(product.sellingPrice);
    return Semantics(
      button: true,
      enabled: !out,
      label: out
          ? '${product.name}, $priceLabel, ${context.tr('waa dhamaaday', 'out of stock')}'
          : '${product.name}, $priceLabel, $stock${inCart > 0 ? ', ${context.tr('cart-ka ku jira', 'in cart')} ${formatQuantity(inCart)}' : ''}',
      child: ExcludeSemantics(
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: out ? null : onAdd,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Stack(children: [
                ProductPhoto(name: product.name, imageUrl: product.imageUrl, dimmed: out),
                if (inCart > 0)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: context.appColors.amber.main, borderRadius: BorderRadius.circular(14)),
                      child: Text(formatQuantity(inCart),
                          style: const TextStyle(color: AppTheme.navy, fontWeight: FontWeight.w800, fontSize: 14)),
                    ),
                  ),
              ]),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: box.maxWidth - 20,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(product.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.navy, height: 1.2)),
                          const SizedBox(height: 4),
                          EtbAmount(cents: displayCents(product.sellingPrice), color: AppTheme.navy, amountSize: 17),
                          const SizedBox(height: 6),
                          if (out)
                            StatusChip(label: context.tr('Waa dhamaaday', 'Out of stock'), tone: StatusTone.danger)
                          else if (product.isLowStock)
                            StatusChip(label: '${context.tr('Kayd yar', 'Low')}: $stock', tone: StatusTone.warning)
                          else
                            Text('${context.tr('Kayd', 'In stock')}: $stock',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: Color(0xFF3F4F66))),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
