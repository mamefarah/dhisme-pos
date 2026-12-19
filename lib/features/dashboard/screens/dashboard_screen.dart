import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/etb_total_bar.dart';
import '../../../core/widgets/status_chip.dart';
import '../../approvals/screens/approvals_screen.dart';
import '../../auth/models/app_profile.dart';
import '../../customers/screens/customers_screen.dart';
import '../../notifications/data/notifications_repository.dart';
import '../../notifications/screens/notifications_screen.dart';
import '../../products/screens/products_screen.dart';
import '../../reports/screens/reports_screen.dart';
import '../../sales/screens/sales_history_screen.dart';
import '../../suppliers/screens/suppliers_screen.dart';
import '../data/dashboard_repository.dart';
import '../widgets/weekly_sales_chart.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.profile,
    this.repository,
    this.notificationsRepository,
  });
  final AppProfile profile;
  final DashboardRepository? repository;
  final NotificationsRepository? notificationsRepository;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late final _repo = widget.repository ?? DashboardRepository();
  late final _notifRepo =
      widget.notificationsRepository ?? NotificationsRepository();
  late Future<Map<String, dynamic>> _future;
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _future = _repo.stats(ownerMode: widget.profile.canViewReports);
    _refreshUnread();
  }

  Future<void> _refreshUnread() async {
    try {
      final count = await _notifRepo.unreadCount();
      if (mounted) setState(() => _unreadCount = count);
    } catch (_) {}
  }

  void _reload() {
    setState(
        () => _future = _repo.stats(ownerMode: widget.profile.canViewReports));
    _refreshUnread();
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
    _refreshUnread();
  }

  void _goSales() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SalesHistoryScreen(profile: widget.profile)));

  void _goProducts({bool lowStock = false}) =>
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ProductsScreen(
            profile: widget.profile,
            initialFilter: lowStock ? StockFilter.lowStock : StockFilter.all),
      ));

  void _goReports() => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReportsScreen(profile: widget.profile)));

  void _goSuppliers() => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SuppliersScreen(profile: widget.profile)));

  void _goCustomers({bool debtOnly = false}) =>
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            CustomersScreen(profile: widget.profile, initialDebtOnly: debtOnly),
      ));

  @override
  Widget build(BuildContext context) {
    final isOwner = widget.profile.isOwner;
    return AnimatedBuilder(
      animation: AppLanguage.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(isOwner
              ? context.tr('Dashboard-ka Milkiilaha', 'Owner Dashboard')
              : context.tr('Dashboard', 'Dashboard')),
          actions: [
            IconButton(
              onPressed: _openNotifications,
              tooltip: context.tr('Ogeysiisyo', 'Notifications'),
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.notifications_outlined),
                  if (_unreadCount > 0)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.error,
                            shape: BoxShape.circle),
                        constraints:
                            const BoxConstraints(minWidth: 16, minHeight: 16),
                        child: Text(
                          _unreadCount > 99 ? '99+' : '$_unreadCount',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
                tooltip: context.tr('Cusboonaysii', 'Refresh')),
          ],
        ),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline,
                        size: 48, color: Colors.red),
                    const SizedBox(height: 12),
                    Text(
                        context.tr('Dashboard-ka lama soo gelin karin.',
                            'Could not load dashboard.'),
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
            final s = snapshot.data!;
            final daily =
                Map<String, dynamic>.from((s['daily'] as Map?) ?? const {});
            final weekly =
                Map<String, dynamic>.from((s['weekly'] as Map?) ?? const {});
            final quality = Map<String, dynamic>.from(
                (s['quality_flags'] as Map?) ?? const {});
            final trend = SalesTrendPoint.listFrom(s['weekly_sales_profit_trend']);
            final qualityFlags = quality.values
                .whereType<num>()
                .fold<int>(0, (sum, value) => sum + value.toInt());
            final pendingApprovals = (s['pending_approvals'] ?? 0) as num;
            final lowStock = (s['low_stock_items'] ?? 0) as num;
            final customerDebt = (s['customer_debt'] ?? 0) as num;
            final colors = context.appColors;
            final isReports = widget.profile.canViewReports;
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  _TodayHero(
                    total: _cents(s['today_sales']),
                    cash: _cents(s['today_cash']),
                    bank: _cents(s['today_bank']),
                    mobile: _cents(s['today_mobile_money']),
                    credit: _cents(s['today_credit']),
                    onTap: _goSales,
                  ),
                  const SizedBox(height: 20),
                  _SectionTitle(context.tr('U baahan fiiro gaar ah', 'Needs your attention')),
                  _AttentionRow(
                    icon: Icons.approval,
                    title: context.tr('Oggolaansho Sugaya', 'Pending Approvals'),
                    value: '$pendingApprovals',
                    tone: pendingApprovals > 0 ? StatusTone.warning : StatusTone.neutral,
                    onTap: isOwner
                        ? () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => ApprovalsScreen(profile: widget.profile)))
                        : null,
                  ),
                  _AttentionRow(
                    icon: Icons.warning_amber,
                    title: context.tr('Alaab yar ama dhammaatay', 'Low or out of stock'),
                    value: '$lowStock',
                    tone: lowStock > 0 ? StatusTone.warning : StatusTone.neutral,
                    onTap: () => _goProducts(lowStock: true),
                  ),
                  _AttentionRow(
                    icon: Icons.people,
                    title: context.tr('Deynta Macaamiisha', 'Customer Debt'),
                    cents: _cents(customerDebt),
                    tone: customerDebt > 0 ? StatusTone.danger : StatusTone.neutral,
                    onTap: () => _goCustomers(debtOnly: true),
                  ),
                  if (isReports && qualityFlags > 0)
                    _AttentionRow(
                      icon: Icons.fact_check_outlined,
                      title: context.tr('Xog u baahan hubin', 'Data review flags'),
                      value: '$qualityFlags',
                      tone: StatusTone.warning,
                      onTap: _goSales,
                    ),
                  if (isReports && trend.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    WeeklySalesChart(points: trend, weeklyNetSales: _amount(weekly['net_sales'])),
                  ],
                  if (isReports) ...[
                    const SizedBox(height: 20),
                    _SectionTitle(context.tr('Xaaladda ganacsiga', 'Business health')),
                    _MetricRow(children: [
                      _MetricTile(
                          icon: Icons.receipt_long_outlined,
                          title: context.tr('Iib saafi ah maanta', 'Daily net sales'),
                          cents: _cents(daily['net_sales']),
                          onTap: _goSales),
                      _MetricTile(
                          icon: Icons.savings_outlined,
                          title: context.tr('Lacag la ururiyay', 'Cash collected'),
                          cents: _cents(daily['cash_collected']),
                          onTap: _goSales),
                    ]),
                    _MetricRow(children: [
                      _MetricTile(
                          icon: Icons.trending_up,
                          title: context.tr('Faa’iido guud maanta', 'Daily gross profit'),
                          cents: _cents(daily['gross_profit']),
                          onTap: _goReports),
                      _MetricTile(
                          icon: Icons.insights_outlined,
                          title: context.tr('Faa’iido toddobaadle', 'Weekly gross profit'),
                          cents: _cents(weekly['gross_profit']),
                          onTap: _goReports),
                    ]),
                    _MetricRow(children: [
                      _MetricTile(
                          icon: Icons.inventory_2_outlined,
                          title: context.tr('Qiimaha kaydka', 'Inventory value'),
                          cents: _cents(s['inventory_value']),
                          onTap: () => _goProducts()),
                      _MetricTile(
                          icon: Icons.local_shipping_outlined,
                          title: context.tr('Deyn alaab-qeybiye', 'Supplier payables'),
                          cents: _cents(s['supplier_payables']),
                          onTap: _goSuppliers),
                    ]),
                    _MetricRow(children: [
                      _MetricTile(
                          icon: Icons.warning_amber_outlined,
                          title: context.tr('Deyn dhacay', 'Overdue receivables'),
                          cents: _cents(s['overdue_receivables']),
                          valueColor: _amount(s['overdue_receivables']) > 0 ? colors.danger.main : null,
                          onTap: () => _goCustomers(debtOnly: true)),
                    ]),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

double _amount(dynamic value) => value is num ? value.toDouble() : 0;

int _cents(dynamic value) => value is num ? displayCents(value) : 0;

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          header: true,
          child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.navy)),
        ),
      );
}

