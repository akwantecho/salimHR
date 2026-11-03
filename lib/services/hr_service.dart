import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../models/reception.dart';
import 'api_client.dart';
import 'api_exceptions.dart';

/// One Server-Sent Event from the streaming assistant endpoint.
/// [type] is one of: meta | delta | done | error.
class AiStreamEvent {
  final String type;
  final String? text;
  final String? conversationId;
  final String? message;

  /// Optional follow-up suggestions the backend may attach (usually on `done`
  /// or a dedicated `suggest` event).
  final List<String>? suggestions;

  const AiStreamEvent({
    required this.type,
    this.text,
    this.conversationId,
    this.message,
    this.suggestions,
  });
}

/// Service for HR operations including dashboard, approvals, and employee management
class HRService extends ChangeNotifier {
  final ApiClient _client;

  HRDashboard? _dashboard;
  List<Approval> _pendingApprovals = [];
  List<LeaveType> _leaveTypes = [];
  Map<String, dynamic> _approvalCounts = {};
  bool _isLoading = false;
  String? _error;

  HRService(this._client);

  // Getters
  HRDashboard? get dashboard => _dashboard;
  List<Approval> get pendingApprovals => _pendingApprovals;
  List<LeaveType> get leaveTypes => _leaveTypes;
  Map<String, dynamic> get approvalCounts => _approvalCounts;
  int get totalPendingApprovals => _approvalCounts['total'] as int? ?? 0;
  int get pendingLeavesCount => _approvalCounts['leaves'] as int? ?? 0;
  int get pendingExcusesCount => _approvalCounts['excuses'] as int? ?? 0;
  int get pendingInventoryCount =>
      _approvalCounts['inventory_requests'] as int? ?? 0;
  int get pendingPayrollCount => _approvalCounts['payroll'] as int? ?? 0;
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// Fetch HR dashboard data
  Future<void> fetchDashboard() async {
    _setLoading(true);
    _error = null;

    try {
      final response = await _client.get<Map<String, dynamic>>('/hr/dashboard');
      _dashboard = HRDashboard.fromJson(response.data!);
      _setLoading(false);
    } on DioException catch (e) {
      _handleError(e);
    }
  }

  /// Fetch all pending approvals
  Future<void> fetchPendingApprovals({String? type}) async {
    _setLoading(true);
    _error = null;

    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/approvals',
        queryParameters: type != null ? {'type': type} : null,
      );
      final responseData = response.data!;
      final data = responseData['data'] as Map<String, dynamic>? ?? {};
      _approvalCounts = responseData['counts'] as Map<String, dynamic>? ?? {};

      _pendingApprovals = [];

      // Parse leaves
      final leaves = data['leaves'] as List<dynamic>? ?? [];
      for (final leave in leaves) {
        _pendingApprovals.add(
          Approval.fromJson(leave as Map<String, dynamic>, ApprovalType.leave),
        );
      }

      // Parse medical excuses
      final excuses = data['excuses'] as List<dynamic>? ?? [];
      for (final excuse in excuses) {
        _pendingApprovals.add(
          Approval.fromJson(
            excuse as Map<String, dynamic>,
            ApprovalType.medicalExcuse,
          ),
        );
      }

      // Parse inventory requests
      final inventory = data['inventory_requests'] as List<dynamic>? ?? [];
      for (final request in inventory) {
        _pendingApprovals.add(
          Approval.fromJson(
            request as Map<String, dynamic>,
            ApprovalType.inventory,
          ),
        );
      }

      // Parse payroll
      final payroll = data['payroll'] as List<dynamic>? ?? [];
      for (final pay in payroll) {
        _pendingApprovals.add(
          Approval.fromJson(pay as Map<String, dynamic>, ApprovalType.payroll),
        );
      }

      // Parse patient-transfer requests
      final transfers = data['transfers'] as List<dynamic>? ?? [];
      for (final r in transfers) {
        _pendingApprovals.add(
          Approval.fromJson(r as Map<String, dynamic>, ApprovalType.transfer),
        );
      }

      // Parse loan (salary advance) requests
      final loans = data['loans'] as List<dynamic>? ?? [];
      for (final r in loans) {
        _pendingApprovals.add(
          Approval.fromJson(r as Map<String, dynamic>, ApprovalType.loan),
        );
      }

