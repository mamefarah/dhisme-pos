import 'package:dhisme_pos/features/customers/data/customer_repository.dart';
import 'package:dhisme_pos/features/customers/models/customer.dart';
import 'package:dhisme_pos/features/dashboard/data/dashboard_repository.dart';
import 'package:dhisme_pos/features/notifications/data/notifications_repository.dart';
import 'package:dhisme_pos/features/products/data/product_repository.dart';
import 'package:dhisme_pos/features/products/models/product.dart';
import 'package:dhisme_pos/features/sales/data/sales_repository.dart';
import 'package:dhisme_pos/features/purchases/data/purchase_repository.dart';
import 'package:dhisme_pos/features/purchases/models/purchase.dart';

class FakeProductRepository extends ProductRepository {
  FakeProductRepository(this.products, this.categories);
  final List<Product> products;
  final List<Map<String, dynamic>> categories;
  @override
  Future<List<Product>> listProducts({String? search}) async => products;
  @override
  Future<List<Map<String, dynamic>>> listCategories() async => categories;
}

class FakeCustomerRepository extends CustomerRepository {
  FakeCustomerRepository(this.customers);
  final List<Customer> customers;
  @override
  Future<List<Customer>> listCustomers(
          {String search = '', bool debtOnly = false}) async =>
      customers
          .where((c) => !debtOnly || c.hasDebt)
          .where((c) => search.isEmpty || c.name.toLowerCase().contains(search.toLowerCase()))
          .toList();
}

class FakeDashboardRepository extends DashboardRepository {
  FakeDashboardRepository(this.data);
  final Map<String, dynamic> data;
  @override
  Future<Map<String, dynamic>> stats({bool ownerMode = false}) async => data;
}

class FakeNotificationsRepository extends NotificationsRepository {
  @override
  Future<int> unreadCount() async => 2;
}

class FakeSalesRepository extends SalesRepository {
  FakeSalesRepository({this.sale, this.store});
  final Map<String, dynamic>? sale;
  final Map<String, dynamic>? store;
  final List<Map<String, dynamic>> cashSaleCalls = [];
  final List<Map<String, dynamic>> creditRequestCalls = [];
  Object? failNextCashSaleWith;
  final List<Object> cashSaleFailures = [];

  @override
  Future<String> createCashSale({
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> payments,
    String? customerId,
    String discount = '0.00',
    String? notes,
    String? idempotencyKey,
  }) async {
    cashSaleCalls.add({
      'items': items,
      'payments': payments,
      'customer_id': customerId,
      'discount': discount,
      'idempotency_key': idempotencyKey,
    });
    final failure = failNextCashSaleWith ??
        (cashSaleFailures.isEmpty ? null : cashSaleFailures.removeAt(0));
    if (failure != null) {
      failNextCashSaleWith = null;
      throw failure;
    }
    return 'sale-demo-0001';
  }

  @override
  Future<String> requestCreditSale({
    required List<Map<String, dynamic>> items,
    required String customerId,
    required String reason,
    String discount = '0.00',
    String? notes,
    String? idempotencyKey,
  }) async {
    creditRequestCalls.add({
      'items': items,
      'customer_id': customerId,
      'reason': reason,
      'discount': discount,
      'idempotency_key': idempotencyKey,
    });
    return 'credit-request-demo';
  }

  @override
  Future<Map<String, dynamic>?> fetchSaleDetails(String saleId) async => sale;

  @override
  Future<Map<String, dynamic>?> fetchStore(String storeId) async => store;
}

class FakePurchaseRepository extends PurchaseRepository {
  FakePurchaseRepository(this.items);
  final List<Purchase> items;

  @override
  Future<List<Purchase>> listPurchases() async => items;
}
