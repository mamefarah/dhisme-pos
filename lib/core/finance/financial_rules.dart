import '../utils/money.dart';

class FinancialRules {
  const FinancialRules._();

  /// Currency comparisons permit one cent of rounding variation.
  static const double moneyTolerance = 0.01;

  /// Percentages and physical quantities use only floating-point epsilon.
  static const double strictTolerance = 1e-9;

  static bool paymentSplitMatches({
    required double saleTotal,
    required Iterable<double> paymentAmounts,
  }) {
    final saleCents = _tryCents(saleTotal);
    if (saleCents == null || saleCents <= 0) {
      return false;
    }
    final amounts = paymentAmounts.map(_tryCents).toList(growable: false);
    if (amounts.isEmpty ||
        amounts.any((amount) => amount == null || amount <= 0)) {
      return false;
    }
    return amounts
            .cast<int>()
            .fold<int>(0, (total, amount) => total + amount) ==
        saleCents;
  }

  static String purchasePaymentStatus({
    required double total,
    required double paid,
  }) {
    final totalCents = _tryCents(total);
    final paidCents = _tryCents(paid);
    if (totalCents == null || totalCents <= 0) {
      throw ArgumentError.value(total, 'total', 'Must be positive');
    }
    if (paidCents == null || paidCents < 0 || paidCents > totalCents) {
      throw ArgumentError.value(paid, 'paid', 'Must be between zero and total');
    }
    if (paidCents == 0) return 'unpaid';
    if (paidCents == totalCents) return 'paid';
    return 'partial';
  }

  static double effectiveUnitPrice({
    required double unitPrice,
    required double discountRate,
  }) {
    if (unitPrice < 0) throw ArgumentError.value(unitPrice, 'unitPrice');
    if (discountRate < 0 || discountRate > 1) {
      throw ArgumentError.value(discountRate, 'discountRate');
    }
    return unitPrice * (1 - discountRate);
  }

  static bool respectsMinimumPrice({
    required double unitPrice,
    required double minimumUnitPrice,
    required double discountRate,
  }) {
    if (minimumUnitPrice < 0) return false;
    return effectiveUnitPrice(
              unitPrice: unitPrice,
              discountRate: discountRate,
            ) +
            moneyTolerance >=
        minimumUnitPrice;
  }

  static bool discountAllowedForRole({
    required String role,
    required double subtotal,
    required double discount,
  }) {
    if (subtotal <= 0 || discount < 0 || discount >= subtotal) return false;
    final rate = discount / subtotal;
    switch (role) {
      case 'owner':
        return true;
      case 'manager':
        return rate <= 0.05 + strictTolerance;
      case 'seller':
        return rate <= 0.02 + strictTolerance;
      default:
        return false;
    }
  }

  static double remainingReturnable({
    required double sold,
    required double alreadyReturned,
  }) {
    if (sold < 0 || alreadyReturned < 0) {
      throw ArgumentError('Quantities cannot be negative');
    }
    return (sold - alreadyReturned).clamp(0.0, double.infinity).toDouble();
  }

  static bool returnQuantityAllowed({
    required double sold,
    required double alreadyReturned,
    required double requested,
  }) {
    if (requested <= 0) return false;
    return requested <=
        remainingReturnable(
              sold: sold,
              alreadyReturned: alreadyReturned,
            ) +
            strictTolerance;
  }

  /// Calculates a return from the original net line total, not a rounded unit
  /// price. The final quantity receives every remaining cent so cumulative
  /// returns always reconcile exactly to [lineTotal].
  static double lineRefundAmount({
    required double lineTotal,
    required double soldQuantity,
    required double alreadyReturnedQuantity,
    required double alreadyRefundedAmount,
    required double requestedQuantity,
  }) {
    final lineTotalCents = _tryCents(lineTotal);
    final alreadyRefundedCents = _tryCents(alreadyRefundedAmount);
    if (lineTotalCents == null ||
        lineTotalCents < 0 ||
        alreadyRefundedCents == null ||
        soldQuantity <= 0) {
      throw ArgumentError('Line total and sold quantity are invalid');
    }
    if (!returnQuantityAllowed(
      sold: soldQuantity,
      alreadyReturned: alreadyReturnedQuantity,
      requested: requestedQuantity,
    )) {
      throw ArgumentError('Requested return quantity is invalid');
    }
    if (alreadyRefundedCents < 0 || alreadyRefundedCents > lineTotalCents) {
      throw ArgumentError('Already refunded amount is invalid');
    }

    final remainingQuantity = remainingReturnable(
      sold: soldQuantity,
      alreadyReturned: alreadyReturnedQuantity,
    );
    final remainingAmountCents =
        (lineTotalCents - alreadyRefundedCents).clamp(0, lineTotalCents);

    if ((requestedQuantity - remainingQuantity).abs() <= strictTolerance) {
      return remainingAmountCents / 100;
    }

    final proportionalCents =
        (lineTotalCents * requestedQuantity / soldQuantity).round();
    return (proportionalCents > remainingAmountCents
            ? remainingAmountCents
            : proportionalCents) /
        100;
  }

  static double expectedCash({
    required Iterable<double> inflows,
    required Iterable<double> outflows,
  }) {
    final incoming = inflows
        .map(_tryCents)
        .whereType<int>()
        .fold<int>(0, (total, value) => total + value);
    final outgoing = outflows
        .map(_tryCents)
        .whereType<int>()
        .fold<int>(0, (total, value) => total + value);
    return (incoming - outgoing) / 100;
  }

  static int? _tryCents(num value) {
    try {
      return centsFromValue(value);
    } on FormatException {
      return null;
    }
  }
}
