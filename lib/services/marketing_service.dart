import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/marketing.dart';
import 'api_client.dart';
import 'api_exceptions.dart';

/// A file chosen on the device for a marketing post (reference attachment or
/// finished work). [path] is set for picked videos, for the length check.
class MkUpload {
  final Uint8List bytes;
  final String filename;
  final String? path;

  const MkUpload({required this.bytes, required this.filename, this.path});
}

/// A write call's outcome: the updated record (null on failure — see
/// [MarketingService.error]), the server's message, and whether a status
/// change was held back for missing work.
class MkResult<T> {
  final T? data;
  final String? message;
  final bool heldForWork;

  const MkResult(this.data, {this.message, this.heldForWork = false});

  bool get ok => data != null;
}

/// Everything under `/api/marketing/*` (marketing.manage). Errors leave a
/// readable [error]; the server sometimes sends an empty message on 403/422,
/// which gets a generic fallback here.
class MarketingService extends ChangeNotifier {
  final ApiClient _client;

  MarketingService(this._client);

  String? _error;
  String? get error => _error;

  MkOptions? _options;

  /// Picker lists, cached for the session.
  MkOptions? get options => _options;

  void _handleError(DioException e) {
    final apiError = e.error;
    var message = apiError is ApiException ? apiError.message : '';
    // Prefer the first field error (e.g. a video that's too long) over
    // Laravel's "(and 1 more error)" summary.
    if (apiError is ApiException && apiError.errors != null) {
      final first = apiError.errors!.values
          .whereType<List>()
          .expand((l) => l)
          .map((e) => '$e')
          .firstOrNull;
      if (first != null && first.isNotEmpty) message = first;
    }
    if (message.trim().isEmpty) {
      final code = e.response?.statusCode;
      message = code == 403
          ? 'ما عندك صلاحية لهذا الإجراء'
          : code == 422
              ? 'ما يمكن تنفيذ هذا الإجراء على حالته الحالية'
              : 'تعذّر تنفيذ الطلب';
    }
    _error = message;
  }

  Map<String, dynamic>? _data(Response<Map<String, dynamic>> r) =>
      (r.data?['data'] as Map?)?.cast<String, dynamic>();

