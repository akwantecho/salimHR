import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/components/line_icons.dart';
import '../../design_system/ds_provider.dart';
import '../../design_system/primitives/ds_button.dart';
import '../../design_system/primitives/ds_card.dart';
import '../../design_system/primitives/ds_text.dart';
import '../../models/purchase.dart';
import '../../models/reception.dart' show NamedRef;
import '../../services/api_provider.dart';
import '../../utils/numeric.dart';
import '../i18n.dart';
import '../ui/blocks.dart';
import '../widgets/attachment_picker.dart';
import '../widgets/plain_input.dart';

// Purchase orders (accounting.manage). Marking an inventory request «تم الشراء»
// makes a draft order; here the admin enters what was actually paid, picks
// the supplier, attaches the invoice, and «حفظ وترحيل كمصروف» posts it.

String _money(num v) => v.toStringAsFixed(3);

String _qty(num v) => v % 1 == 0 ? '${v.toInt()}' : '$v';

num? _parse(String s) => num.tryParse(normalizeNumeric(s));

/// Opens the edit screen for order [id]. Resolves to the server's message
/// after a save (null when the admin just went back).
Future<String?> openPurchaseOrder(BuildContext context, int id) =>
    Navigator.of(context).push<String>(
      PageRouteBuilder(pageBuilder: (_, _, _) => PurchaseOrderScreen(orderId: id)),
    );

/// «إنشاء أمر شراء» for an inventory request that got none automatically:
/// pick the supplier, create the draft, then straight into pricing it.
/// Returns the text to show and whether it's an error (null if cancelled).
Future<({String text, bool error})?> createPurchaseOrderForRequest(
  BuildContext context,
  int requestId,
) async {
  final supplier = await Navigator.of(context).push<NamedRef>(
    PageRouteBuilder(pageBuilder: (_, _, _) => const _SupplierPicker()),
  );
  if (supplier == null || !context.mounted) return null;
  final svc = context.purchaseService;
  final order = await svc.createFromRequest(requestId, supplier.id);
  if (!context.mounted) return null;
  if (order == null) {
    return (text: svc.error ?? tr(context, ar: 'تعذّر الإنشاء', en: 'Could not create'), error: true);
  }
  final message = await openPurchaseOrder(context, order.id);
  return message == null ? null : (text: message, error: false);
}

class _SupplierPicker extends StatefulWidget {
  const _SupplierPicker();

  @override
  State<_SupplierPicker> createState() => _SupplierPickerState();
}

class _SupplierPickerState extends State<_SupplierPicker> {
  bool _loading = true;
  List<NamedRef> _suppliers = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final svc = context.purchaseService;
    final suppliers = await svc.fetchSuppliers();
    if (!mounted) return;
    setState(() {
      _suppliers = suppliers;
      _error = svc.error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _Page(
      title: t('اختر المورد', 'Choose supplier'),
      child: _loading
          ? const ShimmerLoading()
          : _suppliers.isEmpty
              ? Center(child: _ErrorText(_error ?? t('لا يوجد موردين', 'No suppliers')))
              : ListView.separated(
                  itemCount: _suppliers.length,
                  separatorBuilder: (_, _) => SizedBox(height: ds.spacing.sm),
                  itemBuilder: (context, i) => GestureDetector(
                    onTap: () => Navigator.of(context).pop(_suppliers[i]),
                    behavior: HitTestBehavior.opaque,
                    child: DSCard(
                      padding: EdgeInsetsDirectional.all(ds.spacing.md),
                      child: DSText(_suppliers[i].name, role: DSTextRole.title),
                    ),
                  ),
                ),
    );
  }
}

// ==================== DRAFTS LIST ====================

/// «أوامر شراء بانتظار الأسعار» — drafts still to be priced and posted.
class PurchaseDraftsScreen extends StatefulWidget {
  const PurchaseDraftsScreen({super.key});

