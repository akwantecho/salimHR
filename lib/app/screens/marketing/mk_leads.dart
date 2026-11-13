import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/components/line_icons.dart';
import '../../../design_system/ds_provider.dart';
import '../../../design_system/primitives/ds_button.dart';
import '../../../design_system/primitives/ds_card.dart';
import '../../../design_system/primitives/ds_text.dart';
import '../../../models/marketing.dart';
import '../../../services/api_provider.dart';
import '../../i18n.dart';
import '../../ui/blocks.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/plain_input.dart';
import '../../widgets/reason_prompt.dart';
import 'mk_common.dart';

// «العملاء المحتملون» — marketing leads: the filtered list, a lead's page
// (stage, contact log, linking to a patient file) and the create/edit form.

const _openStages = {'new', 'contacted', 'booked'};

// ==================== LIST ====================

class MkLeadsScreen extends StatefulWidget {
  const MkLeadsScreen({super.key, this.embedded = false});

  /// True inside the marketing shell's tab bar (it shows its own title).
  final bool embedded;

  @override
  State<MkLeadsScreen> createState() => _MkLeadsScreenState();
}

class _MkLeadsScreenState extends State<MkLeadsScreen> {
  final TextEditingController _search = TextEditingController();
  MkOptions? _options;

  /// open | overdue | a stage key | all
  String _stage = 'open';
  bool _mine = false;
  List<MkLead> _leads = const [];
  Map<String, int> _counts = const {};
  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final svc = context.marketingService;
      final o = await svc.loadOptions();
      if (!mounted) return;
      setState(() => _options = o);
      _load();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// First page (or the next one when [more]).
  Future<void> _load({bool more = false}) async {
    final svc = context.marketingService;
    final page = more ? _page + 1 : 1;
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
    });
    final r = await svc.leads(stage: _stage, q: _search.text, mine: _mine, page: page);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      _error = r == null ? svc.error : null;
      if (r != null) {
        _leads = more ? [..._leads, ...r.leads] : r.leads;
        _counts = r.counts;
        _hasMore = r.hasMore;
        _page = page;
      }
    });
  }

  void _setStage(String stage) {
    if (stage == _stage) return;
    setState(() => _stage = stage);
    _load();
  }

  Future<void> _open(MkLead lead) async {
    final changed = await mkPush<bool>(context, MkLeadDetailScreen(leadId: lead.id));
    if (changed == true && mounted) _load();
  }

  Future<void> _add() async {
    final saved = await mkPush<bool>(context, const _LeadForm());
    if (saved == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final stages = _options?.leadStages ?? const <MkOption>[];
    // Counts only cover open stages; «مفتوحة» shows their sum.
    final openTotal = _counts.entries
        .where((e) => _openStages.contains(e.key))
        .fold<int>(0, (s, e) => s + e.value);
    String withCount(String label, String key) =>
        _openStages.contains(key) ? '$label (${_counts[key] ?? 0})' : label;

    final body = ListView(
      padding: EdgeInsetsDirectional.only(bottom: ds.spacing.lg),
      children: [
        if (widget.embedded) ...[
          DSButton(
            label: t('+ عميل جديد', '+ New lead'),
            onPressed: _add,
            expanded: true,
          ),
          SizedBox(height: ds.spacing.sm),
        ],
        MkChipRow(chips: [
          MkChip(
            label: _counts.isEmpty ? t('مفتوحة', 'Open') : '${t('مفتوحة', 'Open')} ($openTotal)',
            selected: _stage == 'open',
            onTap: () => _setStage('open'),
          ),
          MkChip(
            label: t('متأخرة', 'Overdue'),
            selected: _stage == 'overdue',
            color: mkRed,
            onTap: () => _setStage('overdue'),
          ),
          for (final s in stages)
            MkChip(
              label: withCount(s.label, s.key),
              selected: _stage == s.key,
              color: mkLeadStageColor(s.key),
              onTap: () => _setStage(s.key),
            ),
          MkChip(
            label: t('الكل', 'All'),
            selected: _stage == 'all',
            onTap: () => _setStage('all'),
          ),
        ]),
        SizedBox(height: ds.spacing.sm),
        Row(
          children: [
            Expanded(
              child: PlainInput(
                controller: _search,
                hint: t('بحث بالاسم أو الهاتف', 'Search name or phone'),
                onSubmitted: (_) => _load(),
              ),
            ),
            SizedBox(width: ds.spacing.xs),
            MkIconTap(icon: LineIconType.search, onTap: _load),
            SizedBox(width: ds.spacing.xs),
            MkChip(
              label: t('عملائي', 'Mine'),
              selected: _mine,
              onTap: () {
                setState(() => _mine = !_mine);
                _load();
              },
            ),
          ],
        ),
        SizedBox(height: ds.spacing.sm),
        MkMessage(_error),
        if (_loading)
          const ShimmerLoading()
        else if (_leads.isEmpty)
          Padding(
            padding: EdgeInsetsDirectional.symmetric(vertical: ds.spacing.xl),
            child: Center(
              child: DSText(t('لا يوجد عملاء هنا', 'No leads here'),
                  role: DSTextRole.body, color: ds.colors.textMuted),
            ),
          )
        else ...[
          for (final l in _leads) ...[
            _LeadCard(lead: l, onTap: () => _open(l)),
            SizedBox(height: ds.spacing.sm),
          ],
          if (_hasMore)
            DSButton(
              label: _loadingMore ? t('جارٍ التحميل...', 'Loading...') : t('عرض المزيد', 'Show more'),
              variant: DSButtonVariant.ghost,
              expanded: true,
              onPressed: _loadingMore ? null : () => _load(more: true),
            ),
        ],
      ],
    );

    if (widget.embedded) return body;
    return MkPage(
      title: t('العملاء المحتملون', 'Leads'),
      actions: [MkIconTap(icon: LineIconType.plus, onTap: _add)],
      child: body,
    );
  }
}

