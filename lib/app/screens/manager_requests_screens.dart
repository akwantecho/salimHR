import 'package:flutter/widgets.dart';

import '../../design_system/components/line_icons.dart';
import '../../design_system/ds_provider.dart';
import '../../design_system/primitives/ds_button.dart';
import '../../design_system/primitives/ds_card.dart';
import '../../design_system/primitives/ds_text.dart';
import '../../models/models.dart';
import '../../services/api_provider.dart';
import '../i18n.dart';
import '../ui/blocks.dart';
import '../widgets/confirm_dialog.dart';
import 'purchase_screens.dart';

// ==================== MAINTENANCE REQUESTS (admin) ====================

/// Admin list of the clinic's open maintenance requests (raised from the web
/// panel). "تمت الصيانة" closes one as completed — it updates in the web
/// maintenance section and the reporter is notified.
class ManagerMaintenanceScreen extends StatefulWidget {
  const ManagerMaintenanceScreen({super.key});

  @override
  State<ManagerMaintenanceScreen> createState() =>
      _ManagerMaintenanceScreenState();
}

class _ManagerMaintenanceScreenState extends State<ManagerMaintenanceScreen> {
  bool _loading = true;
  List<MaintenanceRequest> _requests = [];
  final Set<int> _busy = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final hr = context.hrService;
    final requests = await hr.fetchMaintenanceRequests();
    if (!mounted) return;
    setState(() {
      _requests = requests;
      _error = hr.error;
      _loading = false;
    });
  }

  Future<void> _complete(MaintenanceRequest req) async {
    final confirmed = await showConfirmDialog(
      context,
      title: tr(context, ar: 'تمت الصيانة', en: 'Maintenance done'),
      message: tr(context,
          ar: 'تأكيد إنهاء طلب الصيانة «${req.title}»؟',
          en: 'Mark «${req.title}» as completed?'),
      confirmLabel: tr(context, ar: 'تمت الصيانة', en: 'Done'),
    );
    if (confirmed != true || !mounted) return;
    final hr = context.hrService;
    setState(() => _busy.add(req.id));
    final ok = await hr.completeMaintenance(req.id);
    if (!mounted) return;
    setState(() {
      _busy.remove(req.id);
      if (ok) {
        _requests.removeWhere((r) => r.id == req.id);
        _error = null;
      } else {
        _error = hr.error;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _RequestsShell(
      title: t('طلبات الصيانة', 'Maintenance Requests'),
      loading: _loading,
      error: _error,
      emptyLabel: t('لا توجد طلبات صيانة مفتوحة', 'No open maintenance requests'),
      onRefresh: _load,
      children: [
        for (final r in _requests)
          _MaintenanceCard(
            request: r,
            busy: _busy.contains(r.id),
            onComplete: () => _complete(r),
          ),
      ],
    );
  }
}

class _MaintenanceCard extends StatelessWidget {
  final MaintenanceRequest request;
  final bool busy;
  final VoidCallback onComplete;

  const _MaintenanceCard({
    required this.request,
    required this.busy,
    required this.onComplete,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final r = request;
    final priorityColor = r.isUrgent
        ? const Color(0xFFEF4444)
        : const Color(0xFFF59E0B);

    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: DSText(r.title, role: DSTextRole.title)),
              if (r.priorityLabel != null)
                _Pill(label: r.priorityLabel!, color: priorityColor),
            ],
          ),
          SizedBox(height: ds.spacing.xs),
          Wrap(
            spacing: ds.spacing.xs,
            runSpacing: ds.spacing.xs / 2,
            children: [
              if (r.statusLabel != null)
                _Pill(label: r.statusLabel!, color: const Color(0xFF3B82F6)),
              if (r.categoryLabel != null)
                _Pill(label: r.categoryLabel!, color: const Color(0xFF8B5CF6)),
            ],
          ),
          if (r.location != null) ...[
            SizedBox(height: ds.spacing.sm),
            _InfoLine(label: t('المكان', 'Location'), value: r.location!),
          ],
          if (r.description != null) ...[
            SizedBox(height: ds.spacing.xs),
            DSText(r.description!,
                role: DSTextRole.body, color: ds.colors.textSecondary),
          ],
          if (r.resolutionNotes != null) ...[
            SizedBox(height: ds.spacing.xs),
            _InfoLine(label: t('آخر ملاحظة', 'Last note'), value: r.resolutionNotes!),
          ],
          SizedBox(height: ds.spacing.sm),
          _MetaLine(
            who: r.reporterName,
            number: r.requestNo,
            date: r.createdAt,
          ),
          SizedBox(height: ds.spacing.md),
          DSButton(
            label: busy
                ? t('جاري التحديث...', 'Updating...')
                : t('تمت الصيانة', 'Maintenance done'),
            variant: DSButtonVariant.primary,
            leading: DSLineIcon(
              type: LineIconType.check,
              color: const Color(0xFFFFFFFF),
              size: ds.spacing.md,
            ),
            onPressed: busy ? null : onComplete,
          ),
        ],
      ),
    );
  }
}

