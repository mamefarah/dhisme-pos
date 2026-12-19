import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/utils/errors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/empty_state.dart';
import '../../auth/models/app_profile.dart';
import '../../purchases/screens/purchases_screen.dart';
import '../../suppliers/screens/suppliers_screen.dart';
import '../data/product_repository.dart';
import '../models/product.dart';
import 'categories_screen.dart';
import 'product_detail_screen.dart';
import 'product_form_screen.dart';

enum StockFilter { all, inStock, lowStock, outOfStock }

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key, required this.profile, this.initialFilter = StockFilter.all, this.repository});
  final AppProfile profile;
  final StockFilter initialFilter;
  final ProductRepository? repository;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  late final _repo = widget.repository ?? ProductRepository();
  final _search = TextEditingController();
  late Future<List<Product>> _future;
  late StockFilter _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
    _future = _repo.listProducts();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // The whole catalogue is already loaded, so search filters locally instead of refetching per keystroke.
  void _reload() => setState(() => _future = _repo.listProducts());

  Future<void> _addProduct() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductFormScreen(profile: widget.profile)));
    _reload();
  }

  List<Product> _applyFilter(List<Product> loaded) {
    final q = _search.text.trim().toLowerCase();
    final all = q.isEmpty
        ? loaded
        : loaded
            .where((p) =>
                p.name.toLowerCase().contains(q) ||
                (p.sku?.toLowerCase().contains(q) ?? false) ||
                (p.barcode?.toLowerCase().contains(q) ?? false))
            .toList();
    switch (_filter) {
      case StockFilter.inStock:
        return all.where((p) => !p.needsRestock).toList();
      case StockFilter.lowStock:
        return all.where((p) => p.needsRestock).toList();
      case StockFilter.outOfStock:
        return all.where((p) => p.isOutOfStock).toList();
      case StockFilter.all:
        return all;
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = widget.profile.isOwner || widget.profile.isManager;
    return AnimatedBuilder(
      animation: AppLanguage.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(context.tr('Alaabta & Kaydka', 'Products & Stock')),
          actions: [
            if (canEdit)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                tooltip: context.tr('Doorashooyin kale', 'More options'),
                onSelected: (value) async {
                  if (value == 'suppliers') {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SuppliersScreen(profile: widget.profile)));
                  } else if (value == 'purchases') {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PurchasesScreen(profile: widget.profile)));
                    _reload();
                  } else if (value == 'categories') {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CategoriesScreen(profile: widget.profile)));
                    _reload();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'categories', child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.label_outlined), title: Text(context.tr('Qaybaha', 'Categories')))),
                  PopupMenuItem(value: 'suppliers', child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.local_shipping_outlined), title: Text(context.tr('Alaab-qeybiyeyaasha', 'Suppliers')))),
                  PopupMenuItem(value: 'purchases', child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.shopping_cart_outlined), title: Text(context.tr('Iibsiyada', 'Purchases')))),
                ],
              ),
          ],
        ),
        floatingActionButton: canEdit
            ? FloatingActionButton.extended(
                onPressed: _addProduct,
                icon: const Icon(Icons.add),
                label: Text(context.tr('Ku dar alaab', 'Add product')),
              )
            : null,
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), labelText: context.tr('Raadi alaabta', 'Search products'), isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _FilterChip(label: context.tr('Dhammaan', 'All'), selected: _filter == StockFilter.all, onTap: () => setState(() => _filter = StockFilter.all)),
                  const SizedBox(width: 8),
                  _FilterChip(label: context.tr('Kayd leh', 'In Stock'), selected: _filter == StockFilter.inStock, color: Colors.green, onTap: () => setState(() => _filter = StockFilter.inStock)),
                  const SizedBox(width: 8),
                  _FilterChip(label: context.tr('Kayd yar ama dhammaaday', 'Low or out'), selected: _filter == StockFilter.lowStock, color: Colors.orange, onTap: () => setState(() => _filter = StockFilter.lowStock)),
                  const SizedBox(width: 8),
                  _FilterChip(label: context.tr('Kayd ma leh', 'Out of Stock'), selected: _filter == StockFilter.outOfStock, color: Colors.red, onTap: () => setState(() => _filter = StockFilter.outOfStock)),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: FutureBuilder<List<Product>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.error_outline, size: 48, color: Colors.red),
                        const SizedBox(height: 12),
                        Text(friendlyError(snapshot.error!, fallback: 'Could not load products.'), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(onPressed: _reload, icon: const Icon(Icons.refresh), label: Text(context.tr('Mar kale isku day', 'Try Again'))),
                      ]),
                    ));
                  }
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                  final filtered = _applyFilter(snapshot.data!);
                  if (snapshot.data!.isEmpty) {
                    return EmptyState(message: canEdit ? context.tr('Weli alaab ma jirto. Taabo "Ku dar alaab".', 'No products yet. Tap "Add product".') : context.tr('Weli alaab ma jirto.', 'No products yet.'));
                  }
                  if (filtered.isEmpty) return EmptyState(message: context.tr('Alaab ku habboon filter-kan lama helin.', 'No products match this filter.'));
                  return RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: ListView.builder(
                      // Bottom room so the Add product button never covers the last product.
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final p = filtered[index];
                        return _ProductTile(product: p, onTap: () async {
                          final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ProductDetailScreen(product: p, profile: widget.profile)));
                          if (changed == true) _reload();
                        });
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap, this.color});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      showCheckmark: selected,
      selectedColor: c.withValues(alpha: 0.15),
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? c : Colors.grey.shade400),
      labelStyle: TextStyle(fontSize: 14, fontWeight: selected ? FontWeight.bold : FontWeight.w500, color: Colors.black87),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.product, required this.onTap});
  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = product;
    Color stockColor() {
      if (p.isOutOfStock) return Colors.red.shade700;
      if (p.isLowStock) return Colors.orange.shade700;
      return Colors.green.shade700;
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: stockColor().withValues(alpha: 0.12),
          child: Text(p.unit.substring(0, 1).toUpperCase(), style: TextStyle(color: stockColor(), fontWeight: FontWeight.bold)),
        ),
        title: Row(children: [
          Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold))),
          if (p.isOutOfStock) _badge(context.tr('MA JIRO', 'OUT'), Colors.red.shade700) else if (p.isLowStock) _badge(context.tr('YAR', 'LOW'), Colors.orange.shade700),
        ]),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${context.tr('Kayd', 'Stock')}: ${p.currentStock.toStringAsFixed(p.currentStock % 1 == 0 ? 0 : 2)} ${p.unit}  •  ${money(p.sellingPrice)}', style: const TextStyle(fontSize: 12)),
          if (p.categoryName != null) Text(p.categoryName!, style: const TextStyle(fontSize: 11, color: Colors.black45)),
        ]),
        trailing: const Icon(Icons.chevron_right, color: Colors.black26),
        isThreeLine: p.categoryName != null,
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
      );
}
