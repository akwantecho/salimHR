import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/components/line_icons.dart';
import '../../design_system/ds_provider.dart';
import '../../design_system/primitives/ds_button.dart';
import '../../design_system/primitives/ds_card.dart';
import '../../design_system/primitives/ds_text.dart';
import '../../models/expense.dart';
import '../../services/api_provider.dart';
import '../../utils/currency.dart';
import '../i18n.dart';
import '../ui/blocks.dart';
import '../widgets/confirm_dialog.dart';
import 'manager_screens.dart' show AdminExpenseScreen;

// «فواتير المصروفات» — the admin's month-by-month list of recorded expenses
// with their invoices. Edit and post need finance.purchases_expenses.manage;
// permanent delete is Admin only — the server says which via can_edit /
// can_delete on each expense.

String _money(num v) => v.toStringAsFixed(3);

String _amount(BuildContext context, num v) =>
    tr(context, ar: '${_money(v)} $omrSign', en: '$omrSign ${_money(v)}');

String _monthKey(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';

const _arMonths = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];
const _enMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

Color _stateColor(String state) {
  switch (state) {
    case 'posted':
      return const Color(0xFF10B981);
    case 'reversed':
      return const Color(0xFF94A3B8);
    default:
      return const Color(0xFFF59E0B);
  }
}

String _stateFallback(BuildContext context, String state) {
  String t(String ar, String en) => tr(context, ar: ar, en: en);
  switch (state) {
    case 'posted':
      return t('مرحّل', 'Posted');
    case 'reversed':
      return t('معكوس', 'Reversed');
    default:
      return t('مسودة', 'Draft');
  }
}