// ==================== INVENTORY REQUESTS (admin) ====================

/// Admin list of the clinic's open inventory requests (new + approved) with
/// their items. "تم الشراء" means the missing items were bought and handed
/// over: the request is closed as fulfilled in the web inventory-requests
/// section (no stock is issued) and the requester is notified.
class ManagerInventoryRequestsScreen extends StatefulWidget {
  const ManagerInventoryRequestsScreen({super.key});

  @override
  State<ManagerInventoryRequestsScreen> createState() =>
      _ManagerInventoryRequestsScreenState();
}

class _ManagerInventoryRequestsScreenState
    extends State<ManagerInventoryRequestsScreen> {
  bool _loading = true;
  List<InventoryRequest> _requests = [];
  final Set<int> _busy = {};
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final hr = context.hrService;
    final requests = await hr.fetchOpenInventoryRequests();
    if (!mounted) return;
    setState(() {
      _requests = requests;
      _error = hr.error;
      _loading = false;
    });
  }

  Future<void> _purchased(InventoryRequest req) async {
    final label = req.requestNo ?? '#${req.id}';
    final confirmed = await showConfirmDialog(
      context,
      title: tr(context, ar: 'تم الشراء', en: 'Purchased'),
      message: tr(context,
          ar: 'تأكيد شراء وتسليم طلب المخزون $label؟',
          en: 'Confirm inventory request $label was bought and delivered?'),
      confirmLabel: tr(context, ar: 'تم الشراء', en: 'Purchased'),
    );
    if (confirmed != true || !mounted) return;
    final hr = context.hrService;
    final canPrice =
        context.authService.currentUser?.canManageAccounting ?? false;
    setState(() {
      _busy.add(req.id);
      _notice = null;
    });
    final updated = await hr.markInventoryPurchased(req.id);
    if (!mounted) return;
    setState(() {
      _busy.remove(req.id);
      if (updated != null) {
        _requests.removeWhere((r) => r.id == req.id);
        _error = null;
      } else {
        _error = hr.error;
      }
    });
    if (updated == null || !canPrice) return;

    // Straight on to pricing the draft purchase order it made. None is made
    // when the items span several suppliers / have no cost — that's done by
    // hand on the web.
    final po = updated.purchaseOrder;
    if (po == null) {
      // The card is gone from the list, so offer it right here.
      final create = await showConfirmDialog(
        context,
        title: tr(context, ar: 'إنشاء أمر شراء', en: 'Create purchase order'),
        message: tr(context,
            ar: 'ما انعمل أمر شراء تلقائياً لهذا الطلب (أصناف من أكثر من مورد أو بدون تكلفة). تبي تنشئه الحين؟',
            en: 'No purchase order was made automatically (items from several suppliers or without cost). Create one now?'),
        confirmLabel: tr(context, ar: 'إنشاء أمر شراء', en: 'Create'),
      );
      if (create == true && mounted) await _openPurchaseOrder(updated);
    } else if (po.editable) {
      final message = await openPurchaseOrder(context, po.id);
      if (mounted && message != null) setState(() => _notice = message);
    }
  }

  /// «إنشاء أمر شراء» when the request has none, otherwise open the existing
  /// one («إكمال أمر الشراء», or read-only once posted).
  Future<void> _openPurchaseOrder(InventoryRequest req) async {
    final po = req.purchaseOrder;
    setState(() {
      _notice = null;
      _error = null;
    });
    if (po == null) {
      final result = await createPurchaseOrderForRequest(context, req.id);
      if (!mounted || result == null) {
        if (mounted) _load();
        return;
      }
      setState(() {
        if (result.error) {
          _error = result.text;
        } else {
          _notice = result.text;
        }
      });
    } else {
      final message = await openPurchaseOrder(context, po.id);
      if (!mounted) return;
      if (message != null) setState(() => _notice = message);
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final canPrice =
        context.authService.currentUser?.canManageAccounting ?? false;
    return _RequestsShell(
      title: t('طلبات المخزون', 'Inventory Requests'),
      loading: _loading,
      error: _error,
      notice: _notice,
      emptyLabel: t('لا توجد طلبات مخزون مفتوحة', 'No open inventory requests'),
      onRefresh: _load,
      children: [
        for (final r in _requests)
          _InventoryRequestCard(
            request: r,
            busy: _busy.contains(r.id),
            onPurchased: () => _purchased(r),
            // Pricing/posting is accounting.manage; a new (submitted)
            // request isn't eligible for a purchase order yet.
            onPurchaseOrder: canPrice &&
                    (r.purchaseOrder != null ||
                        r.status == InventoryRequestStatus.approved)
                ? () => _openPurchaseOrder(r)
                : null,
          ),
      ],
    );
  }
}

