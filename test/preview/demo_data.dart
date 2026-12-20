import 'package:dhisme_pos/features/auth/models/app_profile.dart';
import 'package:dhisme_pos/features/customers/models/customer.dart';
import 'package:dhisme_pos/features/products/models/product.dart';
import 'package:dhisme_pos/features/purchases/models/purchase.dart';

const demoStoreId = 'store-demo';

const demoOwner = AppProfile(
    id: 'u-owner', storeId: demoStoreId, fullName: 'Amina Yusuf', role: 'owner');
const demoSeller = AppProfile(
    id: 'u-seller',
    storeId: demoStoreId,
    fullName: 'Abdi Warsame',
    role: 'seller');

Product _p(String id, String name, String unit, double price, double stock,
        {double min = 10, String cat = 'cat-building', String? sku, String? photo}) =>
    Product(
      id: id,
      storeId: demoStoreId,
      categoryId: cat,
      name: name,
      unit: unit,
      sku: sku,
      buyingPrice: price * 0.8,
      sellingPrice: price,
      minimumSellingPrice: price * 0.9,
      currentStock: stock,
      minimumStock: min,
      isActive: true,
      imageUrl: photo,
    );

List<Product> buildDemoProducts({String? photoBase}) {
  String? ph(String f) => photoBase == null ? null : '$photoBase/$f.png';
  return <Product>[
    _p('p-block', 'Hollow Block 15 cm', 'pcs', 62.50, 640, min: 100, sku: 'BLK-15', photo: ph('block')),
    _p('p-hinge', 'Door Hinge 4 in', 'pair', 95.50, 200, cat: 'cat-hardware'),
    _p('p-roof-long',
        'Galvanized Corrugated Roofing Sheet, Gauge 28, 3.0 m, Heavy Duty',
        'sheet', 910, 25,
        cat: 'cat-roofing'),
    _p('p-cement', 'Portland Cement 42.5 (50 kg)', 'bag', 1850, 120,
        min: 30, sku: 'CEM-425', photo: ph('cement')),
    _p('p-paint', 'Premium Paint 20 L', 'bucket', 4200, 18,
        cat: 'cat-paint', min: 6, photo: ph('paint')),
    _p('p-pvc', 'PVC Pipe 4 in', 'pcs', 530, 0, cat: 'cat-plumbing', photo: ph('pvc')),
    _p('p-rebar', 'Steel Rebar 12 mm', 'bar', 1290, 80, min: 20, photo: ph('rebar')),
    _p('p-roof', 'Roofing Sheet 3 m', 'sheet', 840, 4,
        cat: 'cat-roofing', min: 10, photo: ph('roofing')),
    _p('p-wire', 'Binding Wire', 'kg', 135, 45, cat: 'cat-hardware'),
  ];
}

final demoProducts = buildDemoProducts();

const demoCategories = <Map<String, dynamic>>[
  {'id': 'cat-building', 'name': 'Building'},
  {'id': 'cat-roofing', 'name': 'Roofing'},
  {'id': 'cat-paint', 'name': 'Paint'},
  {'id': 'cat-plumbing', 'name': 'Plumbing'},
  {'id': 'cat-hardware', 'name': 'Hardware'},
];

const demoCustomers = <Customer>[
  Customer(
      id: 'c-1',
      storeId: demoStoreId,
      name: 'Hodan Construction',
      totalBalance: 18400,
      isActive: true),
  Customer(
      id: 'c-2',
      storeId: demoStoreId,
      name: 'Mohamed Ali',
      totalBalance: 0,
      isActive: true),
];

const demoOwnerStats = <String, dynamic>{
  'today_sales': 245000,
  'today_cash': 120500,
  'today_bank': 64500,
  'today_mobile_money': 40000,
  'today_credit': 20000,
  'pending_approvals': 3,
  'low_stock_items': 7,
  'customer_debt': 186300.50,
  'daily': {'net_sales': 238400, 'cash_collected': 118000, 'gross_profit': 52700},
  'weekly': {'net_sales': 1386200, 'cash_collected': 902300, 'gross_profit': 311450},
  'inventory_value': 3420000,
  'supplier_payables': 410000,
  'overdue_receivables': 62500,
  'quality_flags': {
    'incomplete_cost_data': 0,
    'unknown_due_dates': 0,
    'unmatched_bank_or_mobile_payments': 0
  },
  'weekly_sales_profit_trend': [
    {'business_date': '2026-12-13', 'net_sales': 168000, 'cash_collected': 101000, 'gross_profit': 37200},
    {'business_date': '2026-12-14', 'net_sales': 214500, 'cash_collected': 139000, 'gross_profit': 48100},
    {'business_date': '2026-12-15', 'net_sales': 187300, 'cash_collected': 120500, 'gross_profit': 41900},
    {'business_date': '2026-12-16', 'net_sales': 241000, 'cash_collected': 150800, 'gross_profit': 55300},
    {'business_date': '2026-12-17', 'net_sales': 129000, 'cash_collected': 81000, 'gross_profit': 28800},
    {'business_date': '2026-12-18', 'net_sales': 208000, 'cash_collected': 191000, 'gross_profit': 46100},
    {'business_date': '2026-12-19', 'net_sales': 238400, 'cash_collected': 118000, 'gross_profit': 52700},
  ],
};

const demoSellerStats = <String, dynamic>{
  'today_sales': 61200,
  'today_cash': 31200,
  'today_bank': 10000,
  'today_mobile_money': 20000,
  'today_credit': 0,
  'pending_approvals': 0,
  'low_stock_items': 7,
  'customer_debt': 0,
};

Map<String, dynamic> demoSale({String paymentMethod = 'mixed'}) => {
      'id': 'sale-demo-0001',
      'invoice_no': 'DD-2026-001',
      'created_at': '2026-12-19T09:41:00Z',
      'profiles': {'full_name': 'Abdi Warsame'},
      'customers': null,
      'sale_type': 'cash',
      'payment_method': paymentMethod,
      'status': 'completed',
      'subtotal': 11770.00,
      'discount': 230.00,
      'total_amount': 11540.00,
      'sale_items': [
        {'product_name': 'Portland Cement 42.5 (50 kg)', 'unit': 'bag', 'quantity': 2, 'unit_price': 1850.00, 'total_price': 3700.00},
        {'product_name': 'Steel Rebar 12 mm', 'unit': 'bar', 'quantity': 3, 'unit_price': 1290.00, 'total_price': 3870.00},
        {'product_name': 'Premium Paint 20 L', 'unit': 'bucket', 'quantity': 1, 'unit_price': 4200.00, 'total_price': 4200.00},
      ],
      'payments': [
        {'payment_method': 'cash', 'amount': 5000.00},
        {'payment_method': 'mobile_money', 'amount': 6540.00},
      ],
    };

const demoStore = <String, dynamic>{
  'name': 'Dhisme Hardware',
  'phone': '+251 911 000 000',
  'address': 'Jigjiga, Somali Region',
};

Purchase _purchase(String id, String? supplier, String status, double total, int day) => Purchase(
      id: id,
      storeId: demoStoreId,
      supplierName: supplier,
      invoiceRef: 'SUP-$id',
      purchaseDate: DateTime(2026, 12, day),
      paymentStatus: status,
      totalAmount: total,
      createdAt: DateTime(2026, 12, day),
    );

final demoPurchases = [
  _purchase('1042', 'Dangote Cement Distributor Jigjiga Main Branch', 'unpaid', 42500, 20),
  _purchase('1041', 'Hormuud Steel', 'partial', 18250.5, 18),
  _purchase('1040', null, 'paid', 3600, 15),
];
