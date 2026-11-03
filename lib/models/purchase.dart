/// Purchase orders created from a «تم الشراء» inventory request. The admin
/// (accounting.manage) fills in the real prices and the supplier's invoice,
/// then saving posts it as an expense. Backed by `/api/purchases`.
library;

num _num(dynamic v) => v is num ? v : (num.tryParse('${v ?? ''}') ?? 0);

String? _str(dynamic v) =>
    (v == null || v.toString().trim().isEmpty) ? null : v.toString();

/// The short `purchase_order` attached to an inventory request.
class PurchaseOrderRef {
  final int id;
  final String status;
  final bool editable;
  final num totalAmount;

  const PurchaseOrderRef({
    required this.id,
    required this.status,
    required this.editable,
    required this.totalAmount,
  });

  static PurchaseOrderRef? tryParse(dynamic json) {
    if (json is! Map) return null;
    return PurchaseOrderRef(
      id: _num(json['id']).toInt(),
      status: _str(json['status']) ?? 'draft',
      editable: json['editable'] == true,
      totalAmount: _num(json['total_amount']),
    );
  }
}

class PurchaseItem {
  final int? inventoryItemId;
  final String description;
  final num qty;
  final num unitCost;
  final num vatAmount;

  const PurchaseItem({
    this.inventoryItemId,
    required this.description,
    required this.qty,
    required this.unitCost,
    this.vatAmount = 0,
  });

  factory PurchaseItem.fromJson(Map<String, dynamic> json) => PurchaseItem(
    inventoryItemId: (json['inventory_item_id'] as num?)?.toInt(),
    description: _str(json['description']) ?? '-',
    qty: _num(json['qty']),
    unitCost: _num(json['unit_cost']),
    vatAmount: _num(json['vat_amount']),
  );
}

class PurchaseOrder {
  final int id;
  final String status;
  final bool editable;
  final String? purchaseDate;
  final int? supplierId;
  final String? supplierName;
  final String? invoiceNumber;
  final String? invoiceUrl;
  final String? receiptUrl;
  final String? sourceRequestNo;
  final List<PurchaseItem> items;
  final num totalBeforeVat;
  final num vatAmount;
  final num totalAmount;

  const PurchaseOrder({
    required this.id,
    required this.status,
    required this.editable,
    this.purchaseDate,
    this.supplierId,
    this.supplierName,
    this.invoiceNumber,
    this.invoiceUrl,
    this.receiptUrl,
    this.sourceRequestNo,
    this.items = const [],
    this.totalBeforeVat = 0,
    this.vatAmount = 0,
    this.totalAmount = 0,
  });

  factory PurchaseOrder.fromJson(Map<String, dynamic> json) {
    final supplier = json['supplier'] as Map?;
    final source = json['source_request'] as Map?;
    return PurchaseOrder(
      id: _num(json['id']).toInt(),
      status: _str(json['status']) ?? 'draft',
      editable: json['editable'] == true,
      purchaseDate: _str(json['purchase_date']),
      supplierId: (supplier?['id'] as num?)?.toInt(),
      supplierName: _str(supplier?['name']),
      invoiceNumber: _str(json['invoice_number']),
      invoiceUrl: _str(json['invoice_url']),
      receiptUrl: _str(json['receipt_url']),
      sourceRequestNo: _str(source?['request_no']),
      items: (json['items'] as List?)
              ?.whereType<Map>()
              .map((e) => PurchaseItem.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      totalBeforeVat: _num(json['total_before_vat']),
      vatAmount: _num(json['vat_amount']),
      totalAmount: _num(json['total_amount']),
    );
  }

  /// Title: the source request number, else the order id.
  String get label => sourceRequestNo ?? '#$id';
}