class _InventoryRequestCard extends StatelessWidget {
  final InventoryRequest request;
  final bool busy;
  final VoidCallback onPurchased;
  final VoidCallback? onPurchaseOrder;

  const _InventoryRequestCard({
    required this.request,
    required this.busy,
    required this.onPurchased,
    this.onPurchaseOrder,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final r = request;
    final items = r.items ?? const <InventoryRequestItem>[];
    final approved = r.status == InventoryRequestStatus.approved;
    const accent = Color(0xFFF59E0B);

    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DSText(
                  t('طلب مخزون ${r.requestNo ?? '#${r.id}'}',
                      'Inventory request ${r.requestNo ?? '#${r.id}'}'),
                  role: DSTextRole.title,
                ),
              ),
              _Pill(
                label: approved ? t('موافق عليه', 'Approved') : t('جديد', 'New'),
                color: approved
                    ? const Color(0xFF10B981)
                    : const Color(0xFF3B82F6),
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            SizedBox(height: ds.spacing.sm),
            Container(
              width: double.infinity,
              padding: EdgeInsetsDirectional.all(ds.spacing.sm),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(ds.radii.medium),
                border: Border.all(color: accent.withValues(alpha: 0.15)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DSText(
                    t('الأصناف المطلوبة (${items.length})',
                        'Requested items (${items.length})'),
                    role: DSTextRole.caption,
                    color: ds.colors.textMuted,
                  ),
                  for (final i in items) ...[
                    SizedBox(height: ds.spacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: DSText(
                            i.itemName ?? '#${i.inventoryItemId}',
                            role: DSTextRole.body,
                          ),
                        ),
                        DSText(
                          '× ${i.quantityLabel}${i.unit != null ? ' ${i.unit}' : ''}',
                          role: DSTextRole.label,
                          color: accent,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (r.notes != null && r.notes!.trim().isNotEmpty) ...[
            SizedBox(height: ds.spacing.sm),
            _InfoLine(label: t('ملاحظة', 'Note'), value: r.notes!),
          ],
          SizedBox(height: ds.spacing.sm),
          _MetaLine(who: r.employeeName, number: null, date: r.createdAt),
          SizedBox(height: ds.spacing.md),
          DSButton(
            label: busy
                ? t('جاري التحديث...', 'Updating...')
                : t('تم الشراء', 'Purchased'),
            variant: DSButtonVariant.primary,
            leading: DSLineIcon(
              type: LineIconType.check,
              color: const Color(0xFFFFFFFF),
              size: ds.spacing.md,
            ),
            onPressed: busy ? null : onPurchased,
          ),
          if (onPurchaseOrder != null) ...[
            SizedBox(height: ds.spacing.sm),
            DSButton(
              label: r.purchaseOrder == null
                  ? t('إنشاء أمر شراء', 'Create purchase order')
                  : r.purchaseOrder!.editable
                      ? t('إكمال أمر الشراء', 'Complete purchase order')
                      : t('مرحّل كمصروف', 'Posted as expense'),
              variant: DSButtonVariant.ghost,
              onPressed: busy ? null : onPurchaseOrder,
            ),
          ],
        ],
      ),
    );
  }
}

// ==================== shared bits ====================

/// Back-button header + loading / error / empty states around a request list.
class _RequestsShell extends StatelessWidget {
  final String title;
  final bool loading;
  final String? error;
  final String? notice;
  final String emptyLabel;
  final Future<void> Function() onRefresh;
  final List<Widget> children;

  const _RequestsShell({
    required this.title,
    required this.loading,
    required this.error,
    this.notice,
    required this.emptyLabel,
    required this.onRefresh,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Container(
      color: ds.colors.background,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsetsDirectional.all(ds.spacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                  GestureDetector(
                    onTap: loading ? null : onRefresh,
                    child: DSLineIcon(
                      type: LineIconType.refresh,
                      color: ds.colors.primary,
                      size: ds.spacing.lg,
                    ),
                  ),
                ],
              ),
              if (error != null) ...[
                SizedBox(height: ds.spacing.sm),
                DSText(error!,
                    role: DSTextRole.caption, color: const Color(0xFFEF4444)),
              ],
              if (notice != null) ...[
                SizedBox(height: ds.spacing.sm),
                DSText(notice!,
                    role: DSTextRole.caption, color: const Color(0xFF10B981)),
              ],
              SizedBox(height: ds.spacing.md),
              Expanded(
                child: loading
                    ? const ShimmerLoading()
                    : children.isEmpty
                        ? Center(
                            child: DSText(
                              emptyLabel,
                              role: DSTextRole.body,
                              color: ds.colors.textSecondary,
                            ),
                          )
                        : ListView.separated(
                            itemCount: children.length,
                            separatorBuilder: (_, _) =>
                                SizedBox(height: ds.spacing.sm),
                            itemBuilder: (_, i) => children[i],
                          ),
              ),
            ],
          ),
        ),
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
        horizontal: ds.spacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(ds.radii.small),
      ),
      child: DSText(label, role: DSTextRole.caption, color: color),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;

  const _InfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DSText('$label: ', role: DSTextRole.caption, color: ds.colors.textMuted),
        Expanded(
          child: DSText(value,
              role: DSTextRole.body, color: ds.colors.textSecondary),
        ),
      ],
    );
  }
}

/// "requester · number · date" footer line.
class _MetaLine extends StatelessWidget {
  final String? who;
  final String? number;
  final DateTime date;

  const _MetaLine({required this.who, required this.number, required this.date});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final d = date.toLocal();
    final parts = [
      ?who,
      ?number,
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
    ];
    return DSText(parts.join(' · '),
        role: DSTextRole.caption, color: ds.colors.textMuted);
  }
}
