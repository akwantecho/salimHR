/// Products shop (braces & supports) — its own catalogue, invoices and
/// payments, separate from the clinic. Backed by `/api/shop/*`; used by the
/// shop-only «موظف مبيعات» account and by admins (shop.manage).
library;

import '../utils/currency.dart';

num _num(dynamic v) => v is num ? v : (num.tryParse('${v ?? ''}') ?? 0);

String? _str(dynamic v) =>
    (v == null || v.toString().trim().isEmpty) ? null : v.toString();

/// Shop money is shown with three decimals (Omani rial).
String formatShopMoney(num v) => v.toStringAsFixed(3);

class ShopSummary {
  final num todayTotal;
  final int todayCount;
  final int unpaidCount;
  final String currency;

  const ShopSummary({
    this.todayTotal = 0,
    this.todayCount = 0,
    this.unpaidCount = 0,
    this.currency = omrSign,
  });

  factory ShopSummary.fromJson(Map<String, dynamic> json) => ShopSummary(
    todayTotal: _num(json['today_total']),
    todayCount: _num(json['today_count']).toInt(),
    unpaidCount: _num(json['unpaid_count']).toInt(),
    currency: _str(json['currency']) ?? omrSign,
  );
}

class ShopProduct {
  final int id;
  final String name;

  /// Name with size, e.g. «جبيرة ركبة · L» — used as the invoice line text.
  final String label;
  final String? size;
  final String? category;
  final String? sku;
  final num price;
  final num stock;
  final bool lowStock;

  const ShopProduct({
    required this.id,
    required this.name,
    required this.label,
    this.size,
    this.category,
    this.sku,
    required this.price,
    required this.stock,
    this.lowStock = false,
  });

  factory ShopProduct.fromJson(Map<String, dynamic> json) {
    final name = _str(json['name']) ?? '-';
    return ShopProduct(
      id: _num(json['id']).toInt(),
      name: name,
      label: _str(json['label']) ?? name,
      size: _str(json['size']),
      category: _str(json['category']),
      sku: _str(json['sku']),
      price: _num(json['price']),
      stock: _num(json['stock']),
      lowStock: json['low_stock'] == true,
    );
  }
}

class ShopSaleItem {
  final int? productId;
  final String name;
  final num qty;
  final num unitPrice;
  final num lineTotal;

  const ShopSaleItem({
    this.productId,
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
  });

  factory ShopSaleItem.fromJson(Map<String, dynamic> json) => ShopSaleItem(
    productId: (json['product_id'] as num?)?.toInt(),
    name: _str(json['name']) ?? '-',
    qty: _num(json['qty']),
    unitPrice: _num(json['unit_price']),
    lineTotal: _num(json['line_total']),
  );
}

class ShopPayment {
  final int id;
  final num amount;
  final String? methodLabel;
  final String? reference;
  final String? paymentDate;
  final String? receivedBy;

  const ShopPayment({
    required this.id,
    required this.amount,
    this.methodLabel,
    this.reference,
    this.paymentDate,
    this.receivedBy,
  });

  factory ShopPayment.fromJson(Map<String, dynamic> json) => ShopPayment(
    id: _num(json['id']).toInt(),
    amount: _num(json['amount']),
    methodLabel: _str(json['method_label']) ?? _str(json['method']),
    reference: _str(json['reference']),
    paymentDate: _str(json['payment_date']),
    receivedBy: _str(json['received_by']),
  );
}

/// An invoice. The list endpoint returns it without items/payments (with
/// `items_count` instead); the detail endpoints return it in full.
class ShopSale {
  final int id;
  final String number;
  final String? saleDate;
  final String status; // unpaid | partial | paid | void
  final String? statusLabel;
  final String customerName;
  final String? customerPhone;
  final String? customerArea;
  final List<ShopSaleItem> items;
  final int itemsCount;
  final num subtotal;
  final num discount;
  final num total;
  final num paid;
  final num balance;
  final String? notes;
  final List<ShopPayment> payments;
  final String? voidReason;
  final String? createdBy;

  const ShopSale({
    required this.id,
    required this.number,
    this.saleDate,
    required this.status,
    this.statusLabel,
    required this.customerName,
    this.customerPhone,
    this.customerArea,
    this.items = const [],
    this.itemsCount = 0,
    this.subtotal = 0,
    this.discount = 0,
    this.total = 0,
    this.paid = 0,
    this.balance = 0,
    this.notes,
    this.payments = const [],
    this.voidReason,
    this.createdBy,
  });

  factory ShopSale.fromJson(Map<String, dynamic> json) {
    final customer = (json['customer'] as Map?)?.cast<String, dynamic>() ?? {};
    final items = (json['items'] as List?)
            ?.whereType<Map>()
            .map((e) => ShopSaleItem.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const <ShopSaleItem>[];
    return ShopSale(
      id: _num(json['id']).toInt(),
      number: _str(json['number']) ?? '#${json['id']}',
      saleDate: _str(json['sale_date']),
      status: _str(json['status']) ?? 'unpaid',
      statusLabel: _str(json['status_label']),
      customerName: _str(customer['name']) ?? '-',
      customerPhone: _str(customer['phone']),
      customerArea: _str(customer['area']),
      items: items,
      itemsCount: (json['items_count'] as num?)?.toInt() ?? items.length,
      subtotal: _num(json['subtotal']),
      discount: _num(json['discount']),
      total: _num(json['total']),
      paid: _num(json['paid']),
      balance: _num(json['balance']),
      notes: _str(json['notes']),
      payments: (json['payments'] as List?)
              ?.whereType<Map>()
              .map((e) => ShopPayment.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      voidReason: _str(json['void_reason']),
      createdBy: _str(json['created_by']),
    );
  }

  bool get isVoid => status == 'void';

  bool get canPay => !isVoid && balance > 0;
}