// ==================== MONTH LIST ====================

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int? _categoryId;
  ExpenseMonth? _data;
  bool _loading = true;
  bool _printing = false;
  String? _error;
  String? _notice;

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return _month.year == now.year && _month.month == now.month;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final hr = context.hrService;
    setState(() => _loading = true);
    final data =
        await hr.fetchExpenses(month: _monthKey(_month), categoryId: _categoryId);
    if (!mounted) return;
    setState(() {
      _data = data;
      _error = data == null ? hr.error : null;
      _loading = false;
    });
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _categoryId = null;
      _notice = null;
    });
    _load();
  }

  Future<void> _open(ExpenseEntry e) async {
    final message = await Navigator.of(context).push<String>(
      PageRouteBuilder(pageBuilder: (_, _, _) => ExpenseDetailScreen(expenseId: e.id)),
    );
    if (!mounted) return;
    if (message != null) setState(() => _notice = message);
    _load();
  }

  Future<void> _add() async {
    await Navigator.of(context).push(
      PageRouteBuilder(pageBuilder: (_, _, _) => const AdminExpenseScreen()),
    );
    if (mounted) _load();
  }

  Future<void> _print() async {
    final hr = context.hrService;
    setState(() => _printing = true);
    final url = await hr.fetchExpensesReportLink(_monthKey(_month));
    if (!mounted) return;
    setState(() {
      _printing = false;
      _error = url == null ? hr.error : null;
    });
    if (url != null) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final isAr = t('ar', 'en') == 'ar';
    final monthName =
        '${(isAr ? _arMonths : _enMonths)[_month.month - 1]} ${_month.year}';
    final data = _data;

    return _Page(
      title: t('فواتير المصروفات', 'Expense Invoices'),
      action: _IconTap(icon: LineIconType.plus, onTap: _add),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Month switcher (no future months).
          DSCard(
            padding: EdgeInsetsDirectional.all(ds.spacing.sm),
            child: Row(
              children: [
                _IconTap(icon: LineIconType.arrowBack, onTap: () => _shiftMonth(-1)),
                Expanded(
                  child: Center(child: DSText(monthName, role: DSTextRole.title)),
                ),
                Opacity(
                  opacity: _isCurrentMonth ? 0.3 : 1,
                  child: Transform.flip(
                    flipX: true,
                    child: _IconTap(
                      icon: LineIconType.arrowBack,
                      onTap: _isCurrentMonth ? null : () => _shiftMonth(1),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: ds.spacing.sm),
          if (data != null) ...[
            Row(
              children: [
                Expanded(
                  child: _Stat(
                    title: t('إجمالي الشهر', 'Month total'),
                    value: _amount(context, data.total),
                    color: const Color(0xFFEF4444),
                  ),
                ),
                SizedBox(width: ds.spacing.sm),
                Expanded(
                  child: _Stat(
                    title: t('عدد الفواتير', 'Invoices'),
                    value: '${data.count}',
                    color: const Color(0xFF6366F1),
                  ),
                ),
              ],
            ),
            if (data.byCategory.isNotEmpty) ...[
              SizedBox(height: ds.spacing.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _Chip(
                      label: t('الكل', 'All'),
                      selected: _categoryId == null,
                      onTap: () {
                        setState(() => _categoryId = null);
                        _load();
                      },
                    ),
                    for (final c in data.byCategory)
                      if (c.id != null) ...[
                        SizedBox(width: ds.spacing.xs),
                        _Chip(
                          label: '${c.name} · ${_money(c.total)}',
                          selected: _categoryId == c.id,
                          onTap: () {
                            setState(() => _categoryId = c.id);
                            _load();
                          },
                        ),
                      ],
                  ],
                ),
              ),
            ],
          ],
          if (_notice != null) ...[
            SizedBox(height: ds.spacing.sm),
            DSText(_notice!,
                role: DSTextRole.caption, color: const Color(0xFF10B981)),
          ],
          if (_error != null) ...[
            SizedBox(height: ds.spacing.sm),
            _ErrorText(_error!),
          ],
          SizedBox(height: ds.spacing.sm),
          Expanded(
            child: _loading
                ? const ShimmerLoading()
                : (data?.expenses.isEmpty ?? true)
                    ? Center(
                        child: DSText(
                          t('لا توجد مصروفات في هذا الشهر',
                              'No expenses this month'),
                          role: DSTextRole.body,
                          color: ds.colors.textSecondary,
                        ),
                      )
                    : ListView.separated(
                        itemCount: data!.expenses.length,
                        separatorBuilder: (_, _) =>
                            SizedBox(height: ds.spacing.sm),
                        itemBuilder: (context, i) => _ExpenseTile(
                          expense: data.expenses[i],
                          onTap: () => _open(data.expenses[i]),
                        ),
                      ),
          ),
          SizedBox(height: ds.spacing.sm),
          DSButton(
            label: _printing
                ? t('جارٍ التجهيز...', 'Preparing...')
                : t('طباعة تقرير الشهر', 'Print month report'),
            variant: DSButtonVariant.ghost,
            expanded: true,
            onPressed: _printing ? null : _print,
          ),
        ],
      ),
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  final ExpenseEntry expense;
  final VoidCallback onTap;

  const _ExpenseTile({required this.expense, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final e = expense;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: DSCard(
        padding: EdgeInsetsDirectional.all(ds.spacing.md),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DSText(e.title, role: DSTextRole.title, maxLines: 1),
                  SizedBox(height: ds.spacing.xs / 2),
                  DSText(
                    [e.expenseDate, ?e.categoryName, ?e.number].join(' · '),
                    role: DSTextRole.caption,
                    color: ds.colors.textMuted,
                  ),
                ],
              ),
            ),
            SizedBox(width: ds.spacing.sm),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                DSText(_amount(context, e.totalAmount), role: DSTextRole.title),
                SizedBox(height: ds.spacing.xs / 2),
                _Pill(
                  label: e.postingStateLabel ?? _stateFallback(context, e.postingState),
                  color: _stateColor(e.postingState),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== DETAIL ====================

/// One expense with its invoice and the admin actions. Pops a message
/// string after a change (deleted / posted / edited).
class ExpenseDetailScreen extends StatefulWidget {
  final int expenseId;

  const ExpenseDetailScreen({super.key, required this.expenseId});

  @override
  State<ExpenseDetailScreen> createState() => _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends State<ExpenseDetailScreen> {
  ExpenseEntry? _expense;
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final hr = context.hrService;
    final e = await hr.fetchExpense(widget.expenseId);
    if (!mounted) return;
    setState(() {
      _expense = e ?? _expense;
      _error = e == null ? hr.error : null;
      _loading = false;
    });
  }

  void _back() => Navigator.of(context).pop(
        _changed ? tr(context, ar: 'تم الحفظ', en: 'Saved') : null,
      );

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => AdminExpenseScreen(expense: _expense),
      ),
    );
    if (saved == true && mounted) {
      _changed = true;
      _load();
    }
  }

  Future<void> _post() async {
    final hr = context.hrService;
    setState(() => _busy = true);
    final ok = await hr.postExpense(widget.expenseId);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = ok ? null : hr.error;
    });
    if (ok) {
      _changed = true;
      _load();
    }
  }

  Future<void> _delete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: tr(context, ar: 'حذف المصروف', en: 'Delete expense'),
      message: tr(context,
          ar: 'حذف نهائي — للمصروفات اللي ما صارت أصلاً (تجربة أو تكرار). يحذف القيد المحاسبي كمان. متأكد؟',
          en: 'Permanent — for spending that never happened (a test or a duplicate). Its journal entry goes too. Sure?'),
      confirmLabel: tr(context, ar: 'حذف', en: 'Delete'),
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    final hr = context.hrService;
    setState(() => _busy = true);
    final ok = await hr.deleteExpense(widget.expenseId);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context)
          .pop(tr(context, ar: 'تم حذف المصروف', en: 'Expense deleted'));
      return;
    }
    setState(() {
      _busy = false;
      _error = hr.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final e = _expense;

    return _Page(
      title: e?.number ?? t('المصروف', 'Expense'),
      onBack: _back,
      child: _loading
          ? const ShimmerLoading()
          : e == null
              ? Center(child: _ErrorText(_error ?? t('تعذّر التحميل', 'Could not load')))
              : ListView(
                  children: [
                    Row(
                      children: [
                        _Pill(
                          label: e.postingStateLabel ??
                              _stateFallback(context, e.postingState),
                          color: _stateColor(e.postingState),
                        ),
                        const Spacer(),
                        DSText(e.expenseDate,
                            role: DSTextRole.caption,
                            color: ds.colors.textMuted),
                      ],
                    ),
                    SizedBox(height: ds.spacing.md),
                    DSCard(
                      padding: EdgeInsetsDirectional.all(ds.spacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (e.categoryName != null)
                            _Info(t('التصنيف', 'Category'), e.categoryName!),
                          if (e.vendorName != null)
                            _Info(t('المستفيد', 'Beneficiary'), e.vendorName!),
                          if ((e.paymentMethodLabel ?? e.paymentMethod) != null)
                            _Info(t('طريقة الدفع', 'Payment'),
                                e.paymentMethodLabel ?? e.paymentMethod!),
                          if (e.createdBy != null)
                            _Info(t('سجّله', 'Recorded by'), e.createdBy!),
                          _Info(t('قبل الضريبة', 'Before VAT'),
                              _amount(context, e.amountBeforeVat)),
                          _Info(t('الضريبة', 'VAT'), _amount(context, e.vatAmount)),
                          _Info(t('الإجمالي', 'Total'),
                              _amount(context, e.totalAmount)),
                          if (e.description != null) ...[
                            SizedBox(height: ds.spacing.xs),
                            DSText(e.description!,
                                role: DSTextRole.body,
                                color: ds.colors.textSecondary),
                          ],
                        ],
                      ),
                    ),
                    if (_error != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      _ErrorText(_error!),
                    ],
                    SizedBox(height: ds.spacing.md),
                    if (e.receiptUrl != null) ...[
                      DSButton(
                        label: t('عرض الفاتورة', 'View invoice'),
                        variant: DSButtonVariant.ghost,
                        expanded: true,
                        onPressed: () => launchUrl(Uri.parse(e.receiptUrl!),
                            mode: LaunchMode.externalApplication),
                      ),
                      SizedBox(height: ds.spacing.sm),
                    ],
                    if (e.canEdit && e.isDraft) ...[
                      DSButton(
                        label: t('ترحيل', 'Post'),
                        expanded: true,
                        onPressed: _busy ? null : _post,
                      ),
                      SizedBox(height: ds.spacing.sm),
                    ],
                    if (e.canEdit) ...[
                      DSButton(
                        label: t('تعديل', 'Edit'),
                        variant: DSButtonVariant.ghost,
                        expanded: true,
                        onPressed: _busy ? null : _edit,
                      ),
                      SizedBox(height: ds.spacing.sm),
                    ],
                    if (e.canDelete)
                      GestureDetector(
                        onTap: _busy ? null : _delete,
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          padding: EdgeInsetsDirectional.all(ds.spacing.sm),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(ds.radii.medium),
                            border: Border.all(
                                color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                          ),
                          child: Center(
                            child: DSText(t('حذف المصروف', 'Delete expense'),
                                role: DSTextRole.label,
                                color: const Color(0xFFEF4444)),
                          ),
                        ),
                      ),
                    SizedBox(height: ds.spacing.xl),
                  ],
                ),
    );
  }
}