class _LeadCard extends StatelessWidget {
  final MkLead lead;
  final VoidCallback onTap;

  const _LeadCard({required this.lead, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final l = lead;
    final details = [
      ?l.sourceLabel,
      ?l.interest,
      if (l.assignee != null) l.assignee!.name,
    ];
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: DSCard(
        padding: EdgeInsetsDirectional.all(ds.spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: DSText(l.name, role: DSTextRole.title, maxLines: 1)),
                if (l.isOverdue) ...[
                  MkPill(label: t('متأخر', 'Overdue'), color: mkRed),
                  SizedBox(width: ds.spacing.xs),
                ],
                MkPill(label: l.stageLabel ?? l.stage, color: mkLeadStageColor(l.stage)),
              ],
            ),
            if (l.phone != null) ...[
              SizedBox(height: ds.spacing.xs / 2),
              DSText(l.phone!,
                  role: DSTextRole.body,
                  color: ds.colors.textSecondary,
                  textDirection: TextDirection.ltr),
            ],
            if (details.isNotEmpty) ...[
              SizedBox(height: ds.spacing.xs / 2),
              DSText(details.join(' · '),
                  role: DSTextRole.caption, color: ds.colors.textSecondary, maxLines: 2),
            ],
            if (l.nextFollowUpAt != null) ...[
              SizedBox(height: ds.spacing.xs / 2),
              DSText('${t('المتابعة القادمة', 'Next follow-up')}: ${mkDateTime(l.nextFollowUpAt)}',
                  role: DSTextRole.caption, color: l.isOverdue ? mkRed : ds.colors.textMuted),
            ],
            if (l.stage == 'converted' && l.patient != null) ...[
              SizedBox(height: ds.spacing.xs / 2),
              DSText(
                  '${t('ملف المريض', 'Patient file')}: ${l.patient!.fileNumber ?? l.patient!.name}',
                  role: DSTextRole.caption,
                  color: mkGreen),
            ],
          ],
        ),
      ),
    );
  }
}

// ==================== DETAIL ====================

class MkLeadDetailScreen extends StatefulWidget {
  const MkLeadDetailScreen({super.key, required this.leadId});

  final int leadId;

  @override
  State<MkLeadDetailScreen> createState() => _MkLeadDetailScreenState();
}

class _MkLeadDetailScreenState extends State<MkLeadDetailScreen> {
  final TextEditingController _noteBody = TextEditingController();
  MkOptions? _options;
  MkLead? _lead;
  bool _loading = true;
  bool _busy = false;

  /// Anything saved here — the list reloads when this page pops with true.
  bool _changed = false;
  String? _error;
  String? _notice;