      _setLoading(false);
    } on DioException catch (e) {
      _handleError(e);
    }
  }

  /// Approve a leave request (route expects PUT)
  Future<bool> approveLeave(int leaveId, {String? notes}) async {
    return _processApproval('/approvals/leaves/$leaveId/approve',
        notes: notes, put: true);
  }

  /// Reject a leave request (route expects PUT)
  Future<bool> rejectLeave(int leaveId, {required String reason}) async {
    return _processApproval(
      '/approvals/leaves/$leaveId/reject',
      reason: reason,
      put: true,
    );
  }

  /// Approve a medical excuse (route expects PUT)
  Future<bool> approveExcuse(int excuseId, {String? notes}) async {
    return _processApproval(
      '/approvals/excuses/$excuseId/approve',
      notes: notes,
      put: true,
    );
  }

  /// Reject a medical excuse (route expects PUT)
  Future<bool> rejectExcuse(int excuseId, {required String reason}) async {
    return _processApproval(
      '/approvals/excuses/$excuseId/reject',
      reason: reason,
      put: true,
    );
  }

  /// Transfer requests directed to the current specialist, awaiting their
  /// accept/reject. Backed by `GET /api/employee/incoming-transfers`.
  Future<List<IncomingTransfer>> fetchIncomingTransfers() async {
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/employee/incoming-transfers',
      );
      final data = r.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => IncomingTransfer.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Specialist accepts an incoming transfer → it moves to admin approval.
  Future<bool> acceptIncomingTransfer(int id) async {
    try {
      await _client.post('/employee/incoming-transfers/$id/accept');
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Specialist rejects an incoming transfer with a reason (sent to the
  /// requesting specialist).
  Future<bool> rejectIncomingTransfer(int id, String reason) async {
    try {
      await _client.post('/employee/incoming-transfers/$id/reject',
          data: {'reason': reason});
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Approve an employee request (patient transfer / loan). [type] is
  /// 'transfer' | 'loan' to route correctly on the server.
  Future<bool> approveRequest(int requestId,
      {required String type, String? notes}) async {
    return _processApproval('/approvals/requests/$requestId/approve',
        notes: notes, type: type);
  }

  /// Reject an employee request (patient transfer / loan).
  Future<bool> rejectRequest(int requestId,
      {required String type, required String reason}) async {
    return _processApproval('/approvals/requests/$requestId/reject',
        reason: reason, type: type);
  }

  /// Approve an inventory request (route expects PUT)
  Future<bool> approveInventoryRequest(int requestId, {String? notes}) async {
    return _processApproval(
      '/approvals/inventory/$requestId/approve',
      notes: notes,
      put: true,
    );
  }

  /// Reject an inventory request (route expects PUT)
  Future<bool> rejectInventoryRequest(
    int requestId, {
    required String reason,
  }) async {
    return _processApproval(
      '/approvals/inventory/$requestId/reject',
      reason: reason,
      put: true,
    );
  }

  /// Approve payroll
  Future<bool> approvePayroll(int payrollId, {String? notes}) async {
    return _processApproval(
      '/approvals/payroll/$payrollId/approve',
      notes: notes,
      put: true,
    );
  }

  /// Reject payroll (route expects PUT)
  Future<bool> rejectPayroll(int payrollId, {required String reason}) async {
    return _processApproval(
      '/approvals/payroll/$payrollId/reject',
      reason: reason,
      put: true,
    );
  }

  /// Generic approval processing.
  ///
  /// The backend is inconsistent about verbs: leaves / excuses / inventory
  /// approvals expect **PUT**, while employee-request (transfer/loan) approvals
  /// expect **POST**. Pass [put] to match the route or the call 405s and the
  /// button silently does nothing.
  Future<bool> _processApproval(
    String endpoint, {
    String? notes,
    String? reason,
    String? type,
    bool put = false,
  }) async {
    _setLoading(true);
    _error = null;

    final data = {'notes': ?notes, 'reason': ?reason, 'type': ?type};
    try {
      if (put) {
        await _client.put(endpoint, data: data);
      } else {
        await _client.post(endpoint, data: data);
      }

      // Refresh approvals list
      await fetchPendingApprovals();
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Manager: rich clinic dashboard stats.
  Future<Map<String, dynamic>> fetchManagerDashboard() async {
    try {
      final res = await _client.get<Map<String, dynamic>>('/manager/dashboard');
      return (res.data?['data']?['stats'] as Map?)?.cast<String, dynamic>() ??
          {};
    } on DioException catch (e) {
      _handleError(e);
      return {};
    }
  }

  /// Manager: clinic-wide appointments for a date.
  Future<List<ReceptionAppointment>> fetchClinicAppointments({
    String? date,
  }) async {
    try {
      final res = await _client.get<Map<String, dynamic>>(
        '/manager/appointments',
        queryParameters: {'date': ?date},
      );
      final data = res.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => ReceptionAppointment.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Manager: invoices overview — `{ stats: {...}, invoices: [InvoiceItem] }`.
  Future<Map<String, dynamic>> fetchManagerInvoices() async {
    try {
      final res = await _client.get<Map<String, dynamic>>('/manager/invoices');
      final data = res.data?['data'] as Map<String, dynamic>? ?? {};
      return {
        'stats': (data['stats'] as Map?)?.cast<String, dynamic>() ?? {},
        'invoices': ((data['invoices'] as List?) ?? [])
            .map((e) => InvoiceItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      };
    } on DioException catch (e) {
      _handleError(e);
      return {'stats': {}, 'invoices': <InvoiceItem>[]};
    }
  }

  /// Manager: enable/disable an employee's app login. Returns the new state,
  /// or null on failure (with [error] set).
  Future<bool?> toggleEmployeeAccess(int employeeId) async {
    _error = null;
    try {
      final res = await _client.post<Map<String, dynamic>>(
        '/manager/employees/$employeeId/toggle-access',
      );
      return res.data?['data']?['access_enabled'] as bool?;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Manager: clinic staff directory.
  Future<List<StaffMember>> fetchClinicStaff() async {
    try {
      final res = await _client.get<Map<String, dynamic>>('/manager/employees');
      final data = res.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => StaffMember.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Fetch the active promotional banners for the home carousel.
  /// Backed by `GET /api/app/config` which returns `banners[]` including the
  /// admin display fields (text_align, shadow, text/button colours, style).
  /// The server already returns only the currently-scheduled banners.
  Future<List<PromoBanner>> fetchPromoBanners({String lang = 'ar'}) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/app/config',
        queryParameters: {'lang': lang},
      );
      // banners may live under data.banners or top-level banners.
      final root = response.data ?? const {};
      final inner = root['data'];
      final list = (inner is Map ? inner['banners'] : root['banners'])
              as List<dynamic>? ??
          const [];
      return list
          .map((e) => PromoBanner.fromJson(e as Map<String, dynamic>))
          .where((b) => b.active)
          .toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Fetch the admin-controlled app-open signals: the announcement from
  /// `GET /api/app/config`, and the version/maintenance status from the public
  /// `GET /api/app/status`. Returns an empty [AppMeta] on failure so startup
  /// never blocks on it.
  Future<AppMeta> fetchAppMeta({String lang = 'ar'}) async {
    AppNotice? notice;
    AppStatus? status;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/app/config',
        queryParameters: {'lang': lang},
      );
      final root = r.data ?? const {};
      final inner = root['data'];
      final m = (inner is Map ? inner : root).cast<String, dynamic>();
      notice = AppNotice.fromJson(
          (m['announcement'] ?? m['notice']) as Map<String, dynamic>?);
    } on DioException catch (_) {}
    try {
      status = await fetchAppStatus(lang: lang);
    } on DioException catch (_) {}
    return AppMeta(notice: notice, status: status);
  }

  /// Public app status (version gate + maintenance). Backed by
  /// `GET /api/app/status` — reachable before login.
  Future<AppStatus?> fetchAppStatus({String lang = 'ar'}) async {
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/app/status',
        queryParameters: {'lang': lang},
      );
      final root = r.data ?? const {};
      final inner = root['data'];
      final m = (inner is Map ? inner : root).cast<String, dynamic>();
      return AppStatus.fromJson(m);
    } on DioException catch (_) {
      return null;
    }
  }

  /// Fetch HR reports
  Future<Map<String, dynamic>> fetchReport({
    required String type,
    String? startDate,
    String? endDate,
    int? departmentId,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/hr/reports',
        queryParameters: {
          'type': type,
          'start_date': ?startDate,
          'end_date': ?endDate,
          'department_id': ?departmentId,
        },
      );
      return response.data ?? {};
    } on DioException catch (e) {
      _handleError(e);
      return {};
    }
  }

  /// Fetch leave types (admin scope — uses /hr/leave-types).
  Future<void> fetchLeaveTypes() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/hr/leave-types',
      );
      final data = response.data!['data'] as List<dynamic>? ?? [];
      _leaveTypes = data
          .map((e) => LeaveType.fromJson(e as Map<String, dynamic>))
          .toList();
      notifyListeners();
    } on DioException catch (e) {
      _handleError(e);
    }
  }

  /// Fetch leave types accessible to the authenticated employee (no admin
  /// permission required). Used by the specialist leave request form.
  Future<List<LeaveType>> fetchMyLeaveTypes() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/employee/leave-types',
      );
      final data = response.data!['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => LeaveType.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Fetch employee bonuses and deductions (admin)
  Future<List<EmployeeBonus>> fetchBonusesDeductions({
    int? employeeId,
    int? month,
    int? year,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/hr/bonuses',
        queryParameters: {
          'employee_id': ?employeeId,
          'month': ?month,
          'year': ?year,
        },
      );

      final wrapper = response.data!['data'];
      final List<dynamic> items;
      if (wrapper is Map<String, dynamic>) {
        items = wrapper['data'] as List<dynamic>? ?? [];
      } else if (wrapper is List) {
        items = wrapper;
      } else {
        items = [];
      }
      return items
          .map((e) => EmployeeBonus.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Add bonus or deduction (admin)
  Future<bool> addBonusDeduction({
    required int employeeId,
    required String type,
    required double amount,
    String? reason,
    required int month,
    required int year,
  }) async {
    _setLoading(true);
    _error = null;

    try {
      await _client.post(
        '/hr/bonuses',
        data: {
          'employee_id': employeeId,
          'bonus_type': type,
          'amount': amount,
          'reason': reason,
          'period_month': month,
          'period_year': year,
        },
      );

      _setLoading(false);
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  // ==================== EMPLOYEE SELF-SERVICE ====================

  /// Fetch the authenticated employee's bonuses (self-service)
  Future<Map<String, dynamic>> fetchMyBonuses({int? month, int? year}) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/employee/bonuses',
        queryParameters: {'month': ?month, 'year': ?year},
      );
      return response.data ?? {};
    } on DioException catch (e) {
      _handleError(e);
      return {};
    }
  }

  /// Fetch the authenticated employee's notes (self-service)
  Future<List<EmployeeNote>> fetchMyNotes({String direction = 'all'}) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/employee/notes',
        queryParameters: {'direction': direction},
      );
      final data = response.data!['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => EmployeeNote.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Send a note from employee to admin (self-service)
  Future<bool> sendMyNote(
    String note, {
    Uint8List? fileBytes,
    String? filename,
  }) async {
    _setLoading(true);
    _error = null;

    try {
      final Object data = (fileBytes != null && filename != null)
          ? FormData.fromMap({
              'note': note,
              'attachment':
                  MultipartFile.fromBytes(fileBytes, filename: filename),
            })
          : {'note': note};
      await _client.post('/employee/notes', data: data);
      _setLoading(false);
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Admin: all employee→admin notes (with replies) for the notes inbox.
  /// Backed by `GET /api/manager/notes`.
  Future<List<EmployeeNote>> fetchAdminNotes() async {
    try {
      final response = await _client.get<Map<String, dynamic>>('/manager/notes');
      final data = response.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => EmployeeNote.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Patient reports & radiology images (uploaded from the web panel), shown
  /// read-only inside the patient's file. Backed by
  /// `GET /api/patients/{id}/reports`.
  Future<List<PatientReport>> fetchPatientReports(int patientId) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/patients/$patientId/reports',
      );
      final data = response.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => PatientReport.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Expense categories for the admin expense form.
  /// Backed by `GET /api/admin/expense-categories`.
  Future<List<NamedRef>> fetchExpenseCategories() async {
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/admin/expense-categories',
      );
      final data = r.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => NamedRef.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Record an expense (optionally with a receipt image). Posts to the same
  /// accounting flow as the web panel. Backed by `POST /api/admin/expenses`.
  Future<bool> submitExpense({
    required String expenseDate,
    required int categoryId,
    required double amountBeforeVat,
    required double vatAmount,
    String? vendorName,
    String? description,
    String? paymentMethod,
    Uint8List? receiptBytes,
    String? receiptFilename,
  }) async {
    try {
      final map = <String, dynamic>{
        'expense_date': expenseDate,
        'category_id': categoryId,
        'amount_before_vat': amountBeforeVat,
        'vat_amount': vatAmount,
        'total_amount': amountBeforeVat + vatAmount,
        if (vendorName != null && vendorName.isNotEmpty) 'vendor_name': vendorName,
        if (description != null && description.isNotEmpty) 'description': description,
        if (paymentMethod != null) 'payment_method': paymentMethod,
      };
      if (receiptBytes != null && receiptFilename != null) {
        map['receipt'] =
            MultipartFile.fromBytes(receiptBytes, filename: receiptFilename);
        await _client.post('/admin/expenses', data: FormData.fromMap(map));
      } else {
        await _client.post('/admin/expenses', data: map);
      }
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Admin: one month's expenses (YYYY-MM) with totals, optionally one
  /// category. Backed by `GET /api/admin/expenses`. Null on failure.
  Future<ExpenseMonth?> fetchExpenses({
    required String month,
    int? categoryId,
  }) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/admin/expenses',
        queryParameters: {'month': month, 'category_id': ?categoryId},
      );
      return ExpenseMonth.fromJson(r.data ?? const {});
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  Future<ExpenseEntry?> fetchExpense(int id) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>('/admin/expenses/$id');
      final data = (r.data?['data'] as Map?)?.cast<String, dynamic>();
      return data == null ? null : ExpenseEntry.fromJson(data);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Admin: edit an expense (multipart; a new receipt replaces the old one).
  /// The server re-posts it to the GL like the web panel.
  Future<bool> updateExpense(
    int id, {
    required String expenseDate,
    required int categoryId,
    required double amountBeforeVat,
    required double vatAmount,
    String? vendorName,
    String? description,
    String? paymentMethod,
    Uint8List? receiptBytes,
    String? receiptFilename,
  }) async {
    _error = null;
    try {
      final map = <String, dynamic>{
        'expense_date': expenseDate,
        'category_id': categoryId,
        'amount_before_vat': amountBeforeVat,
        'vat_amount': vatAmount,
        'total_amount': amountBeforeVat + vatAmount,
        'vendor_name': vendorName ?? '',
        'description': description ?? '',
        'payment_method': ?paymentMethod,
        if (receiptBytes != null && receiptFilename != null)
          'receipt':
              MultipartFile.fromBytes(receiptBytes, filename: receiptFilename),
      };
      await _client.post('/admin/expenses/$id', data: FormData.fromMap(map));
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Admin: post a draft expense to the GL.
  Future<bool> postExpense(int id) async {
    _error = null;
    try {
      await _client.post('/admin/expenses/$id/post');
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Admin only: permanently delete an expense (for entries that never
  /// happened — tests, duplicates).
  Future<bool> deleteExpense(int id) async {
    _error = null;
    try {
      await _client.delete('/admin/expenses/$id');
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// A signed link to the printable month-end expenses report.
  Future<String?> fetchExpensesReportLink(String month) async {
    _error = null;
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/admin/expenses/report-link',
        queryParameters: {'month': month},
      );
      return (r.data?['data'] as Map?)?['url'] as String?;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Fetch the physical examination for an appointment (creates a draft shape
  /// when none exists). Backed by `GET /api/appointments/{id}/physical-exam`.
  Future<PhysicalExam?> fetchPhysicalExam(int appointmentId) async {
    try {
      final r = await _client.get<Map<String, dynamic>>(
        '/appointments/$appointmentId/physical-exam',
      );
      final data = r.data?['data'] as Map<String, dynamic>?;
      return data != null ? PhysicalExam.fromJson(data) : PhysicalExam();
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Save the physical examination. Backed by
  /// `POST /api/appointments/{id}/physical-exam`.
  Future<bool> savePhysicalExam(int appointmentId, PhysicalExam exam) async {
    try {
      await _client.post(
        '/appointments/$appointmentId/physical-exam',
        data: exam.toJson(),
      );
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Downloads a protected file (e.g. a patient report) with the auth token
  /// applied by the client interceptor, returning its bytes.
  Future<Uint8List?> downloadFileBytes(String url) async {
    try {
      final response = await _client.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      final data = response.data;
      return data != null ? Uint8List.fromList(data) : null;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Admin: reply to an employee note.
  /// Backed by `POST /api/manager/notes/{note}/reply`.
  Future<bool> replyToNote(
    int noteId,
    String reply, {
    Uint8List? fileBytes,
    String? filename,
  }) async {
    try {
      final Object data = (fileBytes != null && filename != null)
          ? FormData.fromMap({
              'note': reply,
              'attachment':
                  MultipartFile.fromBytes(fileBytes, filename: filename),
            })
          : {'note': reply};
      await _client.post('/manager/notes/$noteId/reply', data: data);
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Manager: delete an employee note to keep the inbox tidy.
  /// Backend: DELETE /manager/notes/{id}.
  Future<bool> deleteNote(int noteId) async {
    try {
      await _client.delete('/manager/notes/$noteId');
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Admin: the clinic's open maintenance requests (new / in progress / on
  /// hold). Backed by `GET /api/maintenance/requests?status=open`.
  Future<List<MaintenanceRequest>> fetchMaintenanceRequests() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/maintenance/requests',
        queryParameters: {'status': 'open'},
      );
      final data = response.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => MaintenanceRequest.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Admin: "تمت الصيانة" — closes the request as completed (updates it in the
  /// web maintenance section and notifies whoever raised it).
  Future<bool> completeMaintenance(int requestId, {String? note}) async {
    _error = null;
    try {
      await _client.post(
        '/maintenance/requests/$requestId/complete',
        data: {'note': ?note},
      );
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Admin: the clinic's open inventory requests (submitted + approved),
  /// with their items. Backed by `GET /api/inventory/requests/manage`.
  Future<List<InventoryRequest>> fetchOpenInventoryRequests() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/inventory/requests/manage',
        queryParameters: {'status': 'open'},
      );
      final data = response.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => InventoryRequest.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Admin: "تم الشراء" — the missing items were bought and handed over, so
  /// the request is closed as fulfilled (no stock is issued from inventory).
  /// Returns the updated request, carrying the draft purchase order (if one
  /// was made) for pricing; null on failure.
  Future<InventoryRequest?> markInventoryPurchased(int requestId,
      {String? note}) async {
    _error = null;
    try {
      final r = await _client.post<Map<String, dynamic>>(
        '/inventory/requests/$requestId/purchased',
        data: {'note': ?note},
      );
      final data = (r.data?['data'] as Map?)?.cast<String, dynamic>();
      return InventoryRequest.fromJson(data ?? {'id': requestId});
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Ask the "د. أليكس" AI assistant. The backend keeps conversation state, so
  /// we send a single [message] plus the [conversationId] returned from the
  /// first turn (null on the first message). Backend maintains history, tools
  /// and per-role permissions. Returns {'answer', 'conversation_id'}, or null
  /// on failure (with [error] set). Backend: POST /ai/assistant.
  Future<Map<String, String?>?> askAssistant({
    required String message,
    String? conversationId,
  }) async {
    try {
      final res = await _client.post<Map<String, dynamic>>(
        '/ai/assistant',
        data: {
          'message': message,
          if (conversationId != null) 'conversation_id': conversationId,
        },
      );
      // Response may be top-level or wrapped in `data`.
      final body = res.data ?? const {};
      final d = (body['data'] is Map)
          ? (body['data'] as Map).cast<String, dynamic>()
          : body;
      return {
        'answer': d['answer'] as String?,
        'conversation_id': (d['conversation_id'] ?? d['conversationId'])?.toString(),
      };
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Streamed assistant reply over Server-Sent Events. Sends
  /// `Accept: text/event-stream` to `POST /ai/assistant` and yields
  /// [AiStreamEvent]s (meta → delta* → done, or error). The caller appends each
  /// `delta.text` to the visible bubble for a true live-typing effect.
  Stream<AiStreamEvent> askAssistantStream({
    required String message,
    String? conversationId,
    Uint8List? imageBytes,
    String? imageFilename,
  }) async* {
    // When an image is attached, send multipart/form-data so the backend can
    // pass it to Claude as an image content block; otherwise plain JSON.
    final Object body;
    if (imageBytes != null) {
      body = FormData.fromMap({
        'message': message,
        if (conversationId != null) 'conversation_id': conversationId,
        'image': MultipartFile.fromBytes(imageBytes,
            filename: imageFilename ?? 'image.jpg'),
      });
    } else {
      body = {
        'message': message,
        if (conversationId != null) 'conversation_id': conversationId,
      };
    }
    final res = await _client.post<ResponseBody>(
      '/ai/assistant',
      data: body,
      options: Options(
        responseType: ResponseType.stream,
        // Long-lived stream: don't abort while the model is thinking.
        receiveTimeout: const Duration(minutes: 5),
        headers: {'Accept': 'text/event-stream'},
      ),
    );

    String? eventName;
    // utf8.decoder handles multi-byte chars split across chunks; LineSplitter
    // yields whole lines (and '' for the blank line that terminates an event).
    final lines = res.data!.stream
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lines) {
      if (line.isEmpty) {
        eventName = null;
        continue;
      }
      if (line.startsWith('event:')) {
        eventName = line.substring(6).trim();
        continue;
      }
      if (line.startsWith('data:')) {
        final payload = line.substring(5).trim();
        Map<String, dynamic> json = const {};
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) json = decoded;
        } catch (_) {
          // Non-JSON data line (e.g. legacy plain response) — ignore.
          continue;
        }
        final rawSug = json['suggestions'];
        yield AiStreamEvent(
          type: eventName ?? 'delta',
          text: json['text'] as String?,
          conversationId:
              (json['conversation_id'] ?? json['conversationId'])?.toString(),
          message: json['message'] as String?,
          suggestions: rawSug is List
              ? rawSug.map((e) => e.toString()).toList()
              : null,
        );
      }
    }
  }

  /// The authenticated user's own past assistant conversations, newest first.
  /// Backed by `GET /api/ai/conversations/mine`. Each item:
  /// `{id, title, preview, updated_at, message_count}`.
  Future<List<Map<String, dynamic>>> fetchMyConversations() async {
    try {
      final r =
          await _client.get<Map<String, dynamic>>('/ai/conversations/mine');
      final data = r.data?['data'] as List<dynamic>? ?? [];
      return data.map((e) => (e as Map).cast<String, dynamic>()).toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Messages of one past conversation (owned by the user), oldest first.
  /// Backed by `GET /api/ai/conversations/{id}`. Each item: `{role, content}`.
  Future<List<Map<String, String>>> fetchConversationMessages(
      String conversationId) async {
    try {
      final r = await _client.get<Map<String, dynamic>>(
          '/ai/conversations/$conversationId');
      final data = r.data?['data'] as List<dynamic>? ??
          r.data?['messages'] as List<dynamic>? ??
          [];
      return data.map((e) {
        final m = (e as Map).cast<String, dynamic>();
        return {
          'role': (m['role'] ?? 'assistant').toString(),
          'content': (m['content'] ?? '').toString(),
        };
      }).toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  // ==================== DAILY REPORTS ====================

  /// Employee (reception) submits a short end-of-day report. The server stamps
  /// the report date, author and clinic. Backed by `POST /api/reports/daily`.
  Future<bool> submitDailyReport(String content) async {
    _setLoading(true);
    _error = null;
    try {
      await _client.post('/reports/daily', data: {'content': content});
      _setLoading(false);
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// The authenticated employee's own daily reports (newest first) so they can
  /// see whether the admin has read each one. Backed by
  /// `GET /api/reports/daily/mine`.
  Future<List<DailyReport>> fetchMyDailyReports() async {
    try {
      final r = await _client.get<Map<String, dynamic>>('/reports/daily/mine');
      final data = r.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => DailyReport.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Admin: all employees' daily reports, newest first, each dated. Backed by
  /// `GET /api/reports/daily`.
  Future<List<DailyReport>> fetchDailyReports() async {
    try {
      final r = await _client.get<Map<String, dynamic>>('/reports/daily');
      final data = r.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => DailyReport.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Admin marks a daily report as read (proof of having seen it). The server
  /// stamps read_at/read_by and notifies the author. Backed by
  /// `POST /api/reports/daily/{id}/read`. Returns the read timestamp on success.
  /// Admin: permanently delete a daily report. Backed by
  /// `DELETE /api/reports/daily/{id}`.
  Future<bool> deleteDailyReport(int id) async {
    _error = null;
    try {
      await _client.delete('/reports/daily/$id');
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  Future<DateTime?> markDailyReportRead(int id) async {
    try {
      final r =
          await _client.post<Map<String, dynamic>>('/reports/daily/$id/read');
      final body = r.data ?? const {};
      final d = (body['data'] is Map)
          ? (body['data'] as Map).cast<String, dynamic>()
          : body;
      final readAt = d['read_at'] as String?;
      return readAt != null ? DateTime.parse(readAt) : DateTime.now();
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Summary of the authenticated employee's own leaves.
  /// Returns a map: `{pending: int, approved: int, rejected: int,
  /// approved_this_month: int}`. Empty map on failure (error set on service).
  Future<Map<String, int>> fetchMyLeavesSummary() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/employee/leaves',
      );
      final summary = response.data?['summary'] as Map<String, dynamic>? ?? {};
      return summary.map((k, v) => MapEntry(k, (v as num).toInt()));
    } on DioException catch (e) {
      _handleError(e);
      return {};
    }
  }

  /// Submit a leave request (employee self-service).
  /// Returns true on success.
  Future<bool> submitLeaveRequest({
    required int leaveTypeId,
    required String startDate,
    required String endDate,
    String? reason,
  }) async {
    _setLoading(true);
    _error = null;
    try {
      await _client.post(
        '/employee/leaves',
        data: {
          'leave_type_id': leaveTypeId,
          'start_date': startDate,
          'end_date': endDate,
          if (reason != null && reason.isNotEmpty) 'reason': reason,
        },
      );
      _setLoading(false);
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Submit a structured employee request (patient_transfer or loan).
  /// Backed by EmployeeNote on the server side with a typed header.
  Future<bool> submitEmployeeRequest({
    required String type,
    String? subject,
    required String details,
    double? amount,
    int? patientId,
    int? toSpecialistId,
  }) async {
    _setLoading(true);
    _error = null;
    try {
      await _client.post(
        '/employee/requests',
        data: {
          'type': type,
          if (subject != null && subject.isNotEmpty) 'subject': subject,
          'details': details,
          'amount': ?amount,
          if (patientId != null) 'patient_id': patientId,
          if (toSpecialistId != null) 'to_specialist_id': toSpecialistId,
        },
      );
      _setLoading(false);
      return true;
    } on DioException catch (e) {
      _handleError(e);
      return false;
    }
  }

  /// Fetch the authenticated employee's monthly attendance log.
  Future<Map<String, dynamic>> fetchMyAttendance({
    int? month,
    int? year,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/employee/attendance',
        queryParameters: {'month': ?month, 'year': ?year},
      );
      return response.data ?? {};
    } on DioException catch (e) {
      _handleError(e);
      return {};
    }
  }

  /// Today's attendance row for the authenticated employee.
  /// Returns null on failure (with [error] set on this service).
  Future<AttendanceToday?> fetchTodayAttendance() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/employee/attendance/today',
      );
      final raw = response.data?['data'] as Map<String, dynamic>?;
      if (raw == null) return null;
      return AttendanceToday.fromJson(raw);
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Record a check-in for "now". Returns the updated AttendanceToday on
  /// success, or null on failure ([error] is set).
  Future<AttendanceToday?> checkIn({String? location, String? notes}) async {
    _setLoading(true);
    _error = null;
    try {
      final response = await _client.post<Map<String, dynamic>>(
        '/employee/attendance/check-in',
        data: {
          if (location != null && location.isNotEmpty) 'location': location,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      );
      _setLoading(false);
      final raw = response.data?['data'] as Map<String, dynamic>?;
      if (raw == null) return null;
      return AttendanceToday(
        date: DateTime.parse(raw['date'] as String),
        checkInAt: raw['check_in_at'] != null
            ? DateTime.tryParse(raw['check_in_at'] as String)
            : null,
        checkOutAt: raw['check_out_at'] != null
            ? DateTime.tryParse(raw['check_out_at'] as String)
            : null,
      );
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Record a check-out for "now". Same return contract as [checkIn].
  Future<AttendanceToday?> checkOut({String? location, String? notes}) async {
    _setLoading(true);
    _error = null;
    try {
      final response = await _client.post<Map<String, dynamic>>(
        '/employee/attendance/check-out',
        data: {
          if (location != null && location.isNotEmpty) 'location': location,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      );
      _setLoading(false);
      final raw = response.data?['data'] as Map<String, dynamic>?;
      if (raw == null) return null;
      return AttendanceToday(
        date: DateTime.parse(raw['date'] as String),
        checkInAt: raw['check_in_at'] != null
            ? DateTime.tryParse(raw['check_in_at'] as String)
            : null,
        checkOutAt: raw['check_out_at'] != null
            ? DateTime.tryParse(raw['check_out_at'] as String)
            : null,
      );
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Fetch the authenticated specialist's appointments
  Future<Map<String, dynamic>> fetchMyAppointments({
    String? date,
    String? startDate,
    String? endDate,
    String? scope,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/appointments/my',
        queryParameters: {
          'date': ?date,
          'start_date': ?startDate,
          'end_date': ?endDate,
          'scope': ?scope,
        },
      );
      return response.data ?? {};
    } on DioException catch (e) {
      _handleError(e);
      return {};
    }
  }

  /// Fetch a single appointment's details for the specialist.
  Future<Map<String, dynamic>?> fetchAppointment(int id) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/appointments/$id',
      );
      return response.data?['data'] as Map<String, dynamic>?;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Whether the specialist has acknowledged today's schedule.
  /// Returns the acknowledgement time, or null if not yet acknowledged.
  /// Backed by `GET /api/appointments/acknowledge-today`.
  Future<DateTime?> fetchTodayAcknowledgement() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/appointments/acknowledge-today',
      );
      final at = response.data?['data']?['acknowledged_at'] as String?;
      return at != null ? DateTime.tryParse(at) : null;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Records the specialist's acknowledgement of today's schedule.
  /// Returns the acknowledgement time on success, or null on failure.
  /// Backed by `POST /api/appointments/acknowledge-today`.
  Future<DateTime?> acknowledgeTodaySchedule() async {
    _setLoading(true);
    _error = null;
    try {
      final response = await _client.post<Map<String, dynamic>>(
        '/appointments/acknowledge-today',
      );
      _setLoading(false);
      final at = response.data?['data']?['acknowledged_at'] as String?;
      return at != null ? DateTime.tryParse(at) : DateTime.now();
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Admin view: each specialist's status for acknowledging today's schedule.
  /// Backed by `GET /api/hr/schedule-acknowledgements`.
  Future<List<ScheduleAcknowledgement>> fetchScheduleAcknowledgements() async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/hr/schedule-acknowledgements',
      );
      final data = response.data?['data'] as List<dynamic>? ?? [];
      return data
          .map(
            (e) => ScheduleAcknowledgement.fromJson(e as Map<String, dynamic>),
          )
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Fetch the full session log for a patient's treatment plan, given any one
  /// appointment in that plan. Backed by `GET /api/appointments/{id}/sessions`.
  /// Each entry is an [Appointment] (session) with its own date/status.
  Future<List<Appointment>> fetchTreatmentSessions(int appointmentId) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/appointments/$appointmentId/sessions',
      );
      final data = response.data?['data'] as List<dynamic>? ?? [];
      return data
          .map((e) => Appointment.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      _handleError(e);
      return [];
    }
  }

  /// Finalize an appointment from the specialist's mobile app.
  ///
  /// [action] must be 'complete' or 'no_show'. [notes] is required by the
  /// backend (min 3 chars) — the UI must enforce non-empty before calling.
  /// Returns the updated appointment payload, or null on failure (the error
  /// is set on the service and notifies listeners).
  Future<Map<String, dynamic>?> updateAppointmentStatus({
    required int appointmentId,
    required String action,
    required String notes,
  }) async {
    _setLoading(true);
    _error = null;

    try {
      final response = await _client.post<Map<String, dynamic>>(
        '/appointments/$appointmentId/status',
        data: {'action': action, 'notes': notes},
      );
      _setLoading(false);
      return response.data?['data'] as Map<String, dynamic>?;
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Room availability for a session's time slot.
  /// Backed by `GET /api/appointments/{id}/room-options`.
  Future<RoomOptions?> fetchRoomOptions(int appointmentId) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/appointments/$appointmentId/room-options',
      );
      final data = response.data?['data'] as Map<String, dynamic>?;
      return data != null ? RoomOptions.fromJson(data) : const RoomOptions();
    } on DioException catch (e) {
      _handleError(e);
      return null;
    }
  }

  /// Assign (or clear, when [room] is null) the treatment room for a session.
  /// Backed by `POST /api/appointments/{id}/room`. A 409 means another
  /// specialist already holds that room this hour — surfaced as [conflict].
  Future<RoomAssignResult> assignRoom(int appointmentId, int? room) async {
    try {
      final response = await _client.post<Map<String, dynamic>>(
        '/appointments/$appointmentId/room',
        data: {'room_number': room},
      );
      final data = response.data?['data'] as Map<String, dynamic>?;
      return RoomAssignResult(
        success: true,
        roomNumber: (data?['room_number'] as num?)?.toInt(),
      );
    } on DioException catch (e) {
      final apiError = e.error;
      final code = apiError is ApiException ? apiError.statusCode : null;
      return RoomAssignResult(
        success: false,
        conflict: code == 409,
        error: apiError is ApiException ? apiError.message : null,
      );
    }
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void _handleError(DioException e) {
    final apiError = e.error;
    if (apiError is ApiException) {
      _error = apiError.message;
    } else {
      _error = 'An error occurred';
    }
    _isLoading = false;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
