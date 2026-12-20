import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/i18n/app_language.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/errors.dart';
import '../../../core/utils/idempotency.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/etb_total_bar.dart';
import '../../auth/models/app_profile.dart';
import '../../customers/data/customer_repository.dart';
import '../../customers/models/customer.dart';
import '../../products/data/product_repository.dart';
import '../../products/models/product.dart';
import '../data/sales_repository.dart';
import '../data/checkout_attempt_store.dart';
import '../data/parked_cart_store.dart';
import '../widgets/cart_line_tile.dart';
import '../widgets/product_grid_card.dart';
import 'pos_payment_screen.dart';
import 'receipt_screen.dart';

class CartLine {
  CartLine(this.product, this.quantity);
  final Product product;
  double quantity;
  int get totalCents =>
      (centsFromValue(product.sellingPrice) * quantity).round();
}

class PosScreen extends StatefulWidget {
  const PosScreen({
    super.key,
    required this.profile,
    this.productRepository,
    this.customerRepository,
    this.salesRepository,
  });
  final AppProfile profile;
  final ProductRepository? productRepository;
  final CustomerRepository? customerRepository;
  final SalesRepository? salesRepository;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen>
    with SingleTickerProviderStateMixin {
  late final _productRepo = widget.productRepository ?? ProductRepository();
  late final _customerRepo = widget.customerRepository ?? CustomerRepository();
  late final _salesRepo = widget.salesRepository ?? SalesRepository();
  final _checkoutStore = CheckoutAttemptStore();
  final _parkedCartStore = ParkedCartStore();
  final List<CartLine> _cart = [];
  List<Product> _products = [];
  List<Customer> _customers = [];
  List<Map<String, dynamic>> _categories = [];
  final _searchCtrl = TextEditingController();
  final _reason = TextEditingController();
  final _referenceCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();
  final _cashSplitCtrl = TextEditingController();
  final _bankSplitCtrl = TextEditingController();
  final _mobileSplitCtrl = TextEditingController();
  String? _selectedCategoryId;
  String _paymentMode = 'cash';
  String? _customerId;
  String? _operationKey;
  bool _loading = false;
  // True when the last checkout failed in a way that may still have saved it on the server
  // (timeout, lost connection, or an attempt restored after a restart). Editing is locked so a
  // retry sends the identical request instead of a different sale under the same key.
  bool _outcomeUnknown = false;
  // The exact request sent under _operationKey. A retry resends it unchanged because the
  // server rejects a reused key whose request differs.
  CheckoutAttempt? _pendingAttempt;
  bool _restoreChecked = false;
  bool _dataLoading = true;
  bool _paymentOpen = false;
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _paymentRevision = ValueNotifier<int>(0);

  List<Product> get _visible {
    var list = _products;
    if (_selectedCategoryId != null) {
      list = list.where((p) => p.categoryId == _selectedCategoryId).toList();
    }
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where((p) =>
              p.name.toLowerCase().contains(q) ||
              (p.sku?.toLowerCase().contains(q) ?? false) ||
              (p.barcode?.toLowerCase().contains(q) ?? false))
          .toList();
    }
    return list;
  }