  // Contact-log form.
  String _noteKind = 'note';
  DateTime? _noteFollowUp;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final o = await context.marketingService.loadOptions();
      if (!mounted) return;
      setState(() => _options = o);
      _load();
    });
  }

  @override
  void dispose() {
    _noteBody.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final svc = context.marketingService;
    final lead = await svc.lead(widget.leadId);
    if (!mounted) return;
    setState(() {
      _lead = lead ?? _lead;
      _error = lead == null ? svc.error : null;
      _loading = false;
    });
  }

  void _back() => Navigator.of(context).pop(_changed);

  /// Runs a write, then re-fetches the lead (write responses carry no notes).
  Future<bool> _run(Future<String?> Function() action) async {
    final svc = context.marketingService;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    final message = await action();
    if (!mounted) return false;
    if (message == null) {
      setState(() {
        _busy = false;
        _error = svc.error;
      });
      return false;
    }
    _changed = true;
    await _load();
    if (!mounted) return false;
    setState(() {
      _busy = false;
      _notice = message.isEmpty ? null : message;
    });
    return true;
  }

  Future<void> _setStage(String stage) async {
    final lead = _lead;
    if (lead == null || _busy || stage == lead.stage) return;
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    String? reason;
    if (stage == 'lost') {
      reason = await promptForReason(
        context,
        title: t('سبب فقدان العميل', 'Why was the lead lost?'),
        hint: t('اكتب السبب باختصار', 'A short reason'),
        confirmLabel: t('تأكيد', 'Confirm'),
      );
      if (reason == null || !mounted) return;
    }
    final svc = context.marketingService;
    await _run(() async {
      final r = await svc.leadStage(lead.id, stage, reason: reason);
      return r.ok ? (r.message ?? '') : null;
    });
  }

  Future<void> _addNote() async {
    final lead = _lead;
    final body = _noteBody.text.trim();
    if (lead == null || _busy) return;
    if (body.isEmpty) {
      setState(() => _error = tr(context, ar: 'اكتب ملاحظة التواصل', en: 'Write the contact note'));
      return;
    }
    final svc = context.marketingService;
    final ok = await _run(() async {
      final r = await svc.leadNote(lead.id,
          kind: _noteKind,
          body: body,
          nextFollowUpAt: _noteFollowUp == null ? null : mkYmd(_noteFollowUp!));
      return r.ok ? (r.message ?? '') : null;
    });
    if (ok && mounted) {
      _noteBody.clear();
      setState(() => _noteFollowUp = null);
    }
  }

  Future<void> _pickNoteDate() async {
    final d = await mkPickDate(context,
        initial: _noteFollowUp, minDate: DateTime.now(),
        title: tr(context, ar: 'المتابعة القادمة', en: 'Next follow-up'));
    if (d != null && mounted) setState(() => _noteFollowUp = d);
  }

  Future<void> _linkPatient() async {
    final lead = _lead;
    if (lead == null || _busy) return;
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final patient = await mkSheet<MkPatientRef>(context, const _PatientSearchSheet());
    if (patient == null || !mounted) return;
    final ok = await showConfirmDialog(
      context,
      title: t('ربط بملف مريض', 'Link to patient file'),
      message: t(
        'ربط «${lead.name}» بملف ${patient.name}${patient.fileNumber == null ? '' : ' (${patient.fileNumber})'}؟ تتحول المرحلة إلى «تحوّل لمريض».',
        'Link «${lead.name}» to ${patient.name}${patient.fileNumber == null ? '' : ' (${patient.fileNumber})'}? The lead becomes converted.',
      ),
      confirmLabel: t('ربط', 'Link'),
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    await _run(() async {
      final r = await svc.convertLead(lead.id, patient.id);
      return r.ok ? (r.message ?? '') : null;
    });
  }

  Future<void> _edit() async {
    final lead = _lead;
    if (lead == null) return;
    final saved = await mkPush<bool>(context, _LeadForm(lead: lead));
    if (saved != true || !mounted) return;
    _changed = true;
    _load();
  }

  Future<void> _delete() async {
    final lead = _lead;
    if (lead == null || _busy) return;
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final ok = await showConfirmDialog(
      context,
      title: t('حذف العميل', 'Delete lead'),
      message: t('حذف «${lead.name}» وسجل التواصل معه نهائيًا؟',
          'Delete «${lead.name}» and its contact log for good?'),
      confirmLabel: t('حذف', 'Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    setState(() {
      _busy = true;
      _error = null;
    });
    final deleted = await svc.deleteLead(lead.id);
    if (!mounted) return;
    if (deleted) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = svc.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final lead = _lead;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: MkPage(
        title: lead?.name ?? t('عميل محتمل', 'Lead'),
        onBack: _back,
        actions: [
          if (lead != null) MkIconTap(icon: LineIconType.refresh, onTap: _busy ? null : _load),
        ],
        child: _loading
            ? const ShimmerLoading()
            : lead == null
                ? MkMessage(_error)
                : _body(lead),
      ),
    );
  }

  Widget _body(MkLead l) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final o = _options;
    final stageOptions = (o?.leadStages ?? const <MkOption>[])
        .where((s) => s.key != 'converted')
        .toList();
    final kinds = o?.leadNoteKinds.isNotEmpty == true
        ? o!.leadNoteKinds
        : [
            MkOption('note', t('ملاحظة', 'Note')),
            MkOption('call', t('اتصال', 'Call')),
            MkOption('whatsapp', t('واتساب', 'WhatsApp')),
          ];

    return ListView(
      padding: EdgeInsetsDirectional.only(bottom: ds.spacing.lg),
      children: [
        MkMessage(_error),
        MkMessage(_notice, error: false),

        // Header.
        MkSection(
          title: t('بيانات العميل', 'Lead'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (l.isOverdue) ...[
                MkPill(label: t('متأخر', 'Overdue'), color: mkRed),
                SizedBox(width: ds.spacing.xs),
              ],
              MkPill(label: l.stageLabel ?? l.stage, color: mkLeadStageColor(l.stage)),
            ],
          ),
          children: [
            if (l.phone != null) MkInfoRow(t('الهاتف', 'Phone'), l.phone!),
            if (l.sourceLabel != null) MkInfoRow(t('المصدر', 'Source'), l.sourceLabel!),
            if (l.campaign != null) MkInfoRow(t('الحملة', 'Campaign'), l.campaign!.name),
            if (l.interest != null) MkInfoRow(t('الاهتمام', 'Interest'), l.interest!),
            MkInfoRow(t('المسؤول', 'Assignee'), l.assignee?.name ?? t('غير محدد', 'Unassigned')),
            if (l.nextFollowUpAt != null)
              MkInfoRow(t('المتابعة القادمة', 'Next follow-up'), mkDateTime(l.nextFollowUpAt),
                  color: l.isOverdue ? mkRed : null),
            if (l.contactedAt != null)
              MkInfoRow(t('أول تواصل', 'First contact'), mkDateTime(l.contactedAt)),
            if (l.createdAt != null) MkInfoRow(t('أضيف', 'Added'), mkDateTime(l.createdAt)),
            if (l.stage == 'lost' && l.lostReason != null)
              MkInfoRow(t('سبب الفقدان', 'Lost reason'), l.lostReason!, color: mkRed),
            if (l.patient != null)
              MkInfoRow(
                t('ملف المريض', 'Patient file'),
                [l.patient!.name, ?l.patient!.fileNumber].join(' — '),
                color: mkGreen,
              ),
            if (l.phone != null || l.whatsappUrl != null) ...[
              SizedBox(height: ds.spacing.sm),
              Row(
                children: [
                  if (l.phone != null)
                    Expanded(
                      child: DSButton(
                        label: t('اتصال', 'Call'),
                        variant: DSButtonVariant.ghost,
                        expanded: true,
                        onPressed: () => launchUrl(Uri(scheme: 'tel', path: l.phone)),
                      ),
                    ),
                  if (l.phone != null && l.whatsappUrl != null) SizedBox(width: ds.spacing.sm),
                  if (l.whatsappUrl != null)
                    Expanded(
                      child: DSButton(
                        label: t('واتساب', 'WhatsApp'),
                        variant: DSButtonVariant.ghost,
                        expanded: true,
                        leading: DSLineIcon(
                            type: LineIconType.chat, color: ds.colors.primary, size: ds.spacing.md),
                        onPressed: () => launchUrl(Uri.parse(l.whatsappUrl!),
                            mode: LaunchMode.externalApplication),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
        SizedBox(height: ds.spacing.sm),

        // Stage (converted is set only by linking a patient file).
        if (stageOptions.isNotEmpty) ...[
          MkSection(
            title: t('المرحلة', 'Stage'),
            children: [
              MkChipRow(chips: [
                for (final s in stageOptions)
                  MkChip(
                    label: s.label,
                    selected: l.stage == s.key,
                    color: mkLeadStageColor(s.key),
                    onTap: _busy ? null : () => _setStage(s.key),
                  ),
              ]),
            ],
          ),
          SizedBox(height: ds.spacing.sm),
        ],

        // Contact log form.
        MkSection(
          title: t('تسجيل تواصل', 'Log contact'),
          children: [
            MkChipRow(chips: [
              for (final k in kinds)
                MkChip(
                  label: k.label,
                  selected: _noteKind == k.key,
                  onTap: () => setState(() => _noteKind = k.key),
                ),
            ]),
            SizedBox(height: ds.spacing.sm),
            MkTextArea(
              controller: _noteBody,
              hint: t('ماذا دار في التواصل؟', 'What was said?'),
            ),
            MkLabel(t('المتابعة القادمة (اختياري)', 'Next follow-up (optional)')),
            MkPickerField(
              value: _noteFollowUp == null ? null : mkShortDate(context, mkYmd(_noteFollowUp!)),
              placeholder: t('بدون موعد', 'No date'),
              onTap: _pickNoteDate,
              onClear: () => setState(() => _noteFollowUp = null),
            ),
            SizedBox(height: ds.spacing.sm),
            DSButton(
              label: _busy ? t('جارٍ الحفظ...', 'Saving...') : t('حفظ', 'Save'),
              expanded: true,
              onPressed: _busy ? null : _addNote,
            ),
          ],
        ),
        SizedBox(height: ds.spacing.sm),

        // Timeline, newest first (as the server sends it).
        MkSection(
          title: t('سجل التواصل', 'Contact log'),
          children: [
            if (l.notes.isEmpty)
              DSText(t('لا يوجد تواصل مسجل بعد', 'Nothing logged yet'),
                  role: DSTextRole.caption, color: ds.colors.textMuted),
            for (var i = 0; i < l.notes.length; i++) ...[
              if (i > 0)
                Container(
                  height: 1,
                  margin: EdgeInsetsDirectional.symmetric(vertical: ds.spacing.sm),
                  color: ds.colors.border,
                ),
              _NoteTile(note: l.notes[i]),
            ],
          ],
        ),
        SizedBox(height: ds.spacing.sm),

        if (l.patient == null) ...[
          DSButton(
            label: t('ربط بملف مريض', 'Link to patient file'),
            variant: DSButtonVariant.ghost,
            expanded: true,
            leading: DSLineIcon(type: LineIconType.heart, color: ds.colors.primary, size: ds.spacing.md),
            onPressed: _busy ? null : _linkPatient,
          ),
          SizedBox(height: ds.spacing.sm),
        ],
        DSButton(
          label: t('تعديل', 'Edit'),
          variant: DSButtonVariant.ghost,
          expanded: true,
          onPressed: _busy ? null : _edit,
        ),
        SizedBox(height: ds.spacing.sm),
        MkDangerButton(label: t('حذف', 'Delete'), onTap: _busy ? null : _delete),
      ],
    );
  }
}

class _NoteTile extends StatelessWidget {
  final MkLeadNote note;

  const _NoteTile({required this.note});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final n = note;
    // System-written stage changes are shown muted.
    final system = n.kind == 'stage';
    final meta = [?n.user, if (n.createdAt != null) mkDateTime(n.createdAt)].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            MkPill(
              label: n.kindLabel ?? n.kind,
              color: system ? ds.colors.textMuted : ds.colors.primary,
            ),
            SizedBox(width: ds.spacing.xs),
            Expanded(
              child: DSText(meta, role: DSTextRole.caption, color: ds.colors.textMuted, maxLines: 1),
            ),
          ],
        ),
        SizedBox(height: ds.spacing.xs / 2),
        DSText(n.body,
            role: system ? DSTextRole.caption : DSTextRole.body,
            color: system ? ds.colors.textMuted : ds.colors.textPrimary),
      ],
    );
  }
}

