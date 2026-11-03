/// A recorded expense (with its supplier invoice/receipt), as listed in the
/// admin's «فواتير المصروفات». Backed by `/api/admin/expenses`.
library;

num _num(dynamic v) => v is num ? v : (num.tryParse('${v ?? ''}') ?? 0);

String? _str(dynamic v) =>
    (v == null || v.toString().trim().isEmpty) ? null : v.toString();

class ExpenseEntry {
  final int id;
  final String? number;
  final String expenseDate; // YYYY-MM-DD
  final int? categoryId;
  final String? categoryName;
  final String? vendorName;
  final String? description;
  final num amountBeforeVat;
  final num vatAmount;
  final num totalAmount;
  final String? paymentMethod; // cash | bank | card
  final String? paymentMethodLabel;
  final String postingState; // draft | posted | reversed
  final String? postingStateLabel;
  final String? receiptUrl;
  final String? createdBy;
  final bool canEdit;
  final bool canDelete;

  const ExpenseEntry({
    required this.id,
    this.number,
    required this.expenseDate,
    this.categoryId,
    this.categoryName,
    this.vendorName,
    this.description,
    required this.amountBeforeVat,
    required this.vatAmount,
    required this.totalAmount,
    this.paymentMethod,
    this.paymentMethodLabel,
    required this.postingState,
    this.postingStateLabel,
    this.receiptUrl,
    this.createdBy,
    this.canEdit = false,
    this.canDelete = false,
  });

  factory ExpenseEntry.fromJson(Map<String, dynamic> json) {
    final category = json['category'] as Map?;
    return ExpenseEntry(
      id: _num(json['id']).toInt(),
      number: _str(json['number']),
      expenseDate: _str(json['expense_date']) ?? '',
      categoryId: (category?['id'] as num?)?.toInt(),
      categoryName: _str(category?['name']),
      vendorName: _str(json['vendor_name']),
      description: _str(json['description']),
      amountBeforeVat: _num(json['amount_before_vat']),
      vatAmount: _num(json['vat_amount']),
      totalAmount: _num(json['total_amount']),
      paymentMethod: _str(json['payment_method']),
      paymentMethodLabel: _str(json['payment_method_label']),
      postingState: _str(json['posting_state']) ?? 'draft',
      postingStateLabel: _str(json['posting_state_label']),
      receiptUrl: _str(json['receipt_url']),
      createdBy: _str(json['created_by']),
      canEdit: json['can_edit'] == true,
      canDelete: json['can_delete'] == true,
    );
  }

  bool get isDraft => postingState == 'draft';

  /// Title line: the vendor, else the description, else the category.
  String get title => vendorName ?? description ?? categoryName ?? '#$id';
}

class ExpenseCategoryTotal {
  final int? id;
  final String name;
  final num total;

  const ExpenseCategoryTotal({this.id, required this.name, required this.total});

  factory ExpenseCategoryTotal.fromJson(Map<String, dynamic> json) =>
      ExpenseCategoryTotal(
        id: (json['id'] as num?)?.toInt(),
        name: _str(json['name']) ?? '-',
        total: _num(json['total']),
      );
}

/// One month's expenses plus its totals.
class ExpenseMonth {
  final List<ExpenseEntry> expenses;
  final int count;
  final num total;
  final num vat;
  final List<ExpenseCategoryTotal> byCategory;

  const ExpenseMonth({
    this.expenses = const [],
    this.count = 0,
    this.total = 0,
    this.vat = 0,
    this.byCategory = const [],
  });

  factory ExpenseMonth.fromJson(Map<String, dynamic> json) {
    final expenses = (json['data'] as List? ?? [])
        .whereType<Map>()
        .map((e) => ExpenseEntry.fromJson(e.cast<String, dynamic>()))
        .toList();
    final summary = (json['summary'] as Map?)?.cast<String, dynamic>() ?? {};
    return ExpenseMonth(
      expenses: expenses,
      count: (summary['count'] as num?)?.toInt() ?? expenses.length,
      total: summary.containsKey('total')
          ? _num(summary['total'])
          : expenses.fold<num>(0, (s, e) => s + e.totalAmount),
      vat: _num(summary['vat']),
      byCategory: (summary['by_category'] as List? ?? [])
          .whereType<Map>()
          .map((e) => ExpenseCategoryTotal.fromJson(e.cast<String, dynamic>()))
          .toList(),
    );
  }
}
