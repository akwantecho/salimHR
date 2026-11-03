import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/purchase.dart';
import '../models/reception.dart' show NamedRef;
import 'api_client.dart';
import 'api_exceptions.dart';

/// Result of saving a purchase order: [posted] is false when it saved but
/// the expense posting failed (retry from the web). [message] is the
/// server's text either way.
typedef PurchaseSaveResult = ({PurchaseOrder? order, bool posted, String? message});

/// Purchase orders (`/api/purchases`, accounting.manage): drafts waiting for
/// real prices, the supplier list, and save-and-post-as-expense.
class PurchaseService extends ChangeNotifier {
  final ApiClient _client;

  PurchaseService(this._client);

  String? _error;
  String? get error => _error;

  void _handleError(DioException e) {
    final apiError = e.error;
    _error = apiError is ApiException ? apiError.message : 'An error occurred';
  }

  /// Purchase orders still waiting for prices.
  Future<List<PurchaseOrder>> fetchDrafts() async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/purchases',
        queryParameters: {'status': 'draft'},
      );
      return (r.data?['data'] as List? ?? [])
          .whereType<Map>()
          .map((e) => PurchaseOrder.fromJson(e.cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  Future<PurchaseOrder?> fetchPurchase(int id) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>('/purchases/$id');
      final data = (r.data?['data'] as Map?)?.cast<String, dynamic>();
      return data == null ? null : PurchaseOrder.fromJson(data);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Makes a draft purchase order by hand for an inventory request that got
  /// none automatically: every item goes under [supplierId] at catalogue cost
  /// (0 when unknown). 422 when the request already has one or its status
  /// doesn't allow it.
  Future<PurchaseOrder?> createFromRequest(int requestId, int supplierId) async {
    _error = null;
    try {
      final r = await _client.post<Map<String, dynamic>>(
        '/inventory/requests/$requestId/purchase-order',
        data: {'supplier_id': supplierId},
      );
      final data = (r.data?['data'] as Map?)?.cast<String, dynamic>();
      return data == null ? null : PurchaseOrder.fromJson(data);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  Future<List<NamedRef>> fetchSuppliers() async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>('/suppliers');
      return (r.data?['data'] as List? ?? [])
          .whereType<Map>()
          .map((e) => NamedRef.fromJson(e.cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Saves the real prices + supplier invoice and posts it as an expense
  /// (multipart). All lines are sent — saving replaces them.
  Future<PurchaseSaveResult?> save(
    int id, {
    required int supplierId,
    String? invoiceNumber,
    String? purchaseDate,
    required List<PurchaseItem> items,
    Uint8List? invoiceBytes,
    String? invoiceFilename,
    Uint8List? receiptBytes,
    String? receiptFilename,
  }) async {
    _error = null;
    final form = FormData();
    void field(String k, Object? v) {
      if (v != null) form.fields.add(MapEntry(k, '$v'));
    }

    field('supplier_id', supplierId);
    field('invoice_number', invoiceNumber);
    field('purchase_date', purchaseDate);
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      field('items[$i][inventory_item_id]', it.inventoryItemId);
      field('items[$i][description]', it.description);
      field('items[$i][qty]', it.qty);
      field('items[$i][unit_cost]', it.unitCost);
      field('items[$i][vat_amount]', it.vatAmount);
    }
    if (invoiceBytes != null && invoiceFilename != null) {
      form.files.add(MapEntry(
        'invoice_file',
        MultipartFile.fromBytes(invoiceBytes, filename: invoiceFilename),
      ));
    }
    if (receiptBytes != null && receiptFilename != null) {
      form.files.add(MapEntry(
        'payment_receipt',
        MultipartFile.fromBytes(receiptBytes, filename: receiptFilename),
      ));
    }

    try {
      final r = await _client.post<Map<String, dynamic>>(
        '/purchases/$id',
        data: form,
      );
      final data = (r.data?['data'] as Map?)?.cast<String, dynamic>();
      return (
        order: data == null ? null : PurchaseOrder.fromJson(data),
        posted: r.data?['posted'] == true,
        message: r.data?['message'] as String?,
      );
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }
}
