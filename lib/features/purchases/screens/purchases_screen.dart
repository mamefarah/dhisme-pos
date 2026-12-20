import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/utils/errors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/models/app_profile.dart';
import '../data/purchase_repository.dart';
import '../models/purchase.dart';
import 'new_purchase_v2_screen.dart';
import 'purchase_detail_screen.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key, required this.profile, this.repository});
  final AppProfile profile;
  final PurchaseRepository? repository;

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  late final _repo = widget.repository ?? PurchaseRepository();
  late Future<List<Purchase>> _future;
  bool get _canRecord => widget.profile.isOwner || widget.profile.isManager;

  @override
  void initState() {
    super.initState();
    _future = _repo.listPurchases();
  }

  void _reload() {
    setState(() {
      _future = _repo.listPurchases();
    });
  }

  Future<void> _record() async {
    final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const NewPurchaseV2Screen()));
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppLanguage.instance,
      builder: (context, _) => FutureBuilder<List<Purchase>>(
        future: _future,
        builder: (context, snapshot) => _scaffold(context, snapshot),
      ),
    );
  }

  Widget _scaffold(
      BuildContext context, AsyncSnapshot<List<Purchase>> snapshot) {
    final hasItems = snapshot.data?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Iibsiyada', 'Purchases')),
        actions: [
          IconButton(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              tooltip: context.tr('Cusboonaysii', 'Refresh'))
        ],
      ),
      body: Builder(
        builder: (context) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 12),
                  Text(
                      friendlyError(snapshot.error!,
                          fallback: context.tr(
                              'Iibsiyada lama soo gelin karin. Fadlan mar kale isku day.',
                              'Could not load purchases. Please try again.')),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                      label:
                          Text(context.tr('Mar kale isku day', 'Try Again'))),
                ]),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final purchases = snapshot.data!;
          if (purchases.isEmpty) {
            return EmptyState(
              icon: Icons.local_shipping_outlined,
              message: _canRecord
                  ? context.tr(
                      'Weli iibsi ma jiro. Diiwaangeli alaabta aad ka heshay alaab-qeybiye si kaydku u kordho.',
                      'No purchases yet. Record stock you receive from a supplier so your stock goes up.')
                  : context.tr('Weli iibsi lama diiwaangelin.',
                      'No purchases recorded yet.'),
              actionLabel: _canRecord
                  ? context.tr('Diiwaangeli iibsi', 'Record purchase')
                  : null,
              onAction: _canRecord ? _record : null,
            );
          }
          final notFullyPaid =
              purchases.where((p) => p.paymentStatus != 'paid').length;
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: purchases.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return _Summary(
                      count: purchases.length, notFullyPaid: notFullyPaid);
                }
                final p = purchases[i - 1];
                return _PurchaseCard(
                  purchase: p,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => PurchaseDetailScreen(purchase: p))),
                );
              },
            ),
          );
        },
      ),
      floatingActionButton: _canRecord && hasItems
          ? FloatingActionButton.extended(
              onPressed: _record,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Iibsi Cusub', 'New Purchase')),
            )
          : null,
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.count, required this.notFullyPaid});
  final int count;
  final int notFullyPaid;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(context.tr('$count iibsi', '$count purchases'),
                style: Theme.of(context).textTheme.titleMedium),
            if (notFullyPaid > 0)
              StatusChip(
                tone: StatusTone.warning,
                label: context.tr('$notFullyPaid aan si buuxda loo bixin',
                    '$notFullyPaid not fully paid'),
              ),
          ]),
    );
  }
}

class _PurchaseCard extends StatelessWidget {
  const _PurchaseCard({required this.purchase, required this.onTap});
  final Purchase purchase;
  final VoidCallback onTap;

  (String, StatusTone) _status(BuildContext context) =>
      switch (purchase.paymentStatus) {
        'paid' => (context.tr('La bixiyay', 'Paid'), StatusTone.success),
        'partial' => (
            context.tr('Qayb la bixiyay', 'Partly paid'),
            StatusTone.warning
          ),
        _ => (context.tr('Lama bixin', 'Unpaid'), StatusTone.danger),
      };

  String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = purchase;
    final theme = Theme.of(context);
    final (label, tone) = _status(context);
    final details = [
      _date(p.purchaseDate),
      if (p.invoiceRef != null && p.invoiceRef!.isNotEmpty) p.invoiceRef!
    ].join('  •  ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  p.supplierName ??
                      context.tr(
                          'Alaab-qeybiye lama dooran', 'No supplier chosen'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(details, style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              StatusChip(label: label, tone: tone),
            ]),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(money(p.totalAmount),
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Icon(Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant),
          ]),
        ]),
      ),
    );
  }
}