/// Searches patient files (≥ 2 characters, as you type) and returns the
/// chosen one.
class _PatientSearchSheet extends StatefulWidget {
  const _PatientSearchSheet();

  @override
  State<_PatientSearchSheet> createState() => _PatientSearchSheetState();
}

class _PatientSearchSheetState extends State<_PatientSearchSheet> {
  final TextEditingController _q = TextEditingController();
  Timer? _debounce;
  List<MkPatientRef> _results = const [];
  bool _searching = false;
  String? _error;

  /// The query whose results are showing (late answers are dropped).
  String _shown = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _search);
  }

  Future<void> _search() async {
    _debounce?.cancel();
    final q = _q.text.trim();
    if (q.length < 2) {
      setState(() {
        _results = const [];
        _shown = q;
        _error = null;
      });
      return;
    }
    final svc = context.marketingService;
    setState(() => _searching = true);
    final r = await svc.searchPatients(q);
    if (!mounted || _q.text.trim() != q) return;
    setState(() {
      _searching = false;
      _results = r;
      _shown = q;
      _error = svc.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        padding: EdgeInsetsDirectional.fromSTEB(ds.spacing.lg, ds.spacing.lg, ds.spacing.lg,
            ds.spacing.lg + MediaQuery.viewInsetsOf(context).bottom),
        decoration: BoxDecoration(
          color: ds.colors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(ds.radii.xLarge)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DSText(t('ربط بملف مريض', 'Link to patient file'), role: DSTextRole.title),
              SizedBox(height: ds.spacing.sm),
              PlainInput(
                controller: _q,
                hint: t('اسم المريض أو هاتفه أو رقم الملف', 'Name, phone or file number'),
                onChanged: _onChanged,
                onSubmitted: (_) => _search(),
              ),
              MkMessage(_error),
              if (_searching)
                Padding(
                  padding: EdgeInsetsDirectional.only(top: ds.spacing.sm),
                  child: DSText(t('جارٍ البحث...', 'Searching...'),
                      role: DSTextRole.caption, color: ds.colors.textMuted),
                )
              else if (_shown.length >= 2 && _results.isEmpty)
                Padding(
                  padding: EdgeInsetsDirectional.only(top: ds.spacing.sm),
                  child: DSText(t('لا توجد نتائج', 'No matches'),
                      role: DSTextRole.caption, color: ds.colors.textMuted),
                )
              else if (_shown.length < 2)
                Padding(
                  padding: EdgeInsetsDirectional.only(top: ds.spacing.sm),
                  child: DSText(t('اكتب حرفين على الأقل', 'Type at least 2 characters'),
                      role: DSTextRole.caption, color: ds.colors.textMuted),
                ),
              SizedBox(height: ds.spacing.xs),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in _results)
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(p),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: EdgeInsetsDirectional.symmetric(vertical: ds.spacing.sm),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    DSText(p.name, role: DSTextRole.body, maxLines: 1),
                                    if (p.phone != null)
                                      DSText(p.phone!,
                                          role: DSTextRole.caption,
                                          color: ds.colors.textSecondary,
                                          textDirection: TextDirection.ltr),
                                  ],
                                ),
                              ),
                              if (p.fileNumber != null)
                                MkPill(label: p.fileNumber!, color: ds.colors.primary),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== FORM ====================