class _TodayHero extends StatelessWidget {
  const _TodayHero({
    required this.total,
    required this.cash,
    required this.bank,
    required this.mobile,
    required this.credit,
    required this.onTap,
  });

  final int total;
  final int cash;
  final int bank;
  final int mobile;
  final int credit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final amber = context.appColors.amber.main;
    return Material(
      color: AppTheme.navy,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.point_of_sale, color: amber, size: 22),
              const SizedBox(width: 8),
              Text(context.tr('Iibka Maanta', 'Today Sales'),
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 8),
            EtbAmount(cents: total, color: amber, amountSize: 38, unitColor: Colors.white),
            const SizedBox(height: 12),
            const Divider(height: 1, color: Color(0x33FFFFFF)),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _ChannelStat(icon: Icons.payments, label: context.tr('Lacag Caddaan', 'Cash'), cents: cash)),
              const SizedBox(width: 12),
              Expanded(child: _ChannelStat(icon: Icons.account_balance, label: context.tr('Bangiga', 'Bank'), cents: bank)),
            ]),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _ChannelStat(icon: Icons.phone_android, label: context.tr('Mobile Money', 'Mobile Money'), cents: mobile)),
              const SizedBox(width: 12),
              Expanded(child: _ChannelStat(icon: Icons.credit_score, label: context.tr('Iib Deyn ah', 'Credit Sales'), cents: credit)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _ChannelStat extends StatelessWidget {
  const _ChannelStat({required this.icon, required this.label, required this.cents});
  final IconData icon;
  final String label;
  final int cents;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 18, color: const Color(0xFFD5DCE8))),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Color(0xFFD5DCE8), fontSize: 12)),
            const SizedBox(height: 2),
            EtbAmount(cents: cents, color: Colors.white, amountSize: 17),
          ]),
        ),
      ]);
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    required this.icon,
    required this.title,
    required this.tone,
    this.value,
    this.cents,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final StatusTone tone;
  final String? value;
  final int? cents;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final (bg, fg) = switch (tone) {
      StatusTone.warning => (colors.warning.container, colors.warning.onContainer),
      StatusTone.danger => (colors.danger.container, colors.danger.onContainer),
      _ => (const Color(0xFFE9EEF5), const Color(0xFF2F3E55)),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: Icon(icon, size: 22, color: fg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.navy)),
              ),
              const SizedBox(width: 8),
              if (cents != null)
                Flexible(child: EtbAmount(cents: cents!, color: tone == StatusTone.danger ? colors.danger.main : AppTheme.navy, amountSize: 18, alignment: Alignment.centerRight))
              else
                Text(value ?? '', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: tone == StatusTone.warning ? colors.warning.main : AppTheme.navy)),
              if (onTap != null) const Icon(Icons.chevron_right, color: Color(0xFF6B7890)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < 2; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: i < children.length ? children[i] : const SizedBox.shrink()),
            ],
          ]),
        ),
      );
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.icon, required this.title, required this.cents, required this.onTap, this.valueColor});
  final IconData icon;
  final String title;
  final int cents;
  final VoidCallback onTap;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, size: 20, color: AppTheme.navy),
                const SizedBox(width: 8),
                Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFF3F4F66), fontWeight: FontWeight.w500))),
              ]),
              const SizedBox(height: 10),
              EtbAmount(cents: cents, color: valueColor ?? AppTheme.navy, amountSize: 20),
            ]),
          ),
        ),
      );
}
