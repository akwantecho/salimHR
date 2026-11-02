import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/components/line_icons.dart';
import '../../design_system/ds_provider.dart';
import '../../design_system/primitives/ds_button.dart';
import '../../design_system/primitives/ds_card.dart';
import '../../design_system/primitives/ds_text.dart';
import '../../models/shop.dart';
import '../../services/api_provider.dart';
import '../../utils/numeric.dart';
import '../i18n.dart';
import '../ui/blocks.dart';

// Products shop (braces & supports). The shop-only «موظف مبيعات» account
// gets these as its tabs (home / invoices / products); admins open the same
// screens from [ShopHubScreen]. Sales staff can issue invoices and take
// payments only — voiding and catalogue/stock edits stay on the web.

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

num? _parseNum(String s) => num.tryParse(normalizeNumeric(s));

String _qty(num v) => v % 1 == 0 ? '${v.toInt()}' : '$v';

Color _statusColor(String status) {
  switch (status) {
    case 'paid':
      return const Color(0xFF10B981);
    case 'partial':
      return const Color(0xFFF59E0B);
    case 'void':
      return const Color(0xFF94A3B8);
    default:
      return const Color(0xFFEF4444);
  }
}

String _statusFallback(BuildContext context, String status) {
  String t(String ar, String en) => tr(context, ar: ar, en: en);
  switch (status) {
    case 'paid':
      return t('مدفوعة', 'Paid');
    case 'partial':
      return t('مدفوعة جزئياً', 'Partly paid');
    case 'void':
      return t('ملغاة', 'Void');
    default:
      return t('غير مدفوعة', 'Unpaid');
  }
}

Future<ShopSale?> _openNewSale(BuildContext context) =>
    Navigator.of(context).push<ShopSale>(
      PageRouteBuilder(pageBuilder: (_, _, _) => const ShopNewSaleScreen()),
    );

Future<void> _openSale(BuildContext context, int id) =>
    Navigator.of(context).push(
      PageRouteBuilder(pageBuilder: (_, _, _) => ShopSaleDetailScreen(saleId: id)),
    );

// ==================== ADMIN HUB ====================

/// Admin entry to the shop: the same three screens behind a segmented
/// header, as a pushed page with a back button.
class ShopHubScreen extends StatefulWidget {
  const ShopHubScreen({super.key});

  @override
  State<ShopHubScreen> createState() => _ShopHubScreenState();
}

class _ShopHubScreenState extends State<ShopHubScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final tabs = [
      t('الرئيسية', 'Home'),
      t('الفواتير', 'Invoices'),
      t('المنتجات', 'Products'),
    ];
    return _ShopPage(
      title: t('قسم المنتجات', 'Products Shop'),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < tabs.length; i++) ...[
                if (i > 0) SizedBox(width: ds.spacing.xs),
                Expanded(
                  child: _Chip(
                    label: tabs[i],
                    selected: _tab == i,
                    onTap: () => setState(() => _tab = i),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: ds.spacing.md),
          Expanded(
            child: switch (_tab) {
              0 => const ShopHomeScreen(),
              1 => const ShopSalesScreen(),
              _ => const ShopProductsScreen(),
            },
          ),
        ],
      ),
    );
  }
}

// ==================== HOME ====================

class ShopHomeScreen extends StatefulWidget {
  const ShopHomeScreen({super.key});

  @override
  State<ShopHomeScreen> createState() => _ShopHomeScreenState();
}