/// Create ([lead] null) or edit a lead. Pops true once saved.
class _LeadForm extends StatefulWidget {
  final MkLead? lead;

  const _LeadForm({this.lead});

  @override
  State<_LeadForm> createState() => _LeadFormState();
}

class _LeadFormState extends State<_LeadForm> {
  late final TextEditingController _name = TextEditingController(text: widget.lead?.name ?? '');
  late final TextEditingController _phone = TextEditingController(text: widget.lead?.phone ?? '');
  late final TextEditingController _interest =
      TextEditingController(text: widget.lead?.interest ?? '');
  late String? _source = widget.lead?.source;
  late int? _campaignId = widget.lead?.campaign?.id;
  late int? _assigneeId = widget.lead?.assignee?.id;
  late DateTime? _followUp = mkParseDate(widget.lead?.nextFollowUpAt);
  MkOptions? _options;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final o = await context.marketingService.loadOptions();
      if (!mounted) return;
      setState(() => _options = o);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _interest.dispose();
    super.dispose();
  }

  Future<void> _pickSource() async {
    final o = _options;
    if (o == null) return;
    final k = await mkPickOption(context, tr(context, ar: 'المصدر', en: 'Source'), o.sources,
        selected: _source);
    if (k != null && mounted) setState(() => _source = k);
  }

  Future<void> _pickCampaign() async {
    final o = _options;
    if (o == null) return;
    final k = await mkPickOption(
      context,
      tr(context, ar: 'الحملة الإعلانية', en: 'Ad campaign'),
      [for (final c in o.campaigns) MkOption('${c.id}', c.name)],
      selected: _campaignId == null ? null : '$_campaignId',
    );
    if (k != null && mounted) setState(() => _campaignId = int.tryParse(k));
  }

  Future<void> _pickAssignee() async {
    final o = _options;
    if (o == null) return;
    final k = await mkPickOption(
      context,
      tr(context, ar: 'المسؤول', en: 'Assignee'),
      [for (final p in o.team) MkOption('${p.id}', p.name)],
      selected: _assigneeId == null ? null : '$_assigneeId',
    );
    if (k != null && mounted) setState(() => _assigneeId = int.tryParse(k));
  }

  Future<void> _pickDate() async {
    final d = await mkPickDate(context,
        initial: _followUp, title: tr(context, ar: 'المتابعة القادمة', en: 'Next follow-up'));
    if (d != null && mounted) setState(() => _followUp = d);
  }

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = t('اكتب اسم العميل', 'Enter the lead\'s name'));
      return;
    }
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final svc = context.marketingService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await svc.saveLead(id: widget.lead?.id, fields: {
      'name': name,
      'phone': text(_phone),
      'source': _source,
      'ad_campaign_id': _campaignId,
      'interest': text(_interest),
      'assigned_to': _assigneeId,
      'next_follow_up_at': _followUp == null ? null : mkYmd(_followUp!),
    });
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = svc.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final o = _options;
    final campaign = o?.campaigns.where((c) => c.id == _campaignId).firstOrNull?.name ??
        (widget.lead?.campaign?.id == _campaignId ? widget.lead?.campaign?.name : null);
    final assignee = o?.team.where((p) => p.id == _assigneeId).firstOrNull?.name ??
        (widget.lead?.assignee?.id == _assigneeId ? widget.lead?.assignee?.name : null);
    final source = _source == null
        ? null
        : o == null
            ? (widget.lead?.sourceLabel ?? _source)
            : MkOptions.labelOf(o.sources, _source);

    return MkPage(
      title: widget.lead == null ? t('عميل جديد', 'New lead') : t('تعديل العميل', 'Edit lead'),
      child: ListView(
        padding: EdgeInsetsDirectional.only(bottom: ds.spacing.lg),
        children: [
          MkLabel(t('الاسم *', 'Name *')),
          PlainInput(controller: _name, hint: t('اسم العميل', 'Lead name')),
          MkLabel(t('الهاتف', 'Phone')),
          PlainInput(controller: _phone, hint: '9XXXXXXX', phone: true),
          MkLabel(t('المصدر', 'Source')),
          MkPickerField(
            value: source,
            placeholder: t('اختر المصدر', 'Pick a source'),
            onTap: _pickSource,
            onClear: () => setState(() => _source = null),
          ),
          MkLabel(t('الحملة الإعلانية', 'Ad campaign')),
          MkPickerField(
            value: campaign,
            placeholder: t('بدون حملة', 'No campaign'),
            onTap: _pickCampaign,
            onClear: () => setState(() => _campaignId = null),
          ),
          MkLabel(t('الاهتمام', 'Interest')),
          PlainInput(controller: _interest, hint: t('مثال: تنظيف أسنان', 'e.g. teeth cleaning')),
          MkLabel(t('المسؤول', 'Assignee')),
          MkPickerField(
            value: assignee,
            placeholder: t('غير محدد', 'Unassigned'),
            onTap: _pickAssignee,
            onClear: () => setState(() => _assigneeId = null),
          ),
          MkLabel(t('المتابعة القادمة', 'Next follow-up')),
          MkPickerField(
            value: _followUp == null ? null : mkShortDate(context, mkYmd(_followUp!)),
            placeholder: t('بدون موعد', 'No date'),
            onTap: _pickDate,
            onClear: () => setState(() => _followUp = null),
          ),
          SizedBox(height: ds.spacing.md),
          MkMessage(_error),
          DSButton(
            label: _saving ? t('جارٍ الحفظ...', 'Saving...') : t('حفظ', 'Save'),
            size: DSButtonSize.large,
            expanded: true,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}