  Future<T?> _get<T>(
    String path,
    T Function(Map<String, dynamic> body) parse, {
    Map<String, dynamic>? query,
  }) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/marketing$path',
        queryParameters: query,
      );
      return parse(r.data ?? const {});
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// POST/PUT/PATCH/DELETE whose `data` parses with [parse].
  Future<MkResult<T>> _write<T>(
    String method,
    String path,
    T Function(Map<String, dynamic> data) parse, {
    Object? body,
  }) async {
    _error = null;
    try {
      final r = await _client.request<Map<String, dynamic>>(
        '/marketing$path',
        method: method,
        data: body,
      );
      final data = _data(r);
      return MkResult(
        data == null ? null : parse(data),
        message: r.data?['message'] as String?,
        heldForWork: r.data?['held_for_work'] == true,
      );
    } on DioException catch (e) {
      _handleError(e);
      return const MkResult(null);
    }
  }

  /// A write that answers with just `{message}`. True on success.
  Future<bool> _simple(String method, String path, {Object? body}) async {
    final r = await _write<bool>(method, path, (_) => true, body: body);
    return r.ok || (_error == null);
  }

  FormData _form(Map<String, Object?> fields, {String? filesKey, List<MkUpload> files = const []}) {
    final form = FormData();
    fields.forEach((k, v) {
      if (v != null) form.fields.add(MapEntry(k, '$v'));
    });
    for (final f in files) {
      form.files.add(MapEntry(
        '$filesKey[]',
        MultipartFile.fromBytes(f.bytes, filename: f.filename),
      ));
    }
    return form;
  }

  // ==================== OVERVIEW ====================

  Future<MkOptions?> loadOptions({bool force = false}) async {
    if (_options != null && !force) return _options;
    final o = await _get('/options', (b) => MkOptions.fromJson(
        (b['data'] as Map?)?.cast<String, dynamic>() ?? const {}));
    if (o != null) _options = o;
    return _options;
  }

  Future<MkSummary?> summary() => _get('/summary', (b) => MkSummary.fromJson(
      (b['data'] as Map?)?.cast<String, dynamic>() ?? const {}));

  Future<List<MkGoal>?> goals(String month) => _get(
        '/goals',
        (b) {
          final d = (b['data'] as Map?) ?? const {};
          return [
            for (final m in (d['goals'] as List? ?? const []).whereType<Map>())
              MkGoal.fromJson(m.cast<String, dynamic>()),
          ];
        },
        query: {'month': month},
      );

  // ==================== POSTS ====================

  Future<MkPostsMonth?> posts(String month, {String? status, String? platform}) => _get(
        '/posts',
        MkPostsMonth.fromJson,
        query: {'month': month, 'status': ?status, 'platform': ?platform},
      );

  Future<MkPost?> post(int id) => _get('/posts/$id',
      (b) => MkPost.fromJson((b['data'] as Map?)?.cast<String, dynamic>() ?? const {}));

  /// Create (id null) or update a post. Files go as `attachments[]`; an
  /// update with files is sent as POST + `_method=PUT` (PHP can't read a
  /// multipart PUT).
  Future<MkResult<MkPost>> savePost({
    int? id,
    required Map<String, Object?> fields,
    List<MkUpload> attachments = const [],
  }) {
    if (attachments.isEmpty) {
      return _write(id == null ? 'POST' : 'PUT',
          id == null ? '/posts' : '/posts/$id', MkPost.fromJson,
          body: {for (final e in fields.entries) if (e.value != null) e.key: e.value});
    }
    return _write(
      'POST',
      id == null ? '/posts' : '/posts/$id',
      MkPost.fromJson,
      body: _form({...fields, if (id != null) '_method': 'PUT'},
          filesKey: 'attachments', files: attachments),
    );
  }

  Future<bool> deletePost(int id) => _simple('DELETE', '/posts/$id');

  Future<MkResult<MkPost>> setStatus(int id, String status) =>
      _write('POST', '/posts/$id/status', MkPost.fromJson, body: {'status': status});

  /// Upload the finished work (`work[]`) and send the post for approval.
  Future<MkResult<MkPost>> submitWork(int id, List<MkUpload> work, {String? caption}) =>
      _write('POST', '/posts/$id/submit', MkPost.fromJson,
          body: _form({'caption': (caption?.trim().isEmpty ?? true) ? null : caption},
              filesKey: 'work', files: work));

  Future<MkResult<MkPost>> movePost(int id, String date) =>
      _write('PATCH', '/posts/$id/date', MkPost.fromJson, body: {'publish_date': date});

  Future<MkResult<MkPost>> approvePost(int id) =>
      _write('POST', '/posts/$id/approve', MkPost.fromJson);

  Future<MkResult<MkPost>> returnPost(int id, String note) =>
      _write('POST', '/posts/$id/return', MkPost.fromJson, body: {'review_note': note});

  Future<bool> deleteAsset(int id) => _simple('DELETE', '/assets/$id');

  /// Downloads a protected asset (Bearer token) into the temp folder, for
  /// opening documents with the system viewer.
  Future<File?> downloadAsset(MkAsset asset) async {
    _error = null;
    try {
      final dir = Directory.systemTemp.createTempSync('mk_');
      final safe = asset.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${dir.path}/$safe.${asset.extension}');
      final r = await _client.get<List<int>>(
        asset.url,
        options: Options(responseType: ResponseType.bytes),
      );
      await file.writeAsBytes(r.data ?? const []);
      return file;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  // ==================== OCCASIONS ====================

  Future<List<MkOccasion>?> occasions(String month) => _get(
        '/occasions',
        (b) => [
          for (final m in (b['data'] as List? ?? const []).whereType<Map>())
            MkOccasion.fromJson(m.cast<String, dynamic>()),
        ],
        query: {'month': month},
      );

  /// Returns the server message on success (the response holds only an id).
  Future<String?> addOccasion({
    required String title,
    required String kind,
    required String date,
    String? endDate,
    bool recurring = false,
    String? notes,
  }) async {
    final r = await _write<int>('POST', '/occasions', (d) => (d['id'] as num?)?.toInt() ?? 0,
        body: {
          'title': title,
          'kind': kind,
          'date': date,
          'end_date': ?endDate,
          'recurring': recurring,
          'notes': ?notes,
        });
    return r.ok ? (r.message ?? '') : null;
  }

  Future<bool> deleteOccasion(int id) => _simple('DELETE', '/occasions/$id');

  // ==================== LEADS ====================

  Future<MkLeadsPage?> leads({String? stage, String? q, bool mine = false, int page = 1}) => _get(
        '/leads',
        MkLeadsPage.fromJson,
        query: {
          'stage': ?stage,
          if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
          if (mine) 'mine': 1,
          'page': page,
        },
      );

  Future<MkLead?> lead(int id) => _get('/leads/$id',
      (b) => MkLead.fromJson((b['data'] as Map?)?.cast<String, dynamic>() ?? const {}));

  /// Create (id null) or update a lead. Fields: name, phone, source,
  /// ad_campaign_id, interest, assigned_to, next_follow_up_at.
  Future<MkResult<MkLead>> saveLead({int? id, required Map<String, Object?> fields}) =>
      _write(id == null ? 'POST' : 'PUT', id == null ? '/leads' : '/leads/$id',
          MkLead.fromJson, body: fields);

  Future<bool> deleteLead(int id) => _simple('DELETE', '/leads/$id');

  /// [stage]: new | contacted | booked | lost ([reason] required for lost).
  Future<MkResult<MkLead>> leadStage(int id, String stage, {String? reason}) =>
      _write('POST', '/leads/$id/stage', MkLead.fromJson,
          body: {'stage': stage, 'reason': ?reason});

  /// [kind]: note | call | whatsapp.
  Future<MkResult<MkLead>> leadNote(int id,
          {required String kind, required String body, String? nextFollowUpAt}) =>
      _write('POST', '/leads/$id/notes', MkLead.fromJson,
          body: {'kind': kind, 'body': body, 'next_follow_up_at': ?nextFollowUpAt});

  Future<List<MkPatientRef>> searchPatients(String q) async {
    if (q.trim().length < 2) return const [];
    return await _get(
          '/leads/patients',
          (b) => [
            for (final m in (b['data'] as List? ?? const []))
              ?MkPatientRef.tryParse(m),
          ],
          query: {'q': q.trim()},
        ) ??
        const [];
  }

  Future<MkResult<MkLead>> convertLead(int id, int patientId) =>
      _write('POST', '/leads/$id/convert', MkLead.fromJson, body: {'patient_id': patientId});

  // ==================== IDEAS ====================

  Future<List<MkIdea>?> ideas({String? type, String? season}) => _get(
        '/ideas',
        (b) => [
          for (final m in (b['data'] as List? ?? const []).whereType<Map>())
            MkIdea.fromJson(m.cast<String, dynamic>()),
        ],
        query: {'type': ?type, 'season': ?season},
      );

  Future<MkResult<MkIdea>> addIdea(
          {required String title, String? body, required String season, required String format}) =>
      _write('POST', '/ideas', MkIdea.fromJson,
          body: {'title': title, 'body': ?body, 'season': season, 'format': format});

  Future<bool> deleteIdea(int id) => _simple('DELETE', '/ideas/$id');

  /// Puts the idea on the calendar as a new post (status idea).
  Future<MkResult<MkPost>> scheduleIdea(int id, {required String date, required String platform}) =>
      _write('POST', '/ideas/$id/schedule', MkPost.fromJson,
          body: {'publish_date': date, 'platform': platform});

  // ==================== BUDGET ====================

  Future<MkBudgetState?> budget(String month) => _get('/budget',
      (b) => MkBudgetState.fromJson((b['data'] as Map?)?.cast<String, dynamic>() ?? const {}),
      query: {'month': month});

  /// Admin: set the month's sum.
  Future<MkResult<MkBudgetState>> setBudgetAmount(String month, num amount, {String? notes}) =>
      _write('POST', '/budget', MkBudgetState.fromJson,
          body: {'month': month, 'amount': amount, 'notes': ?notes});

  /// Add (itemId null) or edit a line. Fields: title, kind, amount, vendor,
  /// planned_on, notes.
  Future<MkResult<MkBudgetState>> saveBudgetItem(
          {required int budgetId, int? itemId, required Map<String, Object?> fields}) =>
      _write(itemId == null ? 'POST' : 'PUT',
          itemId == null ? '/budget/$budgetId/items' : '/budget/items/$itemId',
          MkBudgetState.fromJson, body: fields);

  Future<MkResult<MkBudgetState>> deleteBudgetItem(int itemId) =>
      _write('DELETE', '/budget/items/$itemId', MkBudgetState.fromJson);

  Future<MkResult<MkBudgetState>> submitBudget(int id) =>
      _write('POST', '/budget/$id/submit', MkBudgetState.fromJson);

  /// Admin: send back with a note (the field is `note`).
  Future<MkResult<MkBudgetState>> returnBudget(int id, String note) =>
      _write('POST', '/budget/$id/return', MkBudgetState.fromJson, body: {'note': note});

  /// Admin: approve; its lines become draft expenses in [expenseCategoryId].
  Future<MkResult<MkBudgetState>> approveBudget(int id, int expenseCategoryId) =>
      _write('POST', '/budget/$id/approve', MkBudgetState.fromJson,
          body: {'expense_category_id': expenseCategoryId});
}