class _ShopHomeScreenState extends State<ShopHomeScreen> {
  bool _loading = true;
  ShopSummary _summary = const ShopSummary();
  List<ShopSale> _recent = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final shop = context.shopService;
    final summary = await shop.fetchSummary();
    final (sales, _) = await shop.fetchSales();
    if (!mounted) return;
    setState(() {
      _summary = summary ?? const ShopSummary();
      _recent = sales.take(8).toList();
      _error = shop.error;
      _loading = false;
    });
  }

  Future<void> _newSale() async {
    final sale = await _openNewSale(context);
    if (!mounted) return;
    _load();
    if (sale != null) await _openSale(context, sale.id);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    if (_loading) return const ShimmerLoading();

    return ListView(
      children: [
        Row(
          children: [
            Expanded(
              child: _StatCard(
                title: t('مبيعات اليوم', "Today's sales"),
                value: '${formatShopMoney(_summary.todayTotal)} ${_summary.currency}',
                color: const Color(0xFF10B981),
              ),
            ),
            SizedBox(width: ds.spacing.sm),
            Expanded(
              child: _StatCard(
                title: t('فواتير اليوم', "Today's invoices"),
                value: '${_summary.todayCount}',
                color: const Color(0xFF6366F1),
              ),
            ),
            SizedBox(width: ds.spacing.sm),
            Expanded(
              child: _StatCard(
                title: t('غير مسددة', 'Unpaid'),
                value: '${_summary.unpaidCount}',
                color: const Color(0xFFEF4444),
              ),
            ),
          ],
        ),
        SizedBox(height: ds.spacing.md),
        DSButton(
          label: t('فاتورة جديدة', 'New invoice'),
          leading: DSLineIcon(
            type: LineIconType.plus,
            color: const Color(0xFFFFFFFF),
            size: ds.spacing.md,
          ),
          onPressed: _newSale,
          expanded: true,
          size: DSButtonSize.large,
        ),
        if (_error != null) ...[
          SizedBox(height: ds.spacing.sm),
          _ErrorText(_error!),
        ],
        SizedBox(height: ds.spacing.lg),
        SectionHeader(
          title: t('آخر الفواتير', 'Latest invoices'),
          actionLabel: t('تحديث', 'Refresh'),
          onAction: _load,
        ),
        if (_recent.isEmpty)
          Padding(
            padding: EdgeInsetsDirectional.all(ds.spacing.lg),
            child: Center(
              child: DSText(t('لا توجد فواتير بعد', 'No invoices yet'),
                  role: DSTextRole.body, color: ds.colors.textSecondary),
            ),
          ),
        for (final s in _recent) ...[
          _SaleTile(sale: s, onTap: () async {
            await _openSale(context, s.id);
            if (mounted) _load();
          }),
          SizedBox(height: ds.spacing.sm),
        ],
      ],
    );
  }
}

// ==================== INVOICES ====================

class ShopSalesScreen extends StatefulWidget {
  const ShopSalesScreen({super.key});

  @override
  State<ShopSalesScreen> createState() => _ShopSalesScreenState();
}

