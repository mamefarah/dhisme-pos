import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/etb_total_bar.dart';
import '../../../core/widgets/payment_option_tile.dart';
import '../../../core/widgets/status_chip.dart';
import '../../customers/models/customer.dart';

class PosPaymentScreen extends StatelessWidget {
  const PosPaymentScreen({
    super.key,
    required this.subtotalCents,
    required this.discountCents,
    required this.totalCents,
    required this.mode,
    required this.customers,
    required this.customerId,
    required this.splitTotalCents,
    required this.loading,
    required this.referenceCtrl,
    required this.reasonCtrl,
    required this.cashCtrl,
    required this.bankCtrl,
    required this.mobileCtrl,
    required this.onModeChanged,
    required this.onCustomerChanged,
    required this.onAmountsChanged,
    required this.onConfirm,
  });

  final int subtotalCents;
  final int discountCents;
  final int totalCents;
  final String mode;
  final List<Customer> customers;
  final String? customerId;
  final int splitTotalCents;
  final bool loading;
  final TextEditingController referenceCtrl;
  final TextEditingController reasonCtrl;
  final TextEditingController cashCtrl;
  final TextEditingController bankCtrl;
  final TextEditingController mobileCtrl;
  final ValueChanged<String> onModeChanged;
  final ValueChanged<String?> onCustomerChanged;
  final VoidCallback onAmountsChanged;
  final VoidCallback onConfirm;

  bool get _isCredit => mode == 'credit_request';

