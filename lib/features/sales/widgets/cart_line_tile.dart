import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/etb_total_bar.dart';
import '../../../core/widgets/product_photo.dart';
import '../../products/models/product.dart';
import 'product_grid_card.dart';

class CartLineTile extends StatelessWidget {
  const CartLineTile({
    super.key,
    required this.product,
    required this.quantity,
    required this.totalCents,
    required this.onIncrement,
    required this.onDecrement,
    required this.onEditQuantity,
  });

  final Product product;
  final double quantity;
  final int totalCents;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onEditQuantity;

  @override
  Widget build(BuildContext context) {
    final removes = quantity <= 1;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 56, child: ProductPhoto(name: product.name, imageUrl: product.imageUrl, aspectRatio: 1)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.navy, height: 1.2)),
                const SizedBox(height: 2),
                Text('${money(product.sellingPrice)} / ${product.unit}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF3F4F66))),
              ]),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: EtbAmount(cents: totalCents, color: AppTheme.navy, amountSize: 17, alignment: Alignment.centerRight),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            IconButton.filledTonal(
              onPressed: onDecrement,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: removes ? context.tr('Ka saar cart-ka', 'Remove from cart') : context.tr('Yaree', 'Decrease'),
              icon: Icon(removes ? Icons.delete_outline : Icons.remove, size: 22),
            ),
            Semantics(
              button: true,
              label: '${context.tr('Tirada', 'Quantity')} ${formatQuantity(quantity)} ${product.unit}. ${context.tr('Taabo si aad u beddesho', 'Tap to change')}',
              child: ExcludeSemantics(
                child: InkWell(
                  onTap: onEditQuantity,
                  borderRadius: BorderRadius.circular(10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 72, minHeight: 48),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text('${formatQuantity(quantity)} ${product.unit}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.navy, decoration: TextDecoration.underline)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton.filledTonal(
              onPressed: onIncrement,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: context.tr('Kordhi', 'Increase'),
              icon: const Icon(Icons.add, size: 22),
            ),
          ]),
        ]),
      ),
    );
  }
}