  int get _subtotalCents => _cart.fold(0, (sum, line) => sum + line.totalCents);
  int get _discountCents => tryCentsFromText(_discountCtrl.text) ?? 0;
  int get _grandTotalCents =>
      (_subtotalCents - _discountCents).clamp(0, 1 << 62);
  int get _cashSplitCents => tryCentsFromText(_cashSplitCtrl.text) ?? 0;
  int get _bankSplitCents => tryCentsFromText(_bankSplitCtrl.text) ?? 0;
  int get _mobileSplitCents => tryCentsFromText(_mobileSplitCtrl.text) ?? 0;
  int get _splitTotalCents =>
      _cashSplitCents + _bankSplitCents + _mobileSplitCents;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _paymentRevision.dispose();
    _searchCtrl.dispose();
    _reason.dispose();
    _referenceCtrl.dispose();
    _discountCtrl.dispose();
    _cashSplitCtrl.dispose();
    _bankSplitCtrl.dispose();
    _mobileSplitCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _dataLoading = true);
    try {
      final results = await Future.wait([
        _productRepo.listProducts(),
        _customerRepo.listCustomers(),
        _productRepo.listCategories(),
      ]);
      if (!mounted) return;
      setState(() {
        _products = (results[0] as List).cast<Product>();
        _customers = (results[1] as List).cast<Customer>();
        _categories = (results[2] as List).cast<Map<String, dynamic>>();
        _dataLoading = false;
      });
      // Only a fresh screen needs the stored attempt; afterwards in-memory state is newer.
      if (!_restoreChecked) {
        _restoreChecked = true;
        await _restorePendingAttempt();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _dataLoading = false);
      _showError(context.tr(
        'Alaabta lama soo gelin karin. Hubi internet-ka oo mar kale isku day.',
        'Could not load products. Check your connection and try again.',
      ));
    }
  }

  void _addToCart(Product p) {
    if (_editLocked()) return;
    CartLine? existing;
    for (final c in _cart) {
      if (c.product.id == p.id) {
        existing = c;
        break;
      }
    }
    setState(() {
      _invalidatePendingOperation();
      if (existing == null) {
        _cart.add(CartLine(p, 1));
      } else if (existing.quantity + 1 <= p.currentStock) {
        existing.quantity += 1;
      } else {
        _showError(context.tr(
          'Kayd ku filan ma jiro: ${p.name}. Waxaa yaalla keliya ${_fmt(p.currentStock)} ${p.unit}.',
          'Not enough stock for ${p.name}. Only ${_fmt(p.currentStock)} ${p.unit} available.',
        ));
      }
    });
  }

  void _increment(int i) {
    if (_editLocked()) return;
    final c = _cart[i];
    if (c.quantity + 1 > c.product.currentStock) {
      _showError(context.tr(
        'Kaydka ugu badan: ${_fmt(c.product.currentStock)} ${c.product.unit}.',
        'Max stock: ${_fmt(c.product.currentStock)} ${c.product.unit}.',
      ));
      return;
    }
    setState(() {
      _invalidatePendingOperation();
      c.quantity += 1;
    });
  }

  void _decrement(int i) {
    if (_editLocked()) return;
    final c = _cart[i];
    setState(() {
      _invalidatePendingOperation();
      c.quantity <= 1 ? _cart.removeAt(i) : c.quantity -= 1;
    });
  }

  void _editQty(int i) {
    if (_editLocked()) return;
    final c = _cart[i];
    final ctrl = TextEditingController(text: _fmt(c.quantity));
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(c.product.name, overflow: TextOverflow.ellipsis),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.tr('Tirada', 'Quantity'),
            helperText:
                '${context.tr('Ugu badan', 'Max')}: ${_fmt(c.product.currentStock)} ${c.product.unit}',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Jooji', 'Cancel'))),
          FilledButton(
            onPressed: () {
              final qty = double.tryParse(ctrl.text.trim());
              if (qty == null || qty <= 0) return;
              if (qty > c.product.currentStock) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(
                      '${context.tr('Ugu badan ee la heli karo', 'Max available')}: ${_fmt(c.product.currentStock)} ${c.product.unit}.'),
                  behavior: SnackBarBehavior.floating,
                ));
                return;
              }
              setState(() {
                _invalidatePendingOperation();
                c.quantity = qty;
              });
              Navigator.pop(context);
            },
            child: Text(context.tr('Deji', 'Set')),
          ),
        ],
      ),
    ).whenComplete(ctrl.dispose);
  }

  void _resetPaymentFields() {
    _referenceCtrl.clear();
    _reason.clear();
    _cashSplitCtrl.clear();
    _bankSplitCtrl.clear();
    _mobileSplitCtrl.clear();
  }

  void _clearCart() {
    unawaited(_checkoutStore.clear());
    setState(() {
      _cart.clear();
      _customerId = null;
      _paymentMode = 'cash';
      _reason.clear();
      _referenceCtrl.clear();
      _discountCtrl.clear();
      _cashSplitCtrl.clear();
      _bankSplitCtrl.clear();
      _mobileSplitCtrl.clear();
      _operationKey = null;
      _pendingAttempt = null;
      _outcomeUnknown = false;
    });
  }

  List<Map<String, dynamic>>? _buildPayments() {
    if (_paymentMode != 'mixed') {
      return [
        {
          'payment_method': _paymentMode,
          'amount': centsAsDecimal(_grandTotalCents),
          'reference_no': _referenceCtrl.text.trim().isEmpty
              ? null
              : _referenceCtrl.text.trim(),
        }
      ];
    }

    final splitTexts = [_cashSplitCtrl.text, _bankSplitCtrl.text, _mobileSplitCtrl.text];
    if (splitTexts.any((t) => t.trim().isNotEmpty && tryCentsFromText(t) == null)) {
      _showError(context.tr('Qadar bixineed ayaa khaldan. Geli tiro sida 5000 ama 5000.50.',
          'One payment amount is not a valid number. Enter it like 5000 or 5000.50.'));
      return null;
    }
    if (_cashSplitCents < 0 || _bankSplitCents < 0 || _mobileSplitCents < 0) {
      _showError(context.tr('Qaybaha bixintu ma noqon karaan tiro taban.',
          'Payment splits cannot be negative.'));
      return null;
    }
    if (_splitTotalCents != _grandTotalCents) {
      _showError(context.tr(
        'Wadarta qaybaha bixinta (${moneyCents(_splitTotalCents)}) waa inay la mid noqotaa wadarta iibka (${moneyCents(_grandTotalCents)}).',
        'Payment splits (${moneyCents(_splitTotalCents)}) must equal the sale total (${moneyCents(_grandTotalCents)}).',
      ));
      return null;
    }

    return [
      if (_cashSplitCents > 0)
        {'payment_method': 'cash', 'amount': centsAsDecimal(_cashSplitCents)},
      if (_bankSplitCents > 0)
        {'payment_method': 'bank', 'amount': centsAsDecimal(_bankSplitCents)},
      if (_mobileSplitCents > 0)
        {
          'payment_method': 'mobile_money',
          'amount': centsAsDecimal(_mobileSplitCents)
        },
    ];
  }

  bool _validateDiscount() {
    if (_discountCents < 0 ||
        tryCentsFromText(_discountCtrl.text) == null &&
            _discountCtrl.text.trim().isNotEmpty) {
      _showError(context.tr('Dhimistu ma noqon karto tiro taban.',
          'Discount cannot be negative.'));
      return false;
    }
    if (_discountCents >= _subtotalCents && _subtotalCents > 0) {
      _showError(context.tr('Dhimistu waa inay ka yaraataa wadarta cart-ka.',
          'Discount must be lower than the cart total.'));
      return false;
    }
    // Mirrors the caps enforced in create_cash_sale_v2 / request_credit_sale_v2.
    final capPercent = widget.profile.isSeller ? 2 : (widget.profile.isManager ? 5 : null);
    if (capPercent != null && _discountCents * 100 > _subtotalCents * capPercent) {
      final maxCents = _subtotalCents * capPercent ~/ 100;
      _showError(context.tr(
        'Dhimista ugu badan ee aad bixin karto waa $capPercent% (${moneyCents(maxCents)}). Milkiilaha weydii haddii dhimis ka badan loo baahdo.',
        'The most discount you can give is $capPercent% (${moneyCents(maxCents)}). Ask the owner if a bigger discount is needed.',
      ));
      return false;
    }
    return true;
  }

  void _update(VoidCallback change) {
    setState(change);
    _paymentRevision.value++;
  }

  void _closePayment() {
    if (!_paymentOpen) return;
    _paymentOpen = false;
    Navigator.of(context).pop();
  }

  Future<void> _openPayment() async {
    if (_cart.isEmpty) {
      _showError(context.tr(
        'Cart-ku wuu madhan yahay. Ku dar alaab ka hor intaadan iibka dhamaystirin.',
        'Your cart is empty. Add items before completing a sale.',
      ));
      return;
    }
    if (!_validateDiscount()) return;
    if (_grandTotalCents <= 0) {
      _showError(context.tr('Wadartu waa inay ka weyn tahay eber.',
          'The total must be greater than zero.'));
      return;
    }
    _paymentOpen = true;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: _paymentRevision,
        builder: (_, __, ___) => AnimatedBuilder(
          animation: AppLanguage.instance,
          builder: (_, __) => PosPaymentScreen(
            subtotalCents: _subtotalCents,
            discountCents: _discountCents,
            totalCents: _grandTotalCents,
            mode: _paymentMode,
            customers: _customers,
            customerId: _customerId,
            splitTotalCents: _splitTotalCents,
            loading: _loading,
            locked: _outcomeUnknown,
            onStartOver: _startOver,
            referenceCtrl: _referenceCtrl,
            reasonCtrl: _reason,
            cashCtrl: _cashSplitCtrl,
            bankCtrl: _bankSplitCtrl,
            mobileCtrl: _mobileSplitCtrl,
            onModeChanged: (mode) => _update(() {
              _paymentMode = mode;
              _resetPaymentFields();
            }),
            onCustomerChanged: (id) => _update(() => _customerId = id),
            onAmountsChanged: () => _update(() {}),
            onConfirm: _submit,
          ),
        ),
      ),
    ));
    _paymentOpen = false;
  }

  Future<void> _submit() async {
    if (_loading) return;
    final pending = _pendingAttempt;
    if (_outcomeUnknown &&
        pending != null &&
        pending.operationKey == _operationKey) {
      await _send(pending);
      return;
    }
    if (_cart.isEmpty) {
      _showError(context.tr(
        'Cart-ku wuu madhan yahay. Ku dar alaab ka hor intaadan iibka dhamaystirin.',
        'Your cart is empty. Add items before completing a sale.',
      ));
      return;
    }

    final isCredit = _paymentMode == 'credit_request';
    if (isCredit && _customerId == null) {
      _showError(context.tr(
          'Iibka deynta ah wuxuu u baahan yahay macmiil. Fadlan dooro macmiil.',
          'Credit sales require a customer. Please select one.'));
      return;
    }
    if (isCredit && _reason.text.trim().length < 3) {
      _showError(context.tr('Geli sababta deynta (ugu yaraan 3 xaraf).',
          'Enter a reason for the credit request (at least 3 characters).'));
      return;
    }
    if (!_validateDiscount()) return;

    final payments = isCredit ? null : _buildPayments();
    if (!isCredit && payments == null) return;

    if (_grandTotalCents <= 0) {
      _showError(context.tr('Wadartu waa inay ka weyn tahay eber.',
          'The total must be greater than zero.'));
      return;
    }
    _operationKey ??= newOperationKey(isCredit ? 'credit-request' : 'sale');
    await _send(CheckoutAttempt(
      operationKey: _operationKey!,
      kind: isCredit ? 'credit_request' : 'cash_sale',
      items: _cart
          .map((c) => {'product_id': c.product.id, 'quantity': c.quantity})
          .toList(),
      payments: payments ?? const [],
      discount: centsAsDecimal(_discountCents),
      customerId: _customerId,
      reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
    ));
  }

  Future<void> _send(CheckoutAttempt attempt) async {
    final isCredit = attempt.kind == 'credit_request';
    final wasUncertain = _outcomeUnknown;
    // Set before the first await so a second tap cannot start a parallel submit.
    _update(() => _loading = true);
    try {
      if (!wasUncertain) {
        await _checkoutStore.save(
          operationKey: attempt.operationKey,
          kind: attempt.kind,
          items: attempt.items,
          payments: attempt.payments,
          discount: attempt.discount,
          customerId: attempt.customerId,
          reason: attempt.reason,
        );
        _pendingAttempt = attempt;
      }
      if (isCredit) {
        await _salesRepo.requestCreditSale(
          items: attempt.items,
          customerId: attempt.customerId!,
          reason: attempt.reason ?? '',
          discount: attempt.discount,
          idempotencyKey: attempt.operationKey,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(
            content: Text(context.tr(
                'Codsiga deynta waxaa loo diray milkiilaha si loo ansixiyo.',
                'Credit request sent to owner for approval.')),
            behavior: SnackBarBehavior.floating,
          ));
        _clearCart();
        await _load();
        if (!mounted) return;
        _closePayment();
      } else {
        final saleId = await _salesRepo.createCashSale(
          items: attempt.items,
          payments: attempt.payments,
          customerId: attempt.customerId,
          discount: attempt.discount,
          idempotencyKey: attempt.operationKey,
        );
        if (!mounted) return;
        _clearCart();
        await _load();
        if (!mounted) return;
        _closePayment();
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ReceiptScreen(
            saleId: saleId,
            profile: widget.profile,
            repository: _salesRepo,
            justCompleted: true,
          ),
        ));
      }
    } catch (e) {
      if (mounted) {
        // A refusal proves nothing was saved only for a first attempt. After an uncertain
        // attempt, a later refusal (an expired session, say) says nothing about the original.
        _outcomeUnknown = wasUncertain || mayHaveBeenSaved(e);
        if (!_outcomeUnknown) _invalidatePendingOperation();
        _showError(friendlyError(
          e,
          fallback: context.tr(
            'Iibka lama dhamaystiri karin. Fadlan mar kale isku day. Isla codsiga dib ayaa loo isticmaali doonaa si aan iibku laba jeer u dhicin.',
            'Sale could not be completed. Retry safely; the same operation key will be reused to prevent duplicates.',
          ),
        ));
      }
    } finally {
      if (mounted) _update(() => _loading = false);
    }
  }

  String _fmt(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  bool _editLocked() {
    if (!_outcomeUnknown) return false;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(context.tr(
          'Iibkii hore waxaa laga yaabaa in la keydiyay. Fur bixinta oo taabo "Mar kale isku day", ama dooro "Bilow mar kale".',
          'The last sale may already be saved. Open payment and tap Retry, or choose Start over.',
        )),
        // The snackbar covers the Continue button, so it carries the way forward itself.
        action: SnackBarAction(
          label: context.tr('Fur bixinta', 'Open payment'),
          onPressed: _openPayment,
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
      ));
    return true;
  }

  Future<void> _startOver() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Bilow mar kale?', 'Start over?')),
        content: Text(context.tr(
          'Iibkii hore waxaa laga yaabaa in la keydiyay. Marka hore ka hubi Taariikhda Iibka. Haddii aad bilowdo, iibka waxaa laga yaabaa in laba jeer la diiwaangeliyo.',
          'The last sale may already be saved. Check Sales history first. If you start over, the sale could be recorded twice.',
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.tr('Sii wad isku dayga', 'Keep retrying'))),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.tr('Bilow mar kale', 'Start over'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _update(() {
      _outcomeUnknown = false;
      _invalidatePendingOperation();
    });
  }

  void _invalidatePendingOperation() {
    if (_operationKey == null) return;
    _operationKey = null;
    _pendingAttempt = null;
    unawaited(_checkoutStore.clear());
  }

  Future<void> _restorePendingAttempt() async {
    final attempt = await _checkoutStore.load();
    if (!mounted || attempt == null) return;
    final productsById = {for (final product in _products) product.id: product};
    final restored = <CartLine>[];
    var missing = 0;
    for (final item in attempt.items) {
      final product = productsById[item['product_id'] as String?];
      final quantity = (item['quantity'] as num?)?.toDouble();
      if (product == null || quantity == null || quantity <= 0) {
        missing++;
        continue;
      }
      restored.add(CartLine(product, quantity));
    }
    // Never drop an attempt that may be saved: Retry resends the stored request even if
    // the cart can no longer show every line.
    if (missing > 0) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: Text(context.tr(
            'Iibkii aan dhammaan qaar ka mid ah alaabtiisa hadda lama arko. Ka hubi Taariikhda Iibka ka hor intaadan bilaabin mar kale.',
            'Some items from the unfinished sale are no longer listed. Check Sales history before you start over.',
          )),
          action: SnackBarAction(
            label: context.tr('Bilow mar kale', 'Start over'),
            onPressed: _startOver,
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 10),
        ));
    }
    setState(() {
      _cart
        ..clear()
        ..addAll(restored);
      _operationKey = attempt.operationKey;
      _pendingAttempt = attempt;
      _outcomeUnknown = true;
      _referenceCtrl.text = attempt.payments.length == 1
          ? (attempt.payments.single['reference_no'] as String? ?? '')
          : '';
      _customerId = attempt.customerId;
      _reason.text = attempt.reason ?? '';
      _discountCtrl.text = attempt.discount;
      _paymentMode = attempt.kind == 'credit_request'
          ? 'credit_request'
          : (attempt.payments.length == 1
              ? attempt.payments.single['payment_method'] as String
              : 'mixed');
      _cashSplitCtrl.text = _paymentMode == 'mixed'
          ? (attempt.payments.firstWhere((p) => p['payment_method'] == 'cash',
              orElse: () => {'amount': '0'})['amount'] as String)
          : '';
      _bankSplitCtrl.text = _paymentMode == 'mixed'
          ? (attempt.payments.firstWhere((p) => p['payment_method'] == 'bank',
              orElse: () => {'amount': '0'})['amount'] as String)
          : '';
      _mobileSplitCtrl.text = _paymentMode == 'mixed'
          ? (attempt.payments.firstWhere(
              (p) => p['payment_method'] == 'mobile_money',
              orElse: () => {'amount': '0'})['amount'] as String)
          : '';
    });
  }

  Future<void> _parkCart() async {
    if (_cart.isEmpty || _editLocked()) return;
    final labelCtrl = TextEditingController(
      text: _customers
              .where((c) => c.id == _customerId)
              .map((c) => c.name)
              .firstOrNull ??
          '',
    );
    final label = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Kaydi Cart-ka', 'Park cart')),
        content: TextField(
          controller: labelCtrl,
          autofocus: true,
          decoration: InputDecoration(
              labelText: context.tr('Magac / macmiil', 'Label / customer')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Jooji', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, labelCtrl.text),
              child: Text(context.tr('Kaydi', 'Park'))),
        ],
      ),
    );
    labelCtrl.dispose();
    if (!mounted || label == null) return;
    await _parkedCartStore.save(
      label: label,
      items: _cart
          .map((line) =>
              {'product_id': line.product.id, 'quantity': line.quantity})
          .toList(),
      customerId: _customerId,
      discount: centsAsDecimal(_discountCents),
    );
    _clearCart();
  }

  Future<void> _resumeParkedCart() async {
    if (_editLocked()) return;
    final carts = await _parkedCartStore.list();
    if (!mounted) return;
    if (carts.isEmpty) {
      _showError(context.tr(
          'Ma jiro cart la kaydiyay.', 'There are no parked carts.'));
      return;
    }
    final selected = await showDialog<ParkedCart>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Cart-yada la kaydiyay', 'Parked carts')),
        children: [
          for (final cart in carts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, cart),
              child: ListTile(
                  title: Text(cart.label),
                  subtitle: Text(cart.createdAt.replaceFirst('T', ' ')),
                  trailing: Text('${cart.items.length}')),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    final byId = {for (final product in _products) product.id: product};
    final restored = <CartLine>[];
    for (final item in selected.items) {
      final product = byId[item['product_id'] as String?];
      final quantity = (item['quantity'] as num?)?.toDouble();
      if (product == null || quantity == null || quantity <= 0) {
        _showError(context.tr('Alaab ka mid ah cart-ka lama helin.',
            'A product in this parked cart is no longer available.'));
        return;
      }
      restored.add(CartLine(product, quantity));
    }
    setState(() {
      _cart
        ..clear()
        ..addAll(restored);
      _customerId = selected.customerId;
      _discountCtrl.text = selected.discount;
      _operationKey = null;
    });
    await _parkedCartStore.remove(selected.id);
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
      ));
  }

  double _inCartQuantity(Product p) {
    for (final line in _cart) {
      if (line.product.id == p.id) return line.quantity;
    }
    return 0;
  }

  String get _totalDetail => _discountCents > 0
      ? '${context.tr('Subtotal', 'Subtotal')} ${moneyCents(_subtotalCents)} · ${context.tr('Dhimis', 'Discount')} − ${moneyCents(_discountCents)}'
      : '';

  @override
  Widget build(BuildContext context) {
    if (_dataLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return AnimatedBuilder(
      animation: AppLanguage.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('POS'),
          actions: [
            IconButton(
                onPressed: _cart.isEmpty ? null : _parkCart,
                icon: const Icon(Icons.pause_circle_outline),
                tooltip: context.tr('Kaydi cart-ka', 'Park cart')),
            IconButton(
                onPressed: _resumeParkedCart,
                icon: const Icon(Icons.playlist_play),
                tooltip: context.tr('Soo celi cart', 'Resume parked cart')),
            IconButton(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                tooltip: context.tr('Cusboonaysii', 'Refresh'))
          ],
        ),
        body: LayoutBuilder(builder: (ctx, constraints) {
          final wide = constraints.maxWidth >= 700;
          if (wide) {
            return Row(children: [
              Expanded(flex: 3, child: _buildProductsPanel(compact: false)),
              Container(width: 1, color: Colors.black12),
              Expanded(flex: 2, child: _buildCartPanel()),
            ]);
          }
          return Column(children: [
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: TabBar(
                controller: _tabs,
                labelColor: Theme.of(context).colorScheme.primary,
                tabs: [
                  Tab(
                      icon: const Icon(Icons.inventory_2_outlined),
                      text: context.tr('Alaab', 'Products')),
                  Tab(
                      icon: const Icon(Icons.shopping_cart_outlined),
                      text: '${context.tr('Cart', 'Cart')} (${_cart.length})'),
                ],
              ),
            ),
            Expanded(
                child: TabBarView(controller: _tabs, children: [
              _buildProductsPanel(compact: true),
              _buildCartPanel(),
            ])),
          ]);
        }),
      ),
    );
  }

  Widget _buildProductsPanel({required bool compact}) {
    final colors = context.appColors;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchCtrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: context.tr('Tirtir raadinta', 'Clear search'),
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_searchCtrl.clear)),
            hintText: context.tr('Raadi alaabta…', 'Search products…'),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
      if (_categories.isNotEmpty)
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              _categoryChip(context.tr('Dhammaan', 'All'),
                  _selectedCategoryId == null, colors,
                  () => setState(() => _selectedCategoryId = null)),
              for (final cat in _categories)
                _categoryChip(
                    cat['name'] as String,
                    _selectedCategoryId == cat['id'],
                    colors,
                    () => setState(
                        () => _selectedCategoryId = cat['id'] as String)),
            ],
          ),
        )
      else
        const SizedBox(height: 8),
      Expanded(
        child: _visible.isEmpty
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.search_off, size: 48, color: Color(0xFF6B7890)),
                const SizedBox(height: 8),
                Text(context.tr('Alaab lama helin.', 'No products found.'),
                    style: const TextStyle(color: Color(0xFF3F4F66), fontSize: 15)),
              ]))
            : LayoutBuilder(builder: (context, box) {
                const maxCardWidth = 220.0;
                const gap = 10.0;
                final usable = box.maxWidth - 24;
                final columns = (usable / maxCardWidth).ceil().clamp(1, 8);
                final cardWidth = (usable - gap * (columns - 1)) / columns;
                final scale = MediaQuery.textScalerOf(context).scale(1);
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                    mainAxisExtent: cardWidth / 1.5 + 112 * scale,
                  ),
                  itemCount: _visible.length,
                  itemBuilder: (context, i) {
                    final p = _visible[i];
                    return ProductGridCard(
                      key: ValueKey('product-${p.id}'),
                      product: p,
                      inCart: _inCartQuantity(p),
                      onAdd: () => _addToCart(p),
                    );
                  },
                );
              }),
      ),
      if (compact && _cart.isNotEmpty) _buildCartSummaryBar(),
    ]);
  }

  Widget _categoryChip(String label, bool selected, AppColors colors,
          VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          showCheckmark: false,
          avatar: selected
              ? const Icon(Icons.check, size: 18, color: AppTheme.navy)
              : null,
          selectedColor: colors.amber.container,
          backgroundColor: Colors.white,
          side: BorderSide(
              color: selected ? AppTheme.navy : const Color(0xFFC3CAD6),
              width: selected ? 2 : 1),
          labelStyle: TextStyle(
              fontSize: 14,
              color: AppTheme.navy,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500),
        ),
      );

  Widget _buildCartSummaryBar() {
    final amber = context.appColors.amber.main;
    final label = context.tr('Eeg cart-ka', 'View cart');
    return Semantics(
      button: true,
      label:
          '$label, ${_cart.length}, ${moneyPlainCents(_grandTotalCents)} ETB',
      child: ExcludeSemantics(
        child: Material(
          color: AppTheme.navy,
          child: InkWell(
            onTap: () => _tabs.animateTo(1),
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    Badge(
                      label: Text('${_cart.length}'),
                      backgroundColor: amber,
                      textColor: AppTheme.navy,
                      child: const Icon(Icons.shopping_cart_outlined, color: Colors.white, size: 26),
                    ),
                    const SizedBox(width: 14),
                    Text(label,
                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: EtbAmount(
                          cents: _grandTotalCents,
                          color: amber,
                          amountSize: 24,
                          alignment: Alignment.centerRight,
                          unitColor: Colors.white),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCartPanel() {
    final amber = context.appColors.amber.main;
    return SafeArea(
      top: false,
      child: LayoutBuilder(builder: (context, box) {
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(children: [
              Expanded(
                  child: Text(
                      _cart.isEmpty
                          ? context.tr('Cart', 'Cart')
                          : '${context.tr('Cart', 'Cart')} (${_cart.length})',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800, color: AppTheme.navy))),
              if (_cart.isNotEmpty)
                TextButton.icon(
                    onPressed: () {
                      if (!_editLocked()) _clearCart();
                    },
                    icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                    label: Text(context.tr('Nadiifi', 'Clear'))),
            ]),
          ),
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.shopping_cart_outlined, size: 56, color: Color(0xFF6B7890)),
                      const SizedBox(height: 12),
                      Text(
                          context.tr('Alaab ka dooro tab-ka Alaabta',
                              'Add items from the Products tab'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF3F4F66), fontSize: 15)),
                    ]),
                  ))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    itemCount: _cart.length,
                    itemBuilder: (context, i) => CartLineTile(
                      product: _cart[i].product,
                      quantity: _cart[i].quantity,
                      totalCents: _cart[i].totalCents,
                      onIncrement: () => _increment(i),
                      onDecrement: () => _decrement(i),
                      onEditQuantity: () => _editQty(i),
                    ),
                  ),
          ),
          if (_cart.isNotEmpty)
            Material(
              elevation: 8,
              color: Colors.white,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * 0.7),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(
                                  context.tr('Dhimis (ikhtiyaari)', 'Discount (optional)'),
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.navy))),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 150,
                            child: Semantics(
                              textField: true,
                              label: context.tr('Dhimis ETB (ikhtiyaari)', 'Discount ETB (optional)'),
                              child: TextField(
                                controller: _discountCtrl,
                                enabled: !_outcomeUnknown,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                textAlign: TextAlign.end,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                decoration: const InputDecoration(
                                    hintText: '0.00',
                                    suffixText: 'ETB',
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14)),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 10),
                        EtbTotalBar(
                          label: context.tr('Wadar', 'Total'),
                          cents: _grandTotalCents,
                          compact: true,
                          detail: _discountCents > 0 ? _totalDetail : null,
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: _openPayment,
                          icon: const Icon(Icons.arrow_forward),
                          label: Text(context.tr('Sii wad bixinta', 'Continue to payment')),
                          style: FilledButton.styleFrom(
                            backgroundColor: amber,
                            foregroundColor: AppTheme.navy,
                            minimumSize: const Size.fromHeight(56),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ]),
                ),
              ),
            ),
        ]);
      }),
    );
  }
}
