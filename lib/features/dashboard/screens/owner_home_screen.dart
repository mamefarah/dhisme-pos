import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../approvals/data/approval_repository.dart';
import '../../auth/models/app_profile.dart';
import '../../customers/screens/customers_screen.dart';
import '../../products/screens/products_screen.dart';
import '../../sales/screens/sales_history_screen.dart';
import '../../settings/screens/settings_screen.dart';
import 'dashboard_screen.dart';

class OwnerHomeScreen extends StatefulWidget {
  const OwnerHomeScreen({super.key, required this.profile, this.approvalRepository});
  final AppProfile profile;
  final ApprovalRepository? approvalRepository;

  @override
  State<OwnerHomeScreen> createState() => _OwnerHomeScreenState();
}

class _OwnerHomeScreenState extends State<OwnerHomeScreen> {
  late final _approvals = widget.approvalRepository ?? ApprovalRepository();
  int _index = 0;
  int _pendingApprovals = 0;
  // Tabs are built on first visit and then kept, so switching back does not reload them.
  final _visited = <int>{0};

  @override
  void initState() {
    super.initState();
    _refreshPending();
  }

  Future<void> _refreshPending() async {
    try {
      final count = await _approvals.pendingCount();
      if (mounted) setState(() => _pendingApprovals = count);
    } catch (_) {
      // The badge is a hint only; the Approvals screen shows its own error.
    }
  }

  Widget _screen(int i) {
    switch (i) {
      case 0:
        return DashboardScreen(profile: widget.profile);
      case 1:
        return SalesHistoryScreen(profile: widget.profile);
      case 2:
        return ProductsScreen(profile: widget.profile);
      case 3:
        return CustomersScreen(profile: widget.profile);
      default:
        return SettingsScreen(
          profile: widget.profile,
          pendingApprovals: _pendingApprovals,
          onApprovalsChanged: _refreshPending,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final moreIcon = Badge(
      isLabelVisible: _pendingApprovals > 0,
      label: Text('$_pendingApprovals'),
      child: const Icon(Icons.menu),
    );
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [for (var i = 0; i < 5; i++) _visited.contains(i) ? _screen(i) : const SizedBox.shrink()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          setState(() {
            _index = i;
            _visited.add(i);
          });
          if (i == 4) _refreshPending();
        },
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(icon: const Icon(Icons.dashboard_outlined), selectedIcon: const Icon(Icons.dashboard), label: context.tr('Hoy', 'Home')),
          NavigationDestination(icon: const Icon(Icons.receipt_outlined), selectedIcon: const Icon(Icons.receipt), label: context.tr('Iib', 'Sales')),
          NavigationDestination(icon: const Icon(Icons.inventory_2_outlined), selectedIcon: const Icon(Icons.inventory_2), label: context.tr('Alaab', 'Products')),
          NavigationDestination(icon: const Icon(Icons.people_outline), selectedIcon: const Icon(Icons.people), label: context.tr('Macmiil', 'Clients')),
          NavigationDestination(
            icon: moreIcon,
            selectedIcon: moreIcon,
            label: context.tr('Kale', 'More'),
            tooltip: _pendingApprovals > 0
                ? context.tr('Kale, $_pendingApprovals oggolaansho sugaya', 'More, $_pendingApprovals approvals waiting')
                : context.tr('Kale', 'More'),
          ),
        ],
      ),
    );
  }
}
