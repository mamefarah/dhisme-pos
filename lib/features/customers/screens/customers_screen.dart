import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/utils/errors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/models/app_profile.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import 'customer_detail_screen.dart';
import 'customer_form_screen.dart';
import 'record_payment_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen(
      {super.key,
      required this.profile,
      this.initialDebtOnly = false,
      this.repository});
  final AppProfile profile;
  final bool initialDebtOnly;
  final CustomerRepository? repository;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  late final _repo = widget.repository ?? CustomerRepository();
  final _search = TextEditingController();
  late Future<List<Customer>> _future;
  late bool _debtOnly;

  @override
  void initState() {
    super.initState();
    _debtOnly = widget.initialDebtOnly;
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _future = _repo.listCustomers(search: _search.text, debtOnly: _debtOnly);
    });
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = widget.profile.isOwner || widget.profile.isManager;
    return AnimatedBuilder(
      animation: AppLanguage.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(context.tr('Macaamiisha & Deynta', 'Customers & Debt')),
          actions: [
            if (canEdit)
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: context.tr('Ku dar macmiil', 'Add customer'),
                onPressed: () async {
                  final added = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                          builder: (_) =>
                              CustomerFormScreen(profile: widget.profile)));
                  if (added == true) _reload();
                },
              ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: context.tr(
                      'Ku raadi magac ama telefoon', 'Search by name or phone'),
                  isDense: true,
                ),
                onChanged: (_) => _reload(),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _FilterChip(
                      label: context.tr('Dhammaan', 'All'),
                      selected: !_debtOnly,
                      onTap: () => setState(() {
                            _debtOnly = false;
                            _reload();
                          })),
                  const SizedBox(width: 8),
                  _FilterChip(
                      label: context.tr('Deyn leh', 'Has debt'),
                      selected: _debtOnly,
                      color: Colors.red,
                      onTap: () => setState(() {
                            _debtOnly = true;
                            _reload();
                          })),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: FutureBuilder<List<Customer>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.error_outline,
                              size: 48, color: Colors.red),
                          const SizedBox(height: 12),
                          Text(
                              friendlyError(snapshot.error!,
                                  fallback: 'Could not load customers.'),
                              textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                              onPressed: _reload,
                              icon: const Icon(Icons.refresh),
                              label: Text(context.tr(
                                  'Mar kale isku day', 'Try Again'))),
                        ]),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final customers = snapshot.data!;
                  if (customers.isEmpty && _search.text.isEmpty && !_debtOnly) {
                    return EmptyState(
                        message: canEdit
                            ? context.tr(
                                'Weli macmiil ma jiro. Taabo + si aad macmiilka koowaad ugu darto.',
                                'No customers yet. Tap + to add your first customer.')
                            : context.tr(
                                'Weli macmiil ma jiro.', 'No customers yet.'));
                  }
                  if (customers.isEmpty) {
                    return EmptyState(
                        message: context.tr(
                            'Macmiil ku habboon raadinta lama helin.',
                            'No customers match your search.'));
                  }
                  final showSummary = _search.text.trim().isEmpty;
                  return RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      itemCount: customers.length + (showSummary ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (showSummary && index == 0) {
                          return _DebtSummary(customers: customers);
                        }
                        final c = customers[index - (showSummary ? 1 : 0)];
                        return _CustomerTile(
                          customer: c,
                          onTap: () async {
                            final changed = await Navigator.of(context)
                                .push<bool>(MaterialPageRoute(
                                    builder: (_) => CustomerDetailScreen(
                                        customer: c, profile: widget.profile)));
                            if (changed == true) _reload();
                          },
                          onRecordPayment: () async {
                            final recorded = await Navigator.of(context)
                                .push<bool>(MaterialPageRoute(
                                    builder: (_) =>
                                        RecordPaymentScreen(customer: c)));
                            if (recorded == true) _reload();
                          },
                        );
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
  const _FilterChip(
      {required this.label,
      required this.selected,
      required this.onTap,
      this.color});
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
      labelStyle: TextStyle(
          fontSize: 14,
          fontWeight: selected ? FontWeight.bold : FontWeight.w500,
          color: Colors.black87),
    );
  }
}

class _DebtSummary extends StatelessWidget {
  const _DebtSummary({required this.customers});
  final List<Customer> customers;

  @override
  Widget build(BuildContext context) {
    final owing = customers.where((c) => c.hasDebt).toList();
    final total = owing.fold<double>(0, (sum, c) => sum + c.totalBalance);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              owing.isEmpty
                  ? context.tr('Qofna deyn kuma laha', 'Nobody owes you money')
                  : context.tr('${owing.length} macmiil ayaa deyn leh',
                      '${owing.length} customers owe'),
              style: theme.textTheme.titleMedium,
            ),
            if (owing.isNotEmpty)
              StatusChip(
                  tone: StatusTone.warning,
                  icon: Icons.account_balance_wallet_outlined,
                  label: '${context.tr('Wadar', 'Total')} ${money(total)}'),
          ]),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile(
      {required this.customer,
      required this.onTap,
      required this.onRecordPayment});
  final Customer customer;
  final VoidCallback onTap;
  final VoidCallback onRecordPayment;

  (String, StatusTone) _status(BuildContext context) {
    final c = customer;
    if (c.creditBlocked) {
      return (
        context.tr('Deynta waa la xiray', 'Credit blocked'),
        StatusTone.danger
      );
    }
    if (c.hasLimit && c.totalBalance > c.creditLimit) {
      return (
        context.tr('Xadka wuu dhaafay', 'Over credit limit'),
        StatusTone.danger
      );
    }
    if (c.hasDebt) {
      return (context.tr('Deyn leh', 'Has debt'), StatusTone.warning);
    }
    return (context.tr('Wax deyn ah kuma laha', 'Paid up'), StatusTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final theme = Theme.of(context);
    final (label, tone) = _status(context);
    final contact = [
      if (c.phone != null) c.phone!,
      if (c.location != null) c.location!
    ].join(' • ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: c.isActive
                                ? null
                                : theme.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 2),
                    Text(
                        contact.isNotEmpty
                            ? contact
                            : context.tr(
                                'Xog xiriir ma jirto', 'No contact info'),
                        style: theme.textTheme.bodySmall),
                  ]),
            ),
            const SizedBox(width: 12),
            Text(money(c.totalBalance),
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  StatusChip(label: label, tone: tone),
                  if (!c.isActive)
                    StatusChip(
                        label: context.tr('Aan shaqayn', 'Inactive'),
                        tone: StatusTone.neutral),
                ]),
                if (c.hasDebt)
                  OutlinedButton.icon(
                    onPressed: onRecordPayment,
                    icon: const Icon(Icons.payments_outlined),
                    label:
                        Text(context.tr('Diiwaangeli lacag', 'Record payment')),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48)),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