class _ShopSalesScreenState extends State<ShopSalesScreen> {
  final _search = TextEditingController();
  String? _status;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  List<ShopSale> _sales = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final shop = context.shopService;
    final page = more ? _page + 1 : 1;
    setState(() => more ? _loadingMore = true : _loading = true);
    final (sales, hasMore) = await shop.fetchSales(
      status: _status,
      query: _search.text,
      page: page,
    );
    if (!mounted) return;
    setState(() {
      _sales = more ? [..._sales, ...sales] : sales;
      _page = page;
      _hasMore = hasMore;
      _error = shop.error;
      _loading = false;
      _loadingMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final filters = <(String?, String)>[
      (null, t('الكل', 'All')),
      ('unpaid', t('غير مدفوعة', 'Unpaid')),
      ('partial', t('جزئياً', 'Partial')),
      ('paid', t('مدفوعة', 'Paid')),
      ('void', t('ملغاة', 'Void')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ShopInput(
          controller: _search,
          hint: t('بحث بالاسم أو الهاتف أو الرقم', 'Search name, phone or number'),
          onSubmitted: (_) => _load(),
        ),
        SizedBox(height: ds.spacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (key, label) in filters) ...[
                _Chip(
                  label: label,
                  selected: _status == key,
                  onTap: () {
                    setState(() => _status = key);
                    _load();
                  },
                ),
                SizedBox(width: ds.spacing.xs),
              ],
            ],
          ),
        ),
        if (_error != null) ...[
          SizedBox(height: ds.spacing.sm),
          _ErrorText(_error!),
        ],
        SizedBox(height: ds.spacing.sm),
        Expanded(
          child: _loading
              ? const ShimmerLoading()
              : _sales.isEmpty
                  ? Center(
                      child: DSText(t('لا توجد فواتير', 'No invoices'),
                          role: DSTextRole.body,
                          color: ds.colors.textSecondary),
                    )
                  : ListView.separated(
                      itemCount: _sales.length + (_hasMore ? 1 : 0),
                      separatorBuilder: (_, _) =>
                          SizedBox(height: ds.spacing.sm),
                      itemBuilder: (context, i) {
                        if (i == _sales.length) {
                          return DSButton(
                            label: _loadingMore
                                ? t('جارٍ التحميل...', 'Loading...')
                                : t('عرض المزيد', 'Load more'),
                            variant: DSButtonVariant.ghost,
                            onPressed:
                                _loadingMore ? null : () => _load(more: true),
                          );
                        }
                        final s = _sales[i];
                        return _SaleTile(
                          sale: s,
                          onTap: () async {
                            await _openSale(context, s.id);
                            if (mounted) _load();
                          },
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

// ==================== PRODUCTS ====================

/// Read-only catalogue. With [onPick] it doubles as the product picker for a
/// new invoice line.
class ShopProductsScreen extends StatefulWidget {
  final ValueChanged<ShopProduct>? onPick;

  const ShopProductsScreen({super.key, this.onPick});

  @override
  State<ShopProductsScreen> createState() => _ShopProductsScreenState();
}

class _ShopProductsScreenState extends State<ShopProductsScreen> {
  final _search = TextEditingController();
  bool _loading = true;
  List<ShopProduct> _products = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final shop = context.shopService;
    setState(() => _loading = true);
    final products = await shop.fetchProducts(query: _search.text);
    if (!mounted) return;
    setState(() {
      _products = products;
      _error = shop.error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ShopInput(
          controller: _search,
          hint: t('بحث عن منتج', 'Search products'),
          onSubmitted: (_) => _load(),
        ),
        if (_error != null) ...[
          SizedBox(height: ds.spacing.sm),
          _ErrorText(_error!),
        ],
        SizedBox(height: ds.spacing.sm),
        Expanded(
          child: _loading
              ? const ShimmerLoading()
              : _products.isEmpty
                  ? Center(
                      child: DSText(t('لا توجد منتجات', 'No products'),
                          role: DSTextRole.body,
                          color: ds.colors.textSecondary),
                    )
                  : ListView.separated(
                      itemCount: _products.length,
                      separatorBuilder: (_, _) =>
                          SizedBox(height: ds.spacing.sm),
                      itemBuilder: (context, i) => _ProductTile(
                        product: _products[i],
                        onTap: widget.onPick == null
                            ? null
                            : () => widget.onPick!(_products[i]),
                      ),
                    ),
        ),
      ],
    );
  }
}

class _ProductTile extends StatelessWidget {
  final ShopProduct product;
  final VoidCallback? onTap;

  const _ProductTile({required this.product, this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final p = product;
    final out = p.stock <= 0;
    final stockColor = out
        ? const Color(0xFFEF4444)
        : p.lowStock
            ? const Color(0xFFF59E0B)
            : const Color(0xFF10B981);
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
                  DSText(p.label, role: DSTextRole.title),
                  if (p.category != null) ...[
                    SizedBox(height: ds.spacing.xs / 2),
                    DSText(p.category!,
                        role: DSTextRole.caption, color: ds.colors.textMuted),
                  ],
                ],
              ),
            ),
            SizedBox(width: ds.spacing.sm),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                DSText(formatShopMoney(p.price),
                    role: DSTextRole.title, color: ds.colors.primary),
                SizedBox(height: ds.spacing.xs / 2),
                DSText(
                  out
                      ? t('نفد', 'Out of stock')
                      : t('المتوفر ${_qty(p.stock)}', 'In stock ${_qty(p.stock)}'),
                  role: DSTextRole.caption,
                  color: stockColor,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== INVOICE DETAILS ====================

class ShopSaleDetailScreen extends StatefulWidget {
  final int saleId;

  const ShopSaleDetailScreen({super.key, required this.saleId});

  @override
  State<ShopSaleDetailScreen> createState() => _ShopSaleDetailScreenState();
}

class _ShopSaleDetailScreenState extends State<ShopSaleDetailScreen> {
  ShopSale? _sale;
  bool _loading = true;
  bool _printing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final shop = context.shopService;
    final sale = await shop.fetchSale(widget.saleId);
    if (!mounted) return;
    setState(() {
      _sale = sale ?? _sale;
      _error = shop.error;
      _loading = false;
    });
  }

  Future<void> _pay() async {
    final updated = await Navigator.of(context).push<ShopSale>(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => ShopPaymentScreen(sale: _sale!),
      ),
    );
    if (updated != null && mounted) setState(() => _sale = updated);
  }

  Future<void> _print() async {
    final shop = context.shopService;
    setState(() {
      _printing = true;
      _error = null;
    });
    final url = await shop.fetchPrintLink(widget.saleId);
    if (!mounted) return;
    setState(() {
      _printing = false;
      _error = shop.error;
    });
    if (url != null) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final s = _sale;

    return _ShopPage(
      title: s?.number ?? t('الفاتورة', 'Invoice'),
      child: _loading
          ? const ShimmerLoading()
          : s == null
              ? Center(child: _ErrorText(_error ?? t('تعذّر التحميل', 'Could not load')))
              : ListView(
                  children: [
                    Row(
                      children: [
                        _Pill(
                          label: s.statusLabel ?? _statusFallback(context, s.status),
                          color: _statusColor(s.status),
                        ),
                        const Spacer(),
                        if (s.saleDate != null)
                          DSText(s.saleDate!,
                              role: DSTextRole.caption,
                              color: ds.colors.textMuted),
                      ],
                    ),
                    if (s.isVoid && s.voidReason != null) ...[
                      SizedBox(height: ds.spacing.xs),
                      _ErrorText('${t('سبب الإلغاء', 'Void reason')}: ${s.voidReason}'),
                    ],
                    SizedBox(height: ds.spacing.md),
                    _Section(
                      title: t('العميل', 'Customer'),
                      children: [
                        DSText(s.customerName, role: DSTextRole.title),
                        if (s.customerPhone != null)
                          DSText(s.customerPhone!,
                              role: DSTextRole.body,
                              color: ds.colors.textSecondary),
                        if (s.customerArea != null)
                          DSText(s.customerArea!,
                              role: DSTextRole.body,
                              color: ds.colors.textSecondary),
                      ],
                    ),
                    SizedBox(height: ds.spacing.sm),
                    _Section(
                      title: t('الأصناف', 'Items'),
                      children: [
                        for (final i in s.items)
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                                bottom: ds.spacing.xs),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      DSText(i.name, role: DSTextRole.body),
                                      DSText(
                                        '${_qty(i.qty)} × ${formatShopMoney(i.unitPrice)}',
                                        role: DSTextRole.caption,
                                        color: ds.colors.textMuted,
                                      ),
                                    ],
                                  ),
                                ),
                                DSText(formatShopMoney(i.lineTotal),
                                    role: DSTextRole.label),
                              ],
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: ds.spacing.sm),
                    _Section(
                      title: t('المجاميع', 'Totals'),
                      children: [
                        _AmountRow(t('المجموع', 'Subtotal'), s.subtotal),
                        if (s.discount > 0)
                          _AmountRow(t('الخصم', 'Discount'), -s.discount),
                        _AmountRow(t('الإجمالي', 'Total'), s.total, bold: true),
                        _AmountRow(t('المدفوع', 'Paid'), s.paid,
                            color: const Color(0xFF10B981)),
                        _AmountRow(t('المتبقي', 'Balance'), s.balance,
                            bold: true,
                            color: s.balance > 0
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF10B981)),
                      ],
                    ),
                    if (s.payments.isNotEmpty) ...[
                      SizedBox(height: ds.spacing.sm),
                      _Section(
                        title: t('الدفعات', 'Payments'),
                        children: [
                          for (final p in s.payments)
                            Padding(
                              padding: EdgeInsetsDirectional.only(
                                  bottom: ds.spacing.xs),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: DSText(
                                      [
                                        ?p.paymentDate,
                                        ?p.methodLabel,
                                        ?p.reference,
                                        ?p.receivedBy,
                                      ].join(' · '),
                                      role: DSTextRole.caption,
                                      color: ds.colors.textSecondary,
                                    ),
                                  ),
                                  DSText(formatShopMoney(p.amount),
                                      role: DSTextRole.label,
                                      color: const Color(0xFF10B981)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (s.notes != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      _Section(
                        title: t('ملاحظات', 'Notes'),
                        children: [
                          DSText(s.notes!,
                              role: DSTextRole.body,
                              color: ds.colors.textSecondary),
                        ],
                      ),
                    ],
                    if (_error != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      _ErrorText(_error!),
                    ],
                    SizedBox(height: ds.spacing.md),
                    if (s.canPay) ...[
                      DSButton(
                        label: t('تسجيل دفعة', 'Record payment'),
                        onPressed: _pay,
                        expanded: true,
                        size: DSButtonSize.large,
                      ),
                      SizedBox(height: ds.spacing.sm),
                    ],
                    DSButton(
                      label: _printing
                          ? t('جارٍ التجهيز...', 'Preparing...')
                          : t('طباعة / مشاركة', 'Print / share'),
                      variant: DSButtonVariant.ghost,
                      onPressed: _printing ? null : _print,
                      expanded: true,
                    ),
                    SizedBox(height: ds.spacing.xl),
                  ],
                ),
    );
  }
}

// ==================== RECORD PAYMENT ====================

class ShopPaymentScreen extends StatefulWidget {
  final ShopSale sale;

  const ShopPaymentScreen({super.key, required this.sale});

  @override
  State<ShopPaymentScreen> createState() => _ShopPaymentScreenState();
}

class _ShopPaymentScreenState extends State<ShopPaymentScreen> {
  late final _amount =
      TextEditingController(text: formatShopMoney(widget.sale.balance));
  final _reference = TextEditingController();
  String _method = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = _parseNum(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error =
          tr(context, ar: 'أدخل مبلغاً صحيحاً', en: 'Enter a valid amount'));
      return;
    }
    final shop = context.shopService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final updated = await shop.addPayment(
      widget.sale.id,
      amount: amount,
      method: _method,
      reference: _reference.text.trim().isEmpty ? null : _reference.text.trim(),
    );
    if (!mounted) return;
    if (updated != null) {
      Navigator.of(context).pop(updated);
      return;
    }
    setState(() {
      _saving = false;
      _error = shop.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _ShopPage(
      title: t('تسجيل دفعة', 'Record payment'),
      child: ListView(
        children: [
          DSText(
            '${widget.sale.number} · ${t('المتبقي', 'Balance')}: ${formatShopMoney(widget.sale.balance)}',
            role: DSTextRole.body,
            color: ds.colors.textSecondary,
          ),
          SizedBox(height: ds.spacing.md),
          _Label(t('المبلغ', 'Amount')),
          _ShopInput(controller: _amount, number: true),
          SizedBox(height: ds.spacing.md),
          _Label(t('طريقة الدفع', 'Method')),
          _MethodPicker(
            value: _method,
            onChanged: (m) => setState(() => _method = m),
          ),
          SizedBox(height: ds.spacing.md),
          _Label(t('المرجع (اختياري)', 'Reference (optional)')),
          _ShopInput(controller: _reference),
          if (_error != null) ...[
            SizedBox(height: ds.spacing.sm),
            _ErrorText(_error!),
          ],
          SizedBox(height: ds.spacing.lg),
          DSButton(
            label: _saving ? t('جارٍ الحفظ...', 'Saving...') : t('حفظ الدفعة', 'Save payment'),
            onPressed: _saving ? null : _save,
            expanded: true,
            size: DSButtonSize.large,
          ),
        ],
      ),
    );
  }
}

// ==================== NEW INVOICE ====================

/// One editable invoice line. [productId] is set when picked from the
/// catalogue (the server then issues it from stock); free-typed lines have
/// none.
class _LineDraft {
  int? productId;
  num? stock;
  final TextEditingController name;
  final TextEditingController qty;
  final TextEditingController price;

  _LineDraft({this.productId, this.stock, String name = '', String qty = '1', String price = ''})
      : name = TextEditingController(text: name),
        qty = TextEditingController(text: qty),
        price = TextEditingController(text: price);

  num get total => (_parseNum(qty.text) ?? 0) * (_parseNum(price.text) ?? 0);

  bool get isBlank => name.text.trim().isEmpty && price.text.trim().isEmpty;

  void dispose() {
    name.dispose();
    qty.dispose();
    price.dispose();
  }
}

class ShopNewSaleScreen extends StatefulWidget {
  const ShopNewSaleScreen({super.key});

  @override
  State<ShopNewSaleScreen> createState() => _ShopNewSaleScreenState();
}

class _ShopNewSaleScreenState extends State<ShopNewSaleScreen> {
  final _customer = TextEditingController();
  final _phone = TextEditingController();
  final _area = TextEditingController();
  final _discount = TextEditingController();
  final _notes = TextEditingController();
  final _payAmount = TextEditingController();
  final _payReference = TextEditingController();
  final List<_LineDraft> _lines = [_LineDraft()];
  DateTime _date = DateTime.now();
  String _payMethod = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _customer, _phone, _area, _discount, _notes, _payAmount, _payReference,
    ]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  num get _subtotal => _lines.fold<num>(0, (sum, l) => sum + l.total);

  num get _total {
    final t = _subtotal - (_parseNum(_discount.text) ?? 0);
    return t < 0 ? 0 : t;
  }

  bool get _isToday => _ymd(_date) == _ymd(DateTime.now());

  Future<void> _pickProduct() async {
    final product = await Navigator.of(context).push<ShopProduct>(
      PageRouteBuilder(
        pageBuilder: (context, _, _) => _ShopPage(
          title: tr(context, ar: 'اختيار منتج', en: 'Pick a product'),
          child: ShopProductsScreen(
            onPick: (p) => Navigator.of(context).pop(p),
          ),
        ),
      ),
    );
    if (product == null || !mounted) return;
    setState(() {
      // Fill an empty trailing line, otherwise add a new one.
      final draft = _lines.isNotEmpty && _lines.last.isBlank ? _lines.last : null;
      if (draft != null) {
        draft
          ..productId = product.id
          ..stock = product.stock;
        draft.name.text = product.label;
        draft.price.text = formatShopMoney(product.price);
      } else {
        _lines.add(_LineDraft(
          productId: product.id,
          stock: product.stock,
          name: product.label,
          price: formatShopMoney(product.price),
        ));
      }
    });
  }

  void _removeLine(int i) {
    final removed = _lines[i];
    setState(() {
      _lines.removeAt(i);
      if (_lines.isEmpty) _lines.add(_LineDraft());
    });
    // Its fields unmount on the next frame; dispose the controllers after.
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  Future<void> _submit() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final lines = _lines.where((l) => !l.isBlank).toList();
    if (_customer.text.trim().isEmpty) {
      setState(() => _error = t('اكتب اسم العميل', 'Enter the customer name'));
      return;
    }
    if (lines.isEmpty) {
      setState(() => _error = t('أضف سطراً واحداً على الأقل', 'Add at least one line'));
      return;
    }
    for (final l in lines) {
      final qty = _parseNum(l.qty.text);
      final price = _parseNum(l.price.text);
      if (l.name.text.trim().isEmpty || qty == null || qty <= 0 || price == null || price < 0) {
        setState(() => _error = t(
            'كل سطر يحتاج وصف وكمية وسعر صحيحة',
            'Each line needs a description, quantity and price'));
        return;
      }
    }

    final shop = context.shopService;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? opt(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    final sale = await shop.createSale(
      customerName: _customer.text.trim(),
      customerPhone: opt(_phone),
      customerArea: opt(_area),
      saleDate: _ymd(_date),
      items: [
        for (final l in lines)
          {
            'product_id': l.productId,
            'name': l.name.text.trim(),
            'qty': _parseNum(l.qty.text),
            'unit_price': _parseNum(l.price.text),
          },
      ],
      discount: _parseNum(_discount.text),
      notes: opt(_notes),
      payAmount: _parseNum(_payAmount.text),
      payMethod: _payMethod,
      payReference: opt(_payReference),
    );
    if (!mounted) return;
    if (sale != null) {
      Navigator.of(context).pop(sale);
      return;
    }
    setState(() {
      _saving = false;
      _error = shop.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);

    return _ShopPage(
      title: t('فاتورة جديدة', 'New invoice'),
      child: ListView(
        children: [
          _Section(
            title: t('بيانات العميل', 'Customer'),
            children: [
              _Label(t('الاسم', 'Name')),
              _ShopInput(controller: _customer),
              SizedBox(height: ds.spacing.sm),
              _Label(t('الهاتف (اختياري)', 'Phone (optional)')),
              _ShopInput(controller: _phone, phone: true),
              SizedBox(height: ds.spacing.sm),
              _Label(t('المنطقة (اختياري)', 'Area (optional)')),
              _ShopInput(controller: _area),
            ],
          ),
          SizedBox(height: ds.spacing.sm),
          _Section(
            title: t('تفاصيل الفاتورة', 'Invoice details'),
            children: [
              _Label(t('التاريخ', 'Date')),
              Row(
                children: [
                  _IconTap(
                    icon: LineIconType.arrowBack,
                    onTap: () => setState(() =>
                        _date = _date.subtract(const Duration(days: 1))),
                  ),
                  Expanded(
                    child: Center(
                        child: DSText(_ymd(_date), role: DSTextRole.title)),
                  ),
                  // No future dates: the server only accepts ≤ today.
                  Opacity(
                    opacity: _isToday ? 0.3 : 1,
                    child: Transform.flip(
                      flipX: true,
                      child: _IconTap(
                        icon: LineIconType.arrowBack,
                        onTap: _isToday
                            ? null
                            : () => setState(() =>
                                _date = _date.add(const Duration(days: 1))),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: ds.spacing.md),
              for (var i = 0; i < _lines.length; i++) ...[
                _LineEditor(
                  key: ObjectKey(_lines[i]),
                  line: _lines[i],
                  index: i,
                  onChanged: () => setState(() {}),
                  onRemove: () => _removeLine(i),
                ),
                SizedBox(height: ds.spacing.sm),
              ],
              Row(
                children: [
                  Expanded(
                    child: DSButton(
                      label: t('اختيار منتج', 'Pick product'),
                      variant: DSButtonVariant.ghost,
                      onPressed: _pickProduct,
                    ),
                  ),
                  SizedBox(width: ds.spacing.sm),
                  Expanded(
                    child: DSButton(
                      label: t('سطر يدوي', 'Manual line'),
                      variant: DSButtonVariant.ghost,
                      onPressed: () => setState(() => _lines.add(_LineDraft())),
                    ),
                  ),
                ],
              ),
              SizedBox(height: ds.spacing.md),
              _Label(t('الخصم (اختياري)', 'Discount (optional)')),
              _ShopInput(
                controller: _discount,
                number: true,
                onChanged: (_) => setState(() {}),
              ),
              SizedBox(height: ds.spacing.sm),
              _Label(t('ملاحظات (اختياري)', 'Notes (optional)')),
              _ShopInput(controller: _notes),
              SizedBox(height: ds.spacing.md),
              _AmountRow(t('المجموع', 'Subtotal'), _subtotal),
              _AmountRow(t('الإجمالي', 'Total'), _total, bold: true),
            ],
          ),
          SizedBox(height: ds.spacing.sm),
          _Section(
            title: t('الدفع الآن (اختياري)', 'Pay now (optional)'),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _ShopInput(
                      controller: _payAmount,
                      number: true,
                      hint: t('المبلغ', 'Amount'),
                    ),
                  ),
                  SizedBox(width: ds.spacing.sm),
                  DSButton(
                    label: t('كامل المبلغ', 'Full amount'),
                    variant: DSButtonVariant.ghost,
                    onPressed: () => setState(
                        () => _payAmount.text = formatShopMoney(_total)),
                  ),
                ],
              ),
              SizedBox(height: ds.spacing.sm),
              _MethodPicker(
                value: _payMethod,
                onChanged: (m) => setState(() => _payMethod = m),
              ),
              SizedBox(height: ds.spacing.sm),
              _ShopInput(
                controller: _payReference,
                hint: t('المرجع (اختياري)', 'Reference (optional)'),
              ),
            ],
          ),
          if (_error != null) ...[
            SizedBox(height: ds.spacing.sm),
            _ErrorText(_error!),
          ],
          SizedBox(height: ds.spacing.lg),
          DSButton(
            label: _saving
                ? t('جارٍ الإصدار...', 'Issuing...')
                : t('إصدار الفاتورة', 'Issue invoice'),
            onPressed: _saving ? null : _submit,
            expanded: true,
            size: DSButtonSize.large,
          ),
          SizedBox(height: ds.spacing.xl),
        ],
      ),
    );
  }
}

class _LineEditor extends StatelessWidget {
  final _LineDraft line;
  final int index;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  const _LineEditor({
    super.key,
    required this.line,
    required this.index,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final qty = _parseNum(line.qty.text) ?? 0;
    final overStock = line.stock != null && qty > line.stock!;

    return Container(
      padding: EdgeInsetsDirectional.all(ds.spacing.sm),
      decoration: BoxDecoration(
        color: ds.colors.background,
        borderRadius: BorderRadius.circular(ds.radii.medium),
        border: Border.all(color: ds.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DSText(
                  '${t('سطر', 'Line')} ${index + 1}'
                  '${line.stock != null ? ' · ${t('المتوفر', 'In stock')} ${_qty(line.stock!)}' : ''}',
                  role: DSTextRole.caption,
                  color: overStock
                      ? const Color(0xFFEF4444)
                      : ds.colors.textMuted,
                ),
              ),
              _IconTap(
                icon: LineIconType.trash,
                color: const Color(0xFFEF4444),
                onTap: onRemove,
              ),
            ],
          ),
          _ShopInput(
            controller: line.name,
            hint: t('الوصف', 'Description'),
            onChanged: (_) => onChanged(),
          ),
          SizedBox(height: ds.spacing.xs),
          Row(
            children: [
              Expanded(
                child: _ShopInput(
                  controller: line.qty,
                  number: true,
                  hint: t('الكمية', 'Qty'),
                  onChanged: (_) => onChanged(),
                ),
              ),
              SizedBox(width: ds.spacing.xs),
              Expanded(
                child: _ShopInput(
                  controller: line.price,
                  number: true,
                  hint: t('السعر', 'Price'),
                  onChanged: (_) => onChanged(),
                ),
              ),
              SizedBox(width: ds.spacing.xs),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: DSText(
                    formatShopMoney(line.total),
                    role: DSTextRole.label,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ==================== shared bits ====================

/// Pushed-page frame: back arrow + title, keyboard-aware padding.
class _ShopPage extends StatelessWidget {
  final String title;
  final Widget child;

  const _ShopPage({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Container(
      color: ds.colors.background,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            ds.spacing.lg,
            ds.spacing.lg,
            ds.spacing.lg,
            ds.spacing.sm + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: DSLineIcon(
                      type: LineIconType.arrowBack,
                      color: ds.colors.primary,
                      size: ds.spacing.lg,
                    ),
                  ),
                  SizedBox(width: ds.spacing.md),
                  Expanded(child: DSText(title, role: DSTextRole.headline)),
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

class _SaleTile extends StatelessWidget {
  final ShopSale sale;
  final VoidCallback onTap;

  const _SaleTile({required this.sale, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final s = sale;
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
                  DSText(s.customerName, role: DSTextRole.title),
                  SizedBox(height: ds.spacing.xs / 2),
                  DSText(
                    [
                      s.number,
                      ?s.saleDate,
                      t('${s.itemsCount} أصناف', '${s.itemsCount} items'),
                    ].join(' · '),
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
                DSText(formatShopMoney(s.total), role: DSTextRole.title),
                SizedBox(height: ds.spacing.xs / 2),
                _Pill(
                  label: s.statusLabel ?? _statusFallback(context, s.status),
                  color: _statusColor(s.status),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DSText(title, role: DSTextRole.label, color: ds.colors.primary),
          SizedBox(height: ds.spacing.sm),
          ...children,
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final num amount;
  final bool bold;
  final Color? color;

  const _AmountRow(this.label, this.amount, {this.bold = false, this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final role = bold ? DSTextRole.title : DSTextRole.body;
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: ds.spacing.xs / 2),
      child: Row(
        children: [
          Expanded(
              child: DSText(label, role: role, color: ds.colors.textSecondary)),
          DSText(formatShopMoney(amount), role: role, color: color),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final Color color;

  const _StatCard({required this.title, required this.value, required this.color});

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

class _MethodPicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const _MethodPicker({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final methods = [
      ('cash', t('نقداً', 'Cash')),
      ('card', t('بطاقة', 'Card')),
      ('bank_transfer', t('تحويل بنكي', 'Bank transfer')),
    ];
    return Wrap(
      spacing: ds.spacing.xs,
      children: [
        for (final (key, label) in methods)
          _Chip(label: label, selected: value == key, onTap: () => onChanged(key)),
      ],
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
        alignment: AlignmentDirectional.center,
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
  final Color? color;

  const _IconTap({required this.icon, this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsetsDirectional.all(ds.spacing.xs),
        child: DSLineIcon(
            type: icon, color: color ?? ds.colors.primary, size: ds.spacing.md),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: ds.spacing.xs),
      child: DSText(text, role: DSTextRole.caption, color: ds.colors.textSecondary),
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

/// Single-line text field (the app has no Material TextField).
class _ShopInput extends StatefulWidget {
  final TextEditingController controller;
  final String? hint;
  final bool number;
  final bool phone;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  const _ShopInput({
    required this.controller,
    this.hint,
    this.number = false,
    this.phone = false,
    this.onChanged,
    this.onSubmitted,
  });

  @override
  State<_ShopInput> createState() => _ShopInputState();
}

class _ShopInputState extends State<_ShopInput> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(_ShopInput old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focus.dispose();
    super.dispose();
  }

  // Rebuild to show/hide the hint as text comes and goes.
  void _onText() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final rtl = ds.textDirection == TextDirection.rtl;
    return GestureDetector(
      onTap: _focus.requestFocus,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(
            horizontal: ds.spacing.md, vertical: ds.spacing.sm),
        decoration: BoxDecoration(
          color: ds.colors.surfaceAlt,
          borderRadius: BorderRadius.circular(ds.radii.medium),
          border: Border.all(color: ds.colors.border, width: 1.2),
        ),
        child: Stack(
          children: [
            if (widget.hint != null && widget.controller.text.isEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DSText(widget.hint!,
                        role: DSTextRole.body,
                        color: ds.colors.textMuted,
                        maxLines: 1),
                  ),
                ),
              ),
            EditableText(
              controller: widget.controller,
              focusNode: _focus,
              style: ds.typography.body.copyWith(color: ds.colors.textPrimary),
              cursorColor: ds.colors.primary,
              backgroundCursorColor: ds.colors.textMuted,
              keyboardType: widget.number
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : widget.phone
                      ? TextInputType.phone
                      : TextInputType.text,
              textInputAction: widget.onSubmitted != null
                  ? TextInputAction.search
                  : TextInputAction.done,
              maxLines: 1,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              textAlign: rtl ? TextAlign.right : TextAlign.left,
            ),
          ],
        ),
      ),
    );
  }
}