// ==================== shared bits ====================

class _Page extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? action;
  final VoidCallback? onBack;

  const _Page({required this.title, required this.child, this.action, this.onBack});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Container(
      color: ds.colors.background,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsetsDirectional.all(ds.spacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: onBack ?? () => Navigator.of(context).pop(),
                    child: DSLineIcon(
                      type: LineIconType.arrowBack,
                      color: ds.colors.primary,
                      size: ds.spacing.lg,
                    ),
                  ),
                  SizedBox(width: ds.spacing.md),
                  Expanded(child: DSText(title, role: DSTextRole.headline)),
                  ?action,
                ],
              ),
              SizedBox(height: ds.spacing.md),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String title;
  final String value;
  final Color color;

  const _Stat({required this.title, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Container(
      padding: EdgeInsetsDirectional.all(ds.spacing.sm),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(ds.radii.large),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DSText(title, role: DSTextRole.caption, color: ds.colors.textSecondary),
          SizedBox(height: ds.spacing.xs),
          DSText(value, role: DSTextRole.title, color: color, maxLines: 1),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  final String label;
  final String value;

  const _Info(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: ds.spacing.xs / 2),
      child: Row(
        children: [
          Expanded(
            child: DSText(label,
                role: DSTextRole.body, color: ds.colors.textSecondary),
          ),
          DSText(value, role: DSTextRole.body),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Chip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(
            horizontal: ds.spacing.md, vertical: ds.spacing.xs),
        decoration: BoxDecoration(
          color: selected ? ds.colors.primary : ds.colors.surfaceAlt,
          borderRadius: BorderRadius.circular(ds.radii.pill),
          border: Border.all(color: ds.colors.border),
        ),
        child: DSText(label,
            role: DSTextRole.caption,
            color: selected ? const Color(0xFFFFFFFF) : ds.colors.textPrimary),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;

  const _Pill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
          horizontal: ds.spacing.xs, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(ds.radii.small),
      ),
      child: DSText(label, role: DSTextRole.caption, color: color),
    );
  }
}

class _IconTap extends StatelessWidget {
  final LineIconType icon;
  final VoidCallback? onTap;

  const _IconTap({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsetsDirectional.all(ds.spacing.xs),
        child: DSLineIcon(type: icon, color: ds.colors.primary, size: ds.spacing.md),
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  final String text;

  const _ErrorText(this.text);

  @override
  Widget build(BuildContext context) =>
      DSText(text, role: DSTextRole.caption, color: const Color(0xFFEF4444));
}