  @override
  State<PurchaseDraftsScreen> createState() => _PurchaseDraftsScreenState();
}

class _PurchaseDraftsScreenState extends State<PurchaseDraftsScreen> {
  bool _loading = true;
  List<PurchaseOrder> _orders = [];
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final svc = context.purchaseService;
    final orders = await svc.fetchDrafts();
    if (!mounted) return;
    setState(() {
      _orders = orders;
      _error = svc.error;
      _loading = false;
    });
  }

  Future<void> _open(PurchaseOrder o) async {
    final message = await openPurchaseOrder(context, o.id);
    if (!mounted) return;
    if (message != null) setState(() => _notice = message);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _Page(
      title: t('أوامر الشراء', 'Purchase Orders'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DSText(t('بانتظار الأسعار', 'Waiting for prices'),
              role: DSTextRole.caption, color: ds.colors.textMuted),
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
                : _orders.isEmpty
                    ? Center(
                        child: DSText(
                          t('لا توجد أوامر شراء بانتظار الأسعار',
                              'No purchase orders waiting for prices'),
                          role: DSTextRole.body,
                          color: ds.colors.textSecondary,
                        ),
                      )
                    : ListView.separated(
                        itemCount: _orders.length,
                        separatorBuilder: (_, _) =>
                            SizedBox(height: ds.spacing.sm),
                        itemBuilder: (context, i) {
                          final o = _orders[i];
                          return GestureDetector(
                            onTap: () => _open(o),
                            behavior: HitTestBehavior.opaque,
                            child: DSCard(
                              padding: EdgeInsetsDirectional.all(ds.spacing.md),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        DSText(o.label, role: DSTextRole.title),
                                        SizedBox(height: ds.spacing.xs / 2),
                                        DSText(
                                          [
                                            ?o.supplierName,
                                            t('${o.items.length} أصناف',
                                                '${o.items.length} items'),
                                            ?o.purchaseDate,
                                          ].join(' · '),
                                          role: DSTextRole.caption,
                                          color: ds.colors.textMuted,
                                        ),
                                      ],
                                    ),
                                  ),
                                  DSText(_money(o.totalAmount),
                                      role: DSTextRole.title,
                                      color: ds.colors.primary),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

// ==================== EDIT / VIEW ====================

class _LineDraft {
  final PurchaseItem item;
  final TextEditingController qty;
  final TextEditingController cost;

  _LineDraft(this.item)
      : qty = TextEditingController(text: _qty(item.qty)),
        cost = TextEditingController(text: _money(item.unitCost));

  num get total =>
      (_parse(qty.text) ?? 0) * (_parse(cost.text) ?? 0) + item.vatAmount;

  void dispose() {
    qty.dispose();
    cost.dispose();
  }
}

class PurchaseOrderScreen extends StatefulWidget {
  final int orderId;

  const PurchaseOrderScreen({super.key, required this.orderId});

  @override
  State<PurchaseOrderScreen> createState() => _PurchaseOrderScreenState();
}

class _PurchaseOrderScreenState extends State<PurchaseOrderScreen> {
  PurchaseOrder? _order;
  List<NamedRef> _suppliers = [];
  int? _supplierId;
  List<_LineDraft> _lines = [];
  final _invoiceNumber = TextEditingController();
  PickedAttachment? _invoiceFile;
  PickedAttachment? _receipt;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _invoiceNumber.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final svc = context.purchaseService;
    final order = await svc.fetchPurchase(widget.orderId);
    final error = svc.error;
    final suppliers =
        order?.editable == true ? await svc.fetchSuppliers() : <NamedRef>[];
    if (!mounted) return;
    setState(() {
      _order = order;
      _suppliers = suppliers;
      _supplierId = order?.supplierId;
      _invoiceNumber.text = order?.invoiceNumber ?? '';
      for (final l in _lines) {
        l.dispose();
      }
      _lines = [for (final i in order?.items ?? const <PurchaseItem>[]) _LineDraft(i)];
      _error = error;
      _loading = false;
    });
  }

  num get _total => _lines.fold<num>(0, (sum, l) => sum + l.total);

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final order = _order!;
    if (_supplierId == null) {
      setState(() => _error = t('اختر المورد', 'Choose the supplier'));
      return;
    }
    final items = <PurchaseItem>[];
    for (final l in _lines) {
      final qty = _parse(l.qty.text);
      final cost = _parse(l.cost.text);
      if (qty == null || qty <= 0 || cost == null || cost < 0) {
        setState(() => _error = t('أدخل كمية وسعراً صحيحين لكل صنف',
            'Enter a valid quantity and price for every item'));
        return;
      }
      items.add(PurchaseItem(
        inventoryItemId: l.item.inventoryItemId,
        description: l.item.description,
        qty: qty,
        unitCost: cost,
        vatAmount: l.item.vatAmount,
      ));
    }

    final svc = context.purchaseService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await svc.save(
      order.id,
      supplierId: _supplierId!,
      invoiceNumber:
          _invoiceNumber.text.trim().isEmpty ? null : _invoiceNumber.text.trim(),
      purchaseDate: order.purchaseDate,
      items: items,
      invoiceBytes: _invoiceFile?.bytes,
      invoiceFilename: _invoiceFile?.filename,
      receiptBytes: _receipt?.bytes,
      receiptFilename: _receipt?.filename,
    );
    if (!mounted) return;
    if (result == null) {
      setState(() {
        _saving = false;
        _error = svc.error;
      });
      return;
    }
    // Saved. When posting failed (posted=false) the message says so and the
    // admin retries from the web — either way, back to the list with it.
    Navigator.of(context).pop(
      result.message ??
          (result.posted
              ? t('تم الحفظ والترحيل كمصروف', 'Saved and posted as an expense')
              : t('انحفظ، لكن الترحيل فشل — كمّله من الويب',
                  'Saved, but posting failed — finish it on the web')),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final o = _order;

    return _Page(
      title: o == null
          ? t('أمر الشراء', 'Purchase order')
          : t('أمر شراء ${o.label}', 'Purchase order ${o.label}'),
      child: _loading
          ? const ShimmerLoading()
          : o == null
              ? Center(child: _ErrorText(_error ?? t('تعذّر التحميل', 'Could not load')))
              : o.editable
                  ? _buildEdit(context, o)
                  : _buildReadOnly(context, o),
    );
  }

  Widget _buildEdit(BuildContext context, PurchaseOrder o) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return ListView(
      children: [
        _Section(
          title: t('المورد', 'Supplier'),
          children: [
            if (_suppliers.isEmpty)
              _ErrorText(t('لا يوجد موردين', 'No suppliers'))
            else
              Wrap(
                spacing: ds.spacing.xs,
                runSpacing: ds.spacing.xs,
                children: [
                  for (final s in _suppliers)
                    _Chip(
                      label: s.name,
                      selected: _supplierId == s.id,
                      onTap: () => setState(() => _supplierId = s.id),
                    ),
                ],
              ),
            SizedBox(height: ds.spacing.sm),
            _Label(t('رقم فاتورة المورد (اختياري)', 'Supplier invoice no. (optional)')),
            PlainInput(controller: _invoiceNumber),
          ],
        ),
        SizedBox(height: ds.spacing.sm),
        _Section(
          title: t('الأصناف — السعر اللي اشتريت فيه', 'Items — the price you paid'),
          children: [
            for (final l in _lines) ...[
              DSText(l.item.description, role: DSTextRole.body),
              SizedBox(height: ds.spacing.xs),
              Row(
                children: [
                  Expanded(
                    child: PlainInput(
                      controller: l.qty,
                      number: true,
                      hint: t('الكمية', 'Qty'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  SizedBox(width: ds.spacing.xs),
                  Expanded(
                    child: PlainInput(
                      controller: l.cost,
                      number: true,
                      hint: t('السعر', 'Price'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  SizedBox(width: ds.spacing.xs),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: DSText(_money(l.total), role: DSTextRole.label),
                    ),
                  ),
                ],
              ),
              SizedBox(height: ds.spacing.sm),
            ],
            Row(
              children: [
                Expanded(
                  child: DSText(t('الإجمالي', 'Total'), role: DSTextRole.title),
                ),
                DSText(_money(_total),
                    role: DSTextRole.title, color: ds.colors.primary),
              ],
            ),
          ],
        ),
        SizedBox(height: ds.spacing.sm),
        _Section(
          title: t('فاتورة الأغراض', 'Purchase invoice'),
          children: [
            AttachmentField(
              attachment: _invoiceFile,
              onAttach: () async {
                final p = await pickAttachment(context);
                if (p != null && mounted) setState(() => _invoiceFile = p);
              },
              onRemove: () => setState(() => _invoiceFile = null),
            ),
          ],
        ),
        SizedBox(height: ds.spacing.sm),
        _Section(
          title: t('إيصال الدفع (اختياري)', 'Payment receipt (optional)'),
          children: [
            AttachmentField(
              attachment: _receipt,
              onAttach: () async {
                final p = await pickAttachment(context);
                if (p != null && mounted) setState(() => _receipt = p);
              },
              onRemove: () => setState(() => _receipt = null),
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
              ? t('جارٍ الحفظ...', 'Saving...')
              : t('حفظ وترحيل كمصروف', 'Save & post as expense'),
          onPressed: _saving ? null : _save,
          expanded: true,
          size: DSButtonSize.large,
        ),
        SizedBox(height: ds.spacing.xl),
      ],
    );
  }

  Widget _buildReadOnly(BuildContext context, PurchaseOrder o) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    Widget link(String label, String url) => Padding(
          padding: EdgeInsetsDirectional.only(top: ds.spacing.sm),
          child: DSButton(
            label: label,
            variant: DSButtonVariant.ghost,
            expanded: true,
            onPressed: () => launchUrl(Uri.parse(url),
                mode: LaunchMode.externalApplication),
          ),
        );
    return ListView(
      children: [
        _Section(
          title: t('التفاصيل', 'Details'),
          children: [
            if (o.supplierName != null)
              _Info(t('المورد', 'Supplier'), o.supplierName!),
            if (o.invoiceNumber != null)
              _Info(t('رقم الفاتورة', 'Invoice no.'), o.invoiceNumber!),
            if (o.purchaseDate != null)
              _Info(t('التاريخ', 'Date'), o.purchaseDate!),
            _Info(t('الحالة', 'Status'), t('مرحّل', 'Posted')),
          ],
        ),
        SizedBox(height: ds.spacing.sm),
        _Section(
          title: t('الأصناف', 'Items'),
          children: [
            for (final i in o.items)
              Padding(
                padding: EdgeInsetsDirectional.only(bottom: ds.spacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: DSText(
                        '${i.description} — ${_qty(i.qty)} × ${_money(i.unitCost)}',
                        role: DSTextRole.body,
                      ),
                    ),
                    DSText(_money(i.qty * i.unitCost + i.vatAmount),
                        role: DSTextRole.label),
                  ],
                ),
              ),
            if (o.vatAmount > 0)
              _Info(t('الضريبة', 'VAT'), _money(o.vatAmount)),
            _Info(t('الإجمالي', 'Total'), _money(o.totalAmount)),
          ],
        ),
        if (o.invoiceUrl != null) link(t('عرض الفاتورة', 'View invoice'), o.invoiceUrl!),
        if (o.receiptUrl != null) link(t('عرض إيصال الدفع', 'View receipt'), o.receiptUrl!),
        SizedBox(height: ds.spacing.xl),
      ],
    );
  }
}

// ==================== shared bits ====================

class _Page extends StatelessWidget {
  final String title;
  final Widget child;

  const _Page({required this.title, required this.child});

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
