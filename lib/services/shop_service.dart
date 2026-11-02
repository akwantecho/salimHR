import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/shop.dart';
import 'api_client.dart';
import 'api_exceptions.dart';

/// Products shop API (`/api/shop/*`): summary, catalogue, invoices, payments
/// and print links. Failures return null/false/[] and leave the server's
/// (Arabic) message in [error].
class ShopService extends ChangeNotifier {
  final ApiClient _client;

  ShopService(this._client);

  String? _error;
  String? get error => _error;

  void _handleError(DioException e) {
    final apiError = e.error;
    _error = apiError is ApiException ? apiError.message : 'An error occurred';
  }

  Map<String, dynamic>? _dataOf(Response<Map<String, dynamic>> r) =>
      (r.data?['data'] as Map?)?.cast<String, dynamic>();

  Future<ShopSummary?> fetchSummary() async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>('/shop/summary');
      final data = _dataOf(r);
      return data == null ? null : ShopSummary.fromJson(data);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  Future<List<ShopProduct>> fetchProducts({String? query}) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/shop/products',
        queryParameters: {
          if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
        },
      );
      return (r.data?['data'] as List? ?? [])
          .whereType<Map>()
          .map((e) => ShopProduct.fromJson(e.cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// One page of invoices (newest first). Returns the list and whether more
  /// pages follow.
  Future<(List<ShopSale>, bool)> fetchSales({
    String? status,
    String? query,
    int page = 1,
  }) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/shop/sales',
        queryParameters: {
          'status': ?status,
          if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
          'page': page,
        },
      );
      final sales = (r.data?['data'] as List? ?? [])
          .whereType<Map>()
          .map((e) => ShopSale.fromJson(e.cast<String, dynamic>()))
          .toList();
      final meta = (r.data?['meta'] as Map?) ?? const {};
      final current = (meta['current_page'] as num?)?.toInt() ?? page;
      final last = (meta['last_page'] as num?)?.toInt() ?? current;
      return (sales, current < last);
    } on DioException catch (e) {
      _handleError(e);
      return (<ShopSale>[], false);
    }
  }

  Future<ShopSale?> fetchSale(int id) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>('/shop/sales/$id');
      final data = _dataOf(r);
      return data == null ? null : ShopSale.fromJson(data);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Issues an invoice. [items] are `{product_id?, name, qty, unit_price}`;
  /// the server computes the totals.
  Future<ShopSale?> createSale({
    required String customerName,
    String? customerPhone,
    String? customerArea,
    required String saleDate,
    required List<Map<String, dynamic>> items,
    num? discount,
    String? notes,
    num? payAmount,
    String? payMethod,
    String? payReference,
  }) async {
    _error = null;
    try {
      final r = await _client.post<Map<String, dynamic>>(
        '/shop/sales',
        data: {
          'customer_name': customerName,
          'customer_phone': ?customerPhone,
          'customer_area': ?customerArea,
          'sale_date': saleDate,
          'items': items,
          'discount': ?discount,
          'notes': ?notes,
          if (payAmount != null && payAmount > 0) ...{
            'pay_amount': payAmount,
            'pay_method': ?payMethod,
            'pay_reference': ?payReference,
          },
        },
      );
      final data = _dataOf(r);
      return data == null ? null : ShopSale.fromJson(data);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  Future<ShopSale?> addPayment(
    int saleId, {
    required num amount,
    required String method,
    String? reference,
  }) async {
    _error = null;
    try {
      final r = await _client.post<Map<String, dynamic>>(
        '/shop/sales/$saleId/payments',
        data: {'amount': amount, 'method': method, 'reference': ?reference},
      );
      final data = _dataOf(r);
      return data == null ? null : ShopSale.fromJson(data);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// A signed, 30-minute link to the printable invoice (no login needed).
  Future<String?> fetchPrintLink(int saleId) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/shop/sales/$saleId/print-link',
      );
      return _dataOf(r)?['url'] as String?;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }
}
