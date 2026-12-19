import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/stat_card.dart';
import '../../approvals/screens/approvals_screen.dart';
import '../../auth/models/app_profile.dart';
import '../../customers/screens/customers_screen.dart';
import '../../notifications/data/notifications_repository.dart';
import '../../notifications/screens/notifications_screen.dart';
import '../../products/screens/products_screen.dart';
import '../../sales/screens/sales_history_screen.dart';
import '../data/dashboard_repository.dart';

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
            final cross = MediaQuery.of(context).size.width > 700 ? 3 : 2;
            final daily =
                Map<String, dynamic>.from((s['daily'] as Map?) ?? const {});
            final weekly =
                Map<String, dynamic>.from((s['weekly'] as Map?) ?? const {});
            final quality = Map<String, dynamic>.from(
                (s['quality_flags'] as Map?) ?? const {});
            double amount(dynamic value) => value is num ? value.toDouble() : 0;
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: GridView.count(
                crossAxisCount: cross,
                padding: const EdgeInsets.all(12),
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                children: [
                  StatCard(
                      title: context.tr('Iibka Maanta', 'Today Sales'),
                      value: money(s['today_sales'] ?? 0),
                      icon: Icons.point_of_sale,
                      onTap: _goSales),
                  StatCard(
                      title: context.tr('Lacag Caddaan', 'Cash'),
                      value: money(s['today_cash'] ?? 0),
                      icon: Icons.payments,
                      onTap: _goSales),
                  StatCard(
                      title: context.tr('Bangiga', 'Bank'),
                      value: money(s['today_bank'] ?? 0),
                      icon: Icons.account_balance,
                      onTap: _goSales),
                  StatCard(
                      title: context.tr('Mobile Money', 'Mobile Money'),
                      value: money(s['today_mobile_money'] ?? 0),
                      icon: Icons.phone_android,
                      onTap: _goSales),
                  StatCard(
                      title: context.tr('Iib Deyn ah', 'Credit Sales'),
                      value: money(s['today_credit'] ?? 0),
                      icon: Icons.credit_score,
                      onTap: _goSales),
                  StatCard(
                    title:
                        context.tr('Oggolaansho Sugaya', 'Pending Approvals'),
                    value: '${s['pending_approvals'] ?? 0}',
                    icon: Icons.approval,
                    color: (s['pending_approvals'] ?? 0) > 0
                        ? Colors.orange
                        : null,
                    onTap: isOwner
                        ? () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                ApprovalsScreen(profile: widget.profile)))
                        : null,
                  ),
                  StatCard(
                    title: context.tr(
                        'Alaab Kaydkeedu Yar Yahay', 'Low Stock Items'),
                    value: '${s['low_stock_items'] ?? 0}',
                    icon: Icons.warning_amber,
                    color:
                        (s['low_stock_items'] ?? 0) > 0 ? Colors.orange : null,
                    onTap: () => _goProducts(lowStock: true),
                  ),
                  StatCard(
                    title: context.tr('Deynta Macaamiisha', 'Customer Debt'),
                    value: money(s['customer_debt'] ?? 0),
                    icon: Icons.people,
                    color: (s['customer_debt'] ?? 0) > 0 ? Colors.red : null,
                    onTap: () => _goCustomers(debtOnly: true),
                  ),
                  if (widget.profile.canViewReports) ...[
                    StatCard(
                        title: context.tr(
                            'Iib saafi ah maanta', 'Daily net sales'),
                        value: money(amount(daily['net_sales'])),
                        icon: Icons.receipt_long_outlined,
                        onTap: _goSales),
                    StatCard(
                        title:
                            context.tr('Lacag la ururiyay', 'Cash collected'),
                        value: money(amount(daily['cash_collected'])),
                        icon: Icons.savings_outlined,
                        onTap: _goSales),
                    StatCard(
                        title: context.tr(
                            'Faa’iido guud maanta', 'Daily gross profit'),
                        value: money(amount(daily['gross_profit'])),
                        icon: Icons.trending_up,
                        onTap: _goSales),
                    StatCard(
                        title: context.tr('Qiimaha kaydka', 'Inventory value'),
                        value: money(amount(s['inventory_value'])),
                        icon: Icons.inventory_2_outlined,
                        onTap: () => _goProducts()),
                    StatCard(
                        title: context.tr(
                            'Deyn alaab-qeybiye', 'Supplier payables'),
                        value: money(amount(s['supplier_payables'])),
                        icon: Icons.local_shipping_outlined,
                        onTap: _goProducts),
                    StatCard(
                        title: context.tr('Deyn dhacay', 'Overdue receivables'),
                        value: money(amount(s['overdue_receivables'])),
                        icon: Icons.warning_amber_outlined,
                        color: amount(s['overdue_receivables']) > 0
                            ? Colors.red
                            : null,
                        onTap: () => _goCustomers(debtOnly: true)),
                    if (quality.values
                        .any((value) => value is num && value > 0))
                      StatCard(
                          title: context.tr(
                              'Xog u baahan hubin', 'Data review flags'),
                          value:
                              '${quality.values.whereType<num>().fold<int>(0, (sum, value) => sum + value.toInt())}',
                          icon: Icons.fact_check_outlined,
                          color: Colors.orange,
                          onTap: () => _goSales()),
                    StatCard(
                        title: context.tr(
                            'Faa’iido toddobaadle', 'Weekly gross profit'),
                        value: money(amount(weekly['gross_profit'])),
                        icon: Icons.insights_outlined,
                        onTap: _goSales),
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