  @override
  Widget build(BuildContext context) {
    final amber = context.appColors.amber.main;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Bixinta', 'Payment'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: EtbTotalBar(
            label: context.tr('Wadar', 'Total'),
            cents: totalCents,
            compact: true,
            detail: discountCents > 0
                ? '${context.tr('Subtotal', 'Subtotal')} ${moneyCents(subtotalCents)} · ${context.tr('Dhimis', 'Discount')} − ${moneyCents(discountCents)}'
                : null,
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            children: [
              DropdownButtonFormField<String?>(
                initialValue: customerId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: _isCredit
                      ? context.tr('Macmiil *', 'Customer *')
                      : context.tr('Macmiil (ikhtiyaari)', 'Customer (optional)'),
                  prefixIcon: const Icon(Icons.person_outline),
                ),
                items: [
                  DropdownMenuItem<String?>(
                      value: null, child: Text(context.tr('Macmiil socod ah', 'Walk-in customer'), overflow: TextOverflow.ellipsis)),
                  ...customers.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis))),
                ],
                onChanged: onCustomerChanged,
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(context.tr('Sidee macmiilku u bixinayaa?', 'How is the customer paying?'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.navy)),
              ),
              const SizedBox(height: 8),
              _TileRow(children: [
                PaymentOptionTile(
                    icon: Icons.payments_outlined,
                    title: context.tr('Caddaan', 'Cash'),
                    selected: mode == 'cash',
                    onTap: () => onModeChanged('cash')),
                PaymentOptionTile(
                    icon: Icons.account_balance_outlined,
                    title: context.tr('Bangiga', 'Bank transfer'),
                    selected: mode == 'bank',
                    onTap: () => onModeChanged('bank')),
              ]),
              _TileRow(children: [
                PaymentOptionTile(
                    icon: Icons.phone_android,
                    title: context.tr('Lacagta dhijitaalka', 'Mobile money'),
                    selected: mode == 'mobile_money',
                    onTap: () => onModeChanged('mobile_money')),
                PaymentOptionTile(
                    icon: Icons.call_split,
                    title: context.tr('Isku dhafan', 'Mixed payment'),
                    subtitle: context.tr('Qaybi wadarta', 'Split the total'),
                    selected: mode == 'mixed',
                    onTap: () => onModeChanged('mixed')),
              ]),
              PaymentOptionTile(
                  icon: Icons.credit_score,
                  title: context.tr('Codsi deyn', 'Credit request'),
                  subtitle: context.tr('Milkiilaha ayaa ansixin doona', 'The owner will approve it'),
                  selected: _isCredit,
                  onTap: () => onModeChanged('credit_request')),
              const SizedBox(height: 16),
              if (mode == 'bank' || mode == 'mobile_money')
                TextField(
                  controller: referenceCtrl,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: context.tr('Reference / lambarka transaction-ka', 'Reference / transaction no.'),
                    prefixIcon: const Icon(Icons.tag_outlined),
                  ),
                ),
              if (mode == 'mixed') ...[
                Text(context.tr('Qaybi wadarta hababka bixinta', 'Split the total across payment methods'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.navy)),
                const SizedBox(height: 8),
                _SplitField(controller: cashCtrl, label: context.tr('Caddaan', 'Cash'), icon: Icons.payments_outlined, onChanged: onAmountsChanged),
                const SizedBox(height: 8),
                _SplitField(controller: bankCtrl, label: context.tr('Bangiga', 'Bank'), icon: Icons.account_balance_outlined, onChanged: onAmountsChanged),
                const SizedBox(height: 8),
                _SplitField(controller: mobileCtrl, label: context.tr('Dhijitaal', 'Mobile'), icon: Icons.phone_android, onChanged: onAmountsChanged),
                const SizedBox(height: 10),
                _SplitStatus(totalCents: totalCents, splitCents: splitTotalCents),
              ],
              if (_isCredit) ...[
                TextField(
                  controller: reasonCtrl,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: context.tr('Sababta deynta *', 'Reason for credit *'),
                    prefixIcon: const Icon(Icons.edit_note),
                  ),
                ),
                const SizedBox(height: 10),
                StatusChip(
                  label: context.tr('Codsiga waxaa loo diri doonaa milkiilaha', 'This request goes to the owner for approval'),
                  tone: StatusTone.info,
                ),
              ],
            ],
          ),
        ),
      ]),
      bottomNavigationBar: Material(
        elevation: 10,
        color: Colors.white,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + (MediaQuery.of(context).viewInsets.bottom > 0 ? 0 : bottomInset)),
          child: FilledButton(
            onPressed: loading ? null : onConfirm,
            style: FilledButton.styleFrom(
              backgroundColor: amber,
              foregroundColor: AppTheme.navy,
              disabledBackgroundColor: const Color(0xFFE1E4EA),
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            child: loading
                ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3, color: AppTheme.navy))
                : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(_isCredit ? Icons.send : Icons.check_circle_outline, size: 22),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        _isCredit
                            ? context.tr('U dir Ansixin', 'Send for Approval')
                            : '${context.tr('Dhammee', 'Complete')} · ${moneyCents(totalCents)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }
}

class _TileRow extends StatelessWidget {
  const _TileRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: children[0]),
            const SizedBox(width: 10),
            Expanded(child: children[1]),
          ]),
        ),
      );
}

class _SplitField extends StatelessWidget {
  const _SplitField({required this.controller, required this.label, required this.icon, required this.onChanged});
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.end,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          suffixText: 'ETB',
        ),
        onChanged: (_) => onChanged(),
      );
}

class _SplitStatus extends StatelessWidget {
  const _SplitStatus({required this.totalCents, required this.splitCents});
  final int totalCents;
  final int splitCents;

  @override
  Widget build(BuildContext context) {
    final diff = totalCents - splitCents;
    if (diff == 0) {
      return Align(
        alignment: Alignment.centerLeft,
        child: StatusChip(label: context.tr('Qaybuhu waa isku mid wadarta', 'Splits match the total'), tone: StatusTone.success),
      );
    }
    final label = diff > 0
        ? '${context.tr('Wali hadhay', 'Still to assign')}: ${moneyCents(diff)}'
        : '${context.tr('Wadarta way dhaaftay', 'Over the total by')}: ${moneyCents(-diff)}';
    return Align(
      alignment: Alignment.centerLeft,
      child: StatusChip(label: label, tone: diff > 0 ? StatusTone.warning : StatusTone.danger),
    );
  }
}
