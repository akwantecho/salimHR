import 'package:flutter/widgets.dart';

import '../../../design_system/components/line_icons.dart';
import '../../../design_system/ds_provider.dart';
import '../../../design_system/primitives/ds_button.dart';
import '../../../design_system/primitives/ds_card.dart';
import '../../../design_system/primitives/ds_text.dart';
import '../../../models/marketing.dart';
import '../../../services/api_provider.dart';
import '../../../services/marketing_service.dart';
import '../../../utils/numeric.dart';
import '../../i18n.dart';
import '../../ui/blocks.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/plain_input.dart';
import '../../widgets/reason_prompt.dart';
import 'mk_common.dart';

// Marketing «more» sections, each a pushed page: the idea bank, the monthly
// marketing budget (officer drafts lines → admin approves → draft expenses)
// and the occasions / important days list. [mkAddOccasion] is public so the
// content calendar can add an occasion on a tapped day.

// ==================== helpers ====================

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// "120" for whole numbers, "120.5" otherwise — for prefilling amount fields.
String _numText(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

/// Parses an amount typed on any keyboard (Arabic-Indic digits included).
num? _parseAmount(String s) => num.tryParse(normalizeNumeric(s));

String? _trimOrNull(String s) {
  final v = s.trim();
  return v.isEmpty ? null : v;
}

/// Form frame: scrolling fields, an error line and a full-width save button.
class _FormPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final String saveLabel;
  final bool saving;
  final String? error;
  final VoidCallback onSave;

  const _FormPage({
    required this.title,
    required this.children,
    required this.saveLabel,
    required this.saving,
    required this.error,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return MkPage(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(children: children),
          ),
          MkMessage(error),
          SizedBox(height: ds.spacing.xs),
          DSButton(
            label: saving ? tr(context, ar: 'جارٍ الحفظ...', en: 'Saving...') : saveLabel,
            onPressed: saving ? null : onSave,
            expanded: true,
            size: DSButtonSize.large,
          ),
        ],
      ),
    );
  }
}

// ==================== IDEA BANK ====================

/// «بنك الأفكار» — ready-made and own ideas by type (posts/stories/reels/
/// tweets) and season; any idea can be put on the content calendar.
class MkIdeasScreen extends StatefulWidget {
  const MkIdeasScreen({super.key});

  @override
  State<MkIdeasScreen> createState() => _MkIdeasScreenState();
}

class _MkIdeasScreenState extends State<MkIdeasScreen> {
  MkOptions? _options;
  String? _type;
  String? _season;
  List<MkIdea>? _ideas;
  bool _loading = true;
  String? _error;
  String? _notice;

  MkIdeaType? get _typeObj => _options?.ideaTypes.where((x) => x.key == _type).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  // Options first (the type tabs come from them), then the list.
  Future<void> _init() async {
    final svc = context.marketingService;
    final o = await svc.loadOptions();
    if (!mounted) return;
    if (o == null) {
      setState(() {
        _loading = false;
        _error = svc.error;
      });
      return;
    }
    setState(() {
      _options = o;
      _type = o.ideaTypes.firstOrNull?.key;
    });
    await _load();
  }

  Future<void> _load() async {
    final svc = context.marketingService;
    setState(() => _loading = true);
    final list = await svc.ideas(type: _type, season: _season);
    if (!mounted) return;
    setState(() {
      _ideas = list;
      _error = list == null ? svc.error : null;
      _loading = false;
    });
  }

  void _setFilter({String? type, String? season, bool clearSeason = false}) {
    setState(() {
      if (type != null) _type = type;
      if (season != null || clearSeason) _season = season;
      _notice = null;
    });
    _load();
  }

  Future<void> _schedule(MkIdea idea) async {
    final options = _options;
    if (options == null) return;
    final msg = await mkPush<String>(context, _ScheduleIdeaPage(idea: idea, platforms: options.platforms));
    if (!mounted || msg == null) return;
    setState(() => _notice = msg);
    _load(); // used_count went up
  }

  Future<void> _delete(MkIdea idea) async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final ok = await showConfirmDialog(
      context,
      title: t('حذف الفكرة', 'Delete idea'),
      message: t('حذف «${idea.title}» من بنك الأفكار؟', 'Delete «${idea.title}» from the idea bank?'),
      confirmLabel: t('حذف', 'Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    final done = await svc.deleteIdea(idea.id);
    if (!mounted) return;
    if (done) {
      setState(() {
        _notice = t('حُذفت الفكرة', 'Idea deleted');
        _error = null;
      });
      _load();
    } else {
      setState(() {
        _error = svc.error;
        _notice = null;
      });
    }
  }

  Future<void> _add() async {
    final options = _options;
    final type = _typeObj;
    if (options == null || type == null) return;
    final msg = await mkPush<String>(context, _IdeaFormPage(options: options, type: type));
    if (!mounted || msg == null) return;
    setState(() => _notice = msg);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final options = _options;
    final ideas = _ideas;

    Widget list;
    if (_loading && ideas == null) {
      list = const ShimmerLoading();
    } else if (ideas == null) {
      list = const SizedBox.shrink(); // error shown above
    } else if (ideas.isEmpty) {
      list = Center(
        child: DSText(t('لا توجد أفكار هنا بعد', 'No ideas here yet'),
            role: DSTextRole.body, color: ds.colors.textMuted),
      );
    } else {
      list = ListView.separated(
        itemCount: ideas.length,
        separatorBuilder: (_, _) => SizedBox(height: ds.spacing.sm),
        itemBuilder: (_, i) => _IdeaCard(
          idea: ideas[i],
          onSchedule: () => _schedule(ideas[i]),
          onDelete: ideas[i].builtIn ? null : () => _delete(ideas[i]),
        ),
      );
    }

    return MkPage(
      title: t('بنك الأفكار', 'Idea Bank'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (options != null) ...[
            // Type tabs.
            MkChipRow(chips: [
              for (final ty in options.ideaTypes)
                MkChip(
                  label: ty.label,
                  selected: _type == ty.key,
                  onTap: () => _setFilter(type: ty.key),
                ),
            ]),
            SizedBox(height: ds.spacing.xs),
            // Season filter.
            MkChipRow(chips: [
              MkChip(
                label: t('الكل', 'All'),
                selected: _season == null,
                color: ds.colors.secondary,
                onTap: () => _setFilter(clearSeason: true),
              ),
              for (final s in options.ideaSeasons)
                MkChip(
                  label: s.label,
                  selected: _season == s.key,
                  color: ds.colors.secondary,
                  onTap: () => _setFilter(season: s.key),
                ),
            ]),
            SizedBox(height: ds.spacing.sm),
            DSButton(
              label: t('فكرة جديدة', 'New idea'),
              variant: DSButtonVariant.ghost,
              expanded: true,
              leading: DSLineIcon(type: LineIconType.plus, color: ds.colors.primary, size: ds.spacing.md),
              onPressed: _typeObj == null ? null : _add,
            ),
          ],
          MkMessage(_notice, error: false),
          MkMessage(_error),
          SizedBox(height: ds.spacing.xs),
          Expanded(child: list),
        ],
      ),
    );
  }
}

class _IdeaCard extends StatelessWidget {
  final MkIdea idea;
  final VoidCallback onSchedule;
  final VoidCallback? onDelete;

  const _IdeaCard({required this.idea, required this.onSchedule, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: DSText(idea.title, role: DSTextRole.title)),
              if (idea.builtIn) MkPill(label: t('جاهزة', 'Ready-made'), color: mkGreen),
            ],
          ),
          if (idea.body != null) ...[
            SizedBox(height: ds.spacing.xs),
            DSText(idea.body!, role: DSTextRole.body, color: ds.colors.textSecondary),
          ],
          SizedBox(height: ds.spacing.sm),
          Wrap(
            spacing: ds.spacing.xs,
            runSpacing: ds.spacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (idea.seasonLabel != null) MkPill(label: idea.seasonLabel!, color: ds.colors.secondary),
              if (idea.formatLabel != null) MkPill(label: idea.formatLabel!, color: ds.colors.primary),
              if (idea.usedCount > 0)
                DSText(t('استُخدمت ${idea.usedCount} مرة', 'Used ${idea.usedCount}×'),
                    role: DSTextRole.caption, color: ds.colors.textMuted),
            ],
          ),
          SizedBox(height: ds.spacing.sm),
          Row(
            children: [
              Expanded(
                child: DSButton(
                  label: t('أضف للتقويم', 'Add to calendar'),
                  variant: DSButtonVariant.ghost,
                  leading: DSLineIcon(type: LineIconType.calendar, color: ds.colors.primary, size: ds.spacing.md),
                  onPressed: onSchedule,
                ),
              ),
              if (onDelete != null) ...[
                SizedBox(width: ds.spacing.xs),
                MkIconTap(icon: LineIconType.trash, color: mkRed, onTap: onDelete),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Publish date + platform for putting an idea on the calendar. Pops with
/// the server's message on success.
class _ScheduleIdeaPage extends StatefulWidget {
  final MkIdea idea;
  final List<MkOption> platforms;

  const _ScheduleIdeaPage({required this.idea, required this.platforms});

  @override
  State<_ScheduleIdeaPage> createState() => _ScheduleIdeaPageState();
}

class _ScheduleIdeaPageState extends State<_ScheduleIdeaPage> {
  DateTime? _date;
  late String? _platform =
      widget.idea.type == 'tweets' && widget.platforms.any((p) => p.key == 'x') ? 'x' : null;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final date = _date;
    final platform = _platform;
    if (date == null || platform == null) {
      setState(() => _error = t('اختر تاريخ النشر والمنصة', 'Pick the publish date and platform'));
      return;
    }
    final svc = context.marketingService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await svc.scheduleIdea(widget.idea.id, date: mkYmd(date), platform: platform);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r.message ?? t('أُضيفت الفكرة للتقويم', 'Added to the calendar'));
    } else {
      setState(() {
        _saving = false;
        _error = svc.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _FormPage(
      title: t('أضف للتقويم', 'Add to calendar'),
      saveLabel: t('أضف للتقويم', 'Add to calendar'),
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        DSText(widget.idea.title, role: DSTextRole.title),
        MkLabel(t('تاريخ النشر *', 'Publish date *')),
        MkPickerField(
          value: _date == null ? null : mkShortDate(context, mkYmd(_date!)),
          placeholder: t('اختر التاريخ', 'Pick a date'),
          onTap: () async {
            final d = await mkPickDate(context, initial: _date, minDate: _today());
            if (d != null && mounted) setState(() => _date = d);
          },
        ),
        MkLabel(t('المنصة *', 'Platform *')),
        MkPickerField(
          value: _platform == null ? null : MkOptions.labelOf(widget.platforms, _platform),
          placeholder: t('اختر المنصة', 'Pick a platform'),
          onTap: () async {
            final p = await mkPickOption(context, t('المنصة', 'Platform'), widget.platforms,
                selected: _platform);
            if (p != null && mounted) setState(() => _platform = p);
          },
        ),
      ],
    );
  }
}

/// New own idea in the current type tab. Pops with the server's message.
class _IdeaFormPage extends StatefulWidget {
  final MkOptions options;
  final MkIdeaType type;

  const _IdeaFormPage({required this.options, required this.type});

  @override
  State<_IdeaFormPage> createState() => _IdeaFormPageState();
}

class _IdeaFormPageState extends State<_IdeaFormPage> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String? _season;
  late final List<MkOption> _formats = [
    for (final f in widget.type.formats) MkOption(f, MkOptions.labelOf(widget.options.formats, f)),
  ];
  // A type with a single format needs no choice.
  late String? _format = _formats.length == 1 ? _formats.first.key : null;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final title = _title.text.trim();
    final season = _season;
    final format = _format;
    if (title.isEmpty || season == null || format == null) {
      setState(() => _error = t('العنوان والموسم والشكل مطلوبة', 'Title, season and format are required'));
      return;
    }
    final svc = context.marketingService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await svc.addIdea(title: title, body: _trimOrNull(_body.text), season: season, format: format);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r.message ?? t('أُضيفت الفكرة', 'Idea added'));
    } else {
      setState(() {
        _saving = false;
        _error = svc.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _FormPage(
      title: '${t('فكرة جديدة', 'New idea')} · ${widget.type.label}',
      saveLabel: t('حفظ الفكرة', 'Save idea'),
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        MkLabel(t('العنوان *', 'Title *')),
        PlainInput(controller: _title, hint: t('عنوان الفكرة', 'Idea title')),
        MkLabel(t('التفاصيل', 'Details')),
        MkTextArea(controller: _body, hint: t('اكتب الفكرة بالتفصيل (اختياري)', 'Describe the idea (optional)')),
        MkLabel(t('الموسم *', 'Season *')),
        MkPickerField(
          value: _season == null ? null : MkOptions.labelOf(widget.options.ideaSeasons, _season),
          placeholder: t('اختر الموسم', 'Pick a season'),
          onTap: () async {
            final s = await mkPickOption(context, t('الموسم', 'Season'), widget.options.ideaSeasons,
                selected: _season);
            if (s != null && mounted) setState(() => _season = s);
          },
        ),
        MkLabel(t('الشكل *', 'Format *')),
        MkPickerField(
          value: _format == null ? null : MkOptions.labelOf(_formats, _format),
          placeholder: t('اختر الشكل', 'Pick a format'),
          onTap: () async {
            final f = await mkPickOption(context, t('الشكل', 'Format'), _formats, selected: _format);
            if (f != null && mounted) setState(() => _format = f);
          },
        ),
      ],
    );
  }
}

// ==================== BUDGET ====================

Color _budgetStatusColor(String status) {
  switch (status) {
    case 'submitted':
      return const Color(0xFFF59E0B);
    case 'returned':
      return mkRed;
    case 'approved':
      return mkGreen;
    default:
      return const Color(0xFF3B82F6);
  }
}

String _budgetStatusFallback(BuildContext context, String status) {
  String t(String ar, String en) => tr(context, ar: ar, en: en);
  switch (status) {
    case 'submitted':
      return t('بانتظار الموافقة', 'Awaiting approval');
    case 'returned':
      return t('مُرجعة', 'Returned');
    case 'approved':
      return t('معتمدة', 'Approved');
    default:
      return t('مفتوحة', 'Open');
  }
}

/// «ميزانية التسويق الشهرية» — the admin sets the month's sum, the officer
/// splits it into lines and sends it; the admin returns it with a note or
/// approves it (its lines become draft expenses). Every write answers with
/// the whole new state, which replaces the screen's.
class MkBudgetScreen extends StatefulWidget {
  final DateTime? month;

  const MkBudgetScreen({super.key, this.month});

  @override
  State<MkBudgetScreen> createState() => _MkBudgetScreenState();
}

class _MkBudgetScreenState extends State<MkBudgetScreen> {
  late DateTime _month = DateTime(
    (widget.month ?? DateTime.now()).year,
    (widget.month ?? DateTime.now()).month,
  );
  MkBudgetState? _state;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final svc = context.marketingService;
    setState(() => _loading = true);
    final s = await svc.budget(mkMonthKey(_month));
    if (!mounted) return;
    setState(() {
      _state = s;
      _error = s == null ? svc.error : null;
      _loading = false;
    });
  }

  void _setMonth(DateTime m) {
    setState(() {
      _month = m;
      _state = null;
      _notice = null;
    });
    _load();
  }

  /// Takes a write's result: new state + green message, or the red error.
  void _apply(MkResult<MkBudgetState> r) {
    final svc = context.marketingService;
    setState(() {
      _busy = false;
      if (r.ok) {
        _state = r.data;
        _notice = r.message;
        _error = null;
      } else {
        _error = svc.error;
        _notice = null;
      }
    });
  }

  Future<void> _run(Future<MkResult<MkBudgetState>> Function() call) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    final r = await call();
    if (!mounted) return;
    _apply(r);
  }

  /// Form pages do the write themselves and pop with its result.
  Future<void> _fromForm(Widget page) async {
    final r = await mkPush<MkResult<MkBudgetState>>(context, page);
    if (!mounted || r == null) return;
    _apply(r);
  }

  Future<void> _editAmount(MkBudget? b) => _fromForm(_BudgetAmountPage(
        month: mkMonthKey(_month),
        monthName: mkMonthName(context, _month),
        amount: b?.amount,
        notes: b?.notes,
      ));

  Future<void> _editItem(MkBudget b, [MkBudgetItem? item]) async {
    final svc = context.marketingService;
    final options = await svc.loadOptions();
    if (!mounted) return;
    await _fromForm(_BudgetItemPage(budgetId: b.id, item: item, kinds: options?.budgetKinds ?? const []));
  }

  Future<void> _deleteItem(MkBudgetItem item) async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final ok = await showConfirmDialog(
      context,
      title: t('حذف البند', 'Delete line'),
      message: t('حذف «${item.title}» من الميزانية؟', 'Delete «${item.title}» from the budget?'),
      confirmLabel: t('حذف', 'Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    await _run(() => svc.deleteBudgetItem(item.id));
  }

  Future<void> _submit(MkBudget b) async {
    final svc = context.marketingService;
    await _run(() => svc.submitBudget(b.id));
  }

  Future<void> _return(MkBudget b) async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final note = await promptForReason(
      context,
      title: t('إرجاع الميزانية', 'Return the budget'),
      hint: t('ما المطلوب تعديله؟', 'What needs changing?'),
      confirmLabel: t('إرجاع', 'Return'),
    );
    if (note == null || !mounted) return;
    final svc = context.marketingService;
    await _run(() => svc.returnBudget(b.id, note));
  }

  // Approve: pick the expense category the lines go into, then confirm.
  Future<void> _approve(MkBudget b, MkBudgetState s) async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    if (s.expenseCategories.isEmpty) {
      setState(() => _error = t('لا توجد فئات مصروفات — أضف فئة أولاً', 'No expense categories — add one first'));
      return;
    }
    final picked = await mkPickOption(
      context,
      t('فئة المصروفات', 'Expense category'),
      [for (final c in s.expenseCategories) MkOption('${c.id}', c.name)],
      selected: s.defaultExpenseCategoryId?.toString(),
    );
    if (picked == null || !mounted) return;
    final category = s.expenseCategories.firstWhere((c) => '${c.id}' == picked);
    final ok = await showConfirmDialog(
      context,
      title: t('اعتماد الميزانية', 'Approve the budget'),
      message: t(
        'سيتم اعتماد ميزانية ${mkMonthName(context, _month)} وتحويل بنودها إلى مصروفات (مسودة) في فئة «${category.name}».',
        'The ${mkMonthName(context, _month)} budget will be approved and its lines become draft expenses in «${category.name}».',
      ),
      confirmLabel: t('اعتماد', 'Approve'),
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    await _run(() => svc.approveBudget(b.id, category.id));
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final s = _state;

    return MkPage(
      title: t('ميزانية التسويق', 'Marketing Budget'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MkMonthSwitcher(month: _month, onChanged: _setMonth),
          SizedBox(height: ds.spacing.sm),
          Expanded(
            child: _loading && s == null
                ? const ShimmerLoading()
                : ListView(
                    children: [
                      MkMessage(_notice, error: false),
                      MkMessage(_error),
                      if (s != null) ...(s.budget == null ? _noBudget(s) : _withBudget(s, s.budget!)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _noBudget(MkBudgetState s) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return [
      MkSection(
        children: [
          DSText(
            s.isAdmin
                ? t('ما انحددت ميزانية هذا الشهر بعد.', 'No budget has been set for this month yet.')
                : t('ما انحددت ميزانية هذا الشهر بعد — الأدمن يحددها',
                    'No budget for this month yet — the admin sets it'),
            role: DSTextRole.body,
            color: ds.colors.textSecondary,
          ),
          if (s.isAdmin) ...[
            SizedBox(height: ds.spacing.sm),
            DSButton(
              label: t('تحديد الميزانية', 'Set the budget'),
              expanded: true,
              onPressed: _busy ? null : () => _editAmount(null),
            ),
          ],
        ],
      ),
    ];
  }

  List<Widget> _withBudget(MkBudgetState s, MkBudget b) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final statusColor = _budgetStatusColor(b.status);
    final over = b.allocated > b.amount;
    final approved = b.status == 'approved';
    return [
      Row(
        children: [
          Expanded(
            child: MkStat(title: t('المبلغ', 'Amount'), value: mkMoney(context, b.amount), color: ds.colors.primary),
          ),
          SizedBox(width: ds.spacing.xs),
          Expanded(
            child: MkStat(
              title: t('الموزّع', 'Allocated'),
              value: mkMoney(context, b.allocated),
              color: over ? mkRed : const Color(0xFF6366F1),
            ),
          ),
          SizedBox(width: ds.spacing.xs),
          Expanded(
            child: MkStat(
              title: t('المتبقي', 'Remaining'),
              value: mkMoney(context, b.remaining),
              color: b.remaining < 0 ? mkRed : mkGreen,
            ),
          ),
        ],
      ),
      SizedBox(height: ds.spacing.sm),
      MkSection(
        children: [
          Row(
            children: [
              MkPill(label: b.statusLabel ?? _budgetStatusFallback(context, b.status), color: statusColor),
              const Spacer(),
              DSText(
                b.amount > 0 ? '${(b.allocated / b.amount * 100).round()}%' : '-',
                role: DSTextRole.caption,
                color: ds.colors.textSecondary,
              ),
            ],
          ),
          SizedBox(height: ds.spacing.sm),
          MkProgressBar(
            value: b.amount > 0 ? (b.allocated / b.amount).toDouble() : 0,
            color: over ? mkRed : statusColor,
          ),
          if (b.notes != null) ...[
            SizedBox(height: ds.spacing.sm),
            DSText(b.notes!, role: DSTextRole.body, color: ds.colors.textSecondary),
          ],
          if (b.returnNote != null) ...[
            SizedBox(height: ds.spacing.sm),
            DSText(t('ملاحظة الأدمن: ${b.returnNote}', 'Admin note: ${b.returnNote}'),
                role: DSTextRole.body, color: mkRed),
          ],
          if (b.submittedBy != null || b.approvedBy != null) SizedBox(height: ds.spacing.sm),
          if (b.submittedBy != null)
            MkInfoRow(t('أرسلها', 'Submitted by'),
                [b.submittedBy!, if (b.submittedAt != null) mkDateTime(b.submittedAt)].join(' · ')),
          if (b.approvedBy != null)
            MkInfoRow(t('اعتمدها', 'Approved by'),
                [b.approvedBy!, if (b.approvedAt != null) mkDateTime(b.approvedAt)].join(' · ')),
        ],
      ),
      SizedBox(height: ds.spacing.sm),
      MkSection(
        title: t('البنود', 'Lines'),
        children: [
          if (b.items.isEmpty)
            DSText(t('لا توجد بنود بعد', 'No lines yet'), role: DSTextRole.body, color: ds.colors.textMuted),
          for (var i = 0; i < b.items.length; i++) ...[
            if (i > 0)
              Container(
                height: 1,
                margin: EdgeInsetsDirectional.symmetric(vertical: ds.spacing.sm),
                color: ds.colors.border,
              ),
            _BudgetItemRow(
              item: b.items[i],
              showExpense: approved,
              onTap: b.canEdit && !_busy ? () => _editItem(b, b.items[i]) : null,
              onDelete: b.canEdit && !_busy ? () => _deleteItem(b.items[i]) : null,
            ),
          ],
          if (b.canEdit) ...[
            SizedBox(height: ds.spacing.sm),
            DSButton(
              label: t('بند', 'Line'),
              variant: DSButtonVariant.ghost,
              expanded: true,
              leading: DSLineIcon(type: LineIconType.plus, color: ds.colors.primary, size: ds.spacing.md),
              onPressed: _busy ? null : () => _editItem(b),
            ),
          ],
        ],
      ),
      SizedBox(height: ds.spacing.md),
      if (b.canSubmit) ...[
        DSButton(
          label: t('إرسال للموافقة', 'Send for approval'),
          expanded: true,
          size: DSButtonSize.large,
          leading: const DSLineIcon(type: LineIconType.send, color: Color(0xFFFFFFFF)),
          onPressed: _busy ? null : () => _submit(b),
        ),
        SizedBox(height: ds.spacing.sm),
      ],
      if (b.canApprove) ...[
        DSButton(
          label: t('اعتماد', 'Approve'),
          expanded: true,
          size: DSButtonSize.large,
          leading: const DSLineIcon(type: LineIconType.check, color: Color(0xFFFFFFFF)),
          onPressed: _busy ? null : () => _approve(b, s),
        ),
        SizedBox(height: ds.spacing.sm),
      ],
      if (b.canReturn) ...[
        MkDangerButton(label: t('إرجاع بملاحظة', 'Return with a note'), onTap: _busy ? null : () => _return(b)),
        SizedBox(height: ds.spacing.sm),
      ],
      if (s.isAdmin && !approved) ...[
        DSButton(
          label: t('تعديل المبلغ', 'Change the amount'),
          variant: DSButtonVariant.ghost,
          expanded: true,
          onPressed: _busy ? null : () => _editAmount(b),
        ),
        SizedBox(height: ds.spacing.sm),
      ],
    ];
  }
}

class _BudgetItemRow extends StatelessWidget {
  final MkBudgetItem item;
  final bool showExpense;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const _BudgetItemRow({required this.item, required this.showExpense, this.onTap, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final kinds = context.marketingService.options?.budgetKinds ?? const <MkOption>[];
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: DSText(item.title, role: DSTextRole.label)),
                    DSText(mkMoney(context, item.amount), role: DSTextRole.label, color: ds.colors.primary),
                  ],
                ),
                SizedBox(height: ds.spacing.xs / 2),
                Wrap(
                  spacing: ds.spacing.xs,
                  runSpacing: ds.spacing.xs / 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    MkPill(label: item.kindLabel ?? MkOptions.labelOf(kinds, item.kind), color: ds.colors.secondary),
                    if (item.vendor != null)
                      DSText(item.vendor!, role: DSTextRole.caption, color: ds.colors.textSecondary),
                    if (item.plannedOn != null)
                      DSText(mkShortDate(context, item.plannedOn), role: DSTextRole.caption, color: ds.colors.textMuted),
                  ],
                ),
                if (item.notes != null) ...[
                  SizedBox(height: ds.spacing.xs / 2),
                  DSText(item.notes!, role: DSTextRole.caption, color: ds.colors.textSecondary),
                ],
                if (showExpense && item.expenseId != null) ...[
                  SizedBox(height: ds.spacing.xs / 2),
                  Row(
                    children: [
                      DSText(t('مصروف #${item.expenseId}', 'Expense #${item.expenseId}'),
                          role: DSTextRole.caption, color: ds.colors.textSecondary),
                      if (item.expensePosted) ...[
                        SizedBox(width: ds.spacing.xs),
                        MkPill(label: t('مرحّل', 'Posted'), color: mkGreen),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (onDelete != null) ...[
            SizedBox(width: ds.spacing.xs),
            MkIconTap(icon: LineIconType.trash, color: mkRed, onTap: onDelete),
          ],
        ],
      ),
    );
  }
}

/// Admin: set / change the month's sum. Pops with the write's result.
class _BudgetAmountPage extends StatefulWidget {
  final String month;
  final String monthName;
  final num? amount;
  final String? notes;

  const _BudgetAmountPage({required this.month, required this.monthName, this.amount, this.notes});

  @override
  State<_BudgetAmountPage> createState() => _BudgetAmountPageState();
}

class _BudgetAmountPageState extends State<_BudgetAmountPage> {
  late final _amount = TextEditingController(text: widget.amount == null ? '' : _numText(widget.amount!));
  late final _notes = TextEditingController(text: widget.notes ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final amount = _parseAmount(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = t('أدخل مبلغاً صحيحاً', 'Enter a valid amount'));
      return;
    }
    final svc = context.marketingService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await svc.setBudgetAmount(widget.month, amount, notes: _trimOrNull(_notes.text));
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _saving = false;
        _error = svc.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _FormPage(
      title: widget.amount == null ? t('تحديد الميزانية', 'Set the budget') : t('تعديل المبلغ', 'Change the amount'),
      saveLabel: t('حفظ', 'Save'),
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        DSText(widget.monthName, role: DSTextRole.title),
        MkLabel(t('المبلغ *', 'Amount *')),
        PlainInput(controller: _amount, hint: '0.000', number: true),
        MkLabel(t('ملاحظات', 'Notes')),
        MkTextArea(controller: _notes, hint: t('اختياري', 'Optional')),
      ],
    );
  }
}

/// Add / edit a budget line. Pops with the write's result.
class _BudgetItemPage extends StatefulWidget {
  final int budgetId;
  final MkBudgetItem? item;
  final List<MkOption> kinds;

  const _BudgetItemPage({required this.budgetId, this.item, required this.kinds});

  @override
  State<_BudgetItemPage> createState() => _BudgetItemPageState();
}

class _BudgetItemPageState extends State<_BudgetItemPage> {
  late final _title = TextEditingController(text: widget.item?.title ?? '');
  late final _amount =
      TextEditingController(text: widget.item == null ? '' : _numText(widget.item!.amount));
  late final _vendor = TextEditingController(text: widget.item?.vendor ?? '');
  late final _notes = TextEditingController(text: widget.item?.notes ?? '');
  late String? _kind = widget.item?.kind;
  late DateTime? _plannedOn = mkParseDate(widget.item?.plannedOn);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _vendor.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final title = _title.text.trim();
    final amount = _parseAmount(_amount.text);
    final kind = _kind;
    if (title.isEmpty || kind == null) {
      setState(() => _error = t('العنوان والنوع مطلوبة', 'Title and kind are required'));
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = t('أدخل مبلغاً صحيحاً', 'Enter a valid amount'));
      return;
    }
    final svc = context.marketingService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await svc.saveBudgetItem(
      budgetId: widget.budgetId,
      itemId: widget.item?.id,
      fields: {
        'title': title,
        'kind': kind,
        'amount': amount,
        'vendor': _trimOrNull(_vendor.text),
        'planned_on': _plannedOn == null ? null : mkYmd(_plannedOn!),
        'notes': _trimOrNull(_notes.text),
      },
    );
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
    } else {
      setState(() {
        _saving = false;
        _error = svc.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return _FormPage(
      title: widget.item == null ? t('بند جديد', 'New line') : t('تعديل البند', 'Edit line'),
      saveLabel: t('حفظ', 'Save'),
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        MkLabel(t('العنوان *', 'Title *')),
        PlainInput(controller: _title, hint: t('مثال: إعلان إنستغرام', 'e.g. Instagram ad')),
        MkLabel(t('النوع *', 'Kind *')),
        MkPickerField(
          value: _kind == null ? null : MkOptions.labelOf(widget.kinds, _kind),
          placeholder: t('اختر النوع', 'Pick a kind'),
          onTap: () async {
            final k = await mkPickOption(context, t('النوع', 'Kind'), widget.kinds, selected: _kind);
            if (k != null && mounted) setState(() => _kind = k);
          },
        ),
        MkLabel(t('المبلغ *', 'Amount *')),
        PlainInput(controller: _amount, hint: '0.000', number: true),
        MkLabel(t('الجهة / المورد', 'Vendor')),
        PlainInput(controller: _vendor, hint: t('اختياري', 'Optional')),
        MkLabel(t('التاريخ المخطط', 'Planned on')),
        MkPickerField(
          value: _plannedOn == null ? null : mkShortDate(context, mkYmd(_plannedOn!)),
          placeholder: t('اختياري', 'Optional'),
          onTap: () async {
            final d = await mkPickDate(context, initial: _plannedOn);
            if (d != null && mounted) setState(() => _plannedOn = d);
          },
          onClear: () => setState(() => _plannedOn = null),
        ),
        MkLabel(t('ملاحظات', 'Notes')),
        MkTextArea(controller: _notes, hint: t('اختياري', 'Optional')),
      ],
    );
  }
}

// ==================== OCCASIONS ====================

/// Consecutive per-day entries of one occasion, shown as one row.
class _OccasionGroup {
  final MkOccasion first;
  String lastDate;

  _OccasionGroup(this.first) : lastDate = first.date;
}

/// «المناسبات والأيام المهمة» — the month's holidays, national/religious/
/// health days and own occasions.
class MkOccasionsScreen extends StatefulWidget {
  final DateTime? month;

  const MkOccasionsScreen({super.key, this.month});

  @override
  State<MkOccasionsScreen> createState() => _MkOccasionsScreenState();
}

class _MkOccasionsScreenState extends State<MkOccasionsScreen> {
  late DateTime _month = DateTime(
    (widget.month ?? DateTime.now()).year,
    (widget.month ?? DateTime.now()).month,
  );
  List<MkOccasion>? _items;
  bool _loading = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final svc = context.marketingService;
    setState(() => _loading = true);
    final list = await svc.occasions(mkMonthKey(_month));
    if (!mounted) return;
    setState(() {
      _items = list;
      _error = list == null ? svc.error : null;
      _loading = false;
    });
  }

  void _setMonth(DateTime m) {
    setState(() {
      _month = m;
      _items = null;
      _notice = null;
    });
    _load();
  }

  // The server sends one entry per day; fold runs of the same id together.
  List<_OccasionGroup> _groups(List<MkOccasion> items) {
    final out = <_OccasionGroup>[];
    for (final o in items) {
      if (out.isNotEmpty && out.last.first.id == o.id) {
        out.last.lastDate = o.date;
      } else {
        out.add(_OccasionGroup(o));
      }
    }
    return out;
  }

  Future<void> _add() async {
    // Prefill today when viewing this month, else the month's first day.
    final today = _today();
    final viewingNow = today.year == _month.year && today.month == _month.month;
    final msg = await _pushOccasionForm(context, date: viewingNow ? today : _month);
    if (!mounted || msg == null) return;
    setState(() => _notice = msg);
    _load();
  }

  Future<void> _delete(MkOccasion o) async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final ok = await showConfirmDialog(
      context,
      title: t('حذف المناسبة', 'Delete occasion'),
      message: t('حذف «${o.title}»؟', 'Delete «${o.title}»?'),
      confirmLabel: t('حذف', 'Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    final done = await svc.deleteOccasion(o.id);
    if (!mounted) return;
    if (done) {
      setState(() {
        _notice = t('حُذفت المناسبة', 'Occasion deleted');
        _error = null;
      });
      _load();
    } else {
      setState(() {
        _error = svc.error;
        _notice = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final items = _items;

    Widget list;
    if (_loading && items == null) {
      list = const ShimmerLoading();
    } else if (items == null) {
      list = const SizedBox.shrink(); // error shown above
    } else if (items.isEmpty) {
      list = Center(
        child: DSText(t('لا توجد مناسبات هذا الشهر', 'No occasions this month'),
            role: DSTextRole.body, color: ds.colors.textMuted),
      );
    } else {
      final groups = _groups(items);
      list = ListView.separated(
        itemCount: groups.length,
        separatorBuilder: (_, _) => SizedBox(height: ds.spacing.sm),
        itemBuilder: (_, i) => _OccasionCard(group: groups[i], onDelete: () => _delete(groups[i].first)),
      );
    }

    return MkPage(
      title: t('المناسبات والأيام المهمة', 'Occasions & Key Days'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MkMonthSwitcher(month: _month, onChanged: _setMonth),
          SizedBox(height: ds.spacing.sm),
          DSButton(
            label: t('مناسبة', 'Occasion'),
            variant: DSButtonVariant.ghost,
            expanded: true,
            leading: DSLineIcon(type: LineIconType.plus, color: ds.colors.primary, size: ds.spacing.md),
            onPressed: _add,
          ),
          MkMessage(_notice, error: false),
          MkMessage(_error),
          SizedBox(height: ds.spacing.xs),
          Expanded(child: list),
        ],
      ),
    );
  }
}

class _OccasionCard extends StatelessWidget {
  final _OccasionGroup group;
  final VoidCallback onDelete;

  const _OccasionCard({required this.group, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final o = group.first;
    final color = mkOccasionColor(o.kind);
    final range = group.lastDate == o.date
        ? mkShortDate(context, o.date)
        : '${mkShortDate(context, o.date)} – ${mkShortDate(context, group.lastDate)}';
    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Kind colour stripe.
          Container(
            width: 4,
            height: 40,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(ds.radii.pill)),
          ),
          SizedBox(width: ds.spacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DSText(o.title, role: DSTextRole.title),
                SizedBox(height: ds.spacing.xs / 2),
                DSText(range, role: DSTextRole.caption, color: ds.colors.textSecondary),
                SizedBox(height: ds.spacing.xs),
                Wrap(
                  spacing: ds.spacing.xs,
                  runSpacing: ds.spacing.xs / 2,
                  children: [
                    MkPill(label: o.kindLabel ?? _occasionKindLabel(context, o.kind), color: color),
                    if (o.approx) MkPill(label: t('تقريبي (هجري)', 'Approx. (Hijri)'), color: mkOrange),
                    if (o.recurring) MkPill(label: t('سنوي', 'Yearly'), color: ds.colors.secondary),
                  ],
                ),
                if (o.notes != null) ...[
                  SizedBox(height: ds.spacing.xs),
                  DSText(o.notes!, role: DSTextRole.caption, color: ds.colors.textSecondary),
                ],
              ],
            ),
          ),
          MkIconTap(icon: LineIconType.trash, color: mkRed, onTap: onDelete),
        ],
      ),
    );
  }
}

List<MkOption> _occasionKinds(BuildContext context) {
  String t(String ar, String en) => tr(context, ar: ar, en: en);
  return [
    MkOption('holiday', t('عطلة رسمية', 'Public holiday')),
    MkOption('national', t('وطنية', 'National')),
    MkOption('religious', t('دينية', 'Religious')),
    MkOption('health', t('يوم صحي', 'Health day')),
    MkOption('occasion', t('مناسبة', 'Occasion')),
  ];
}

String _occasionKindLabel(BuildContext context, String kind) =>
    MkOptions.labelOf(_occasionKinds(context), kind);

/// Opens the add-occasion form (optionally prefilled with [date]). Returns
/// true when an occasion was added — the caller reloads.
Future<bool> mkAddOccasion(BuildContext context, {DateTime? date}) async =>
    await _pushOccasionForm(context, date: date) != null;

/// Same as [mkAddOccasion] but hands back the server's message.
Future<String?> _pushOccasionForm(BuildContext context, {DateTime? date}) =>
    mkPush<String>(context, _OccasionFormPage(date: date));

class _OccasionFormPage extends StatefulWidget {
  final DateTime? date;

  const _OccasionFormPage({this.date});

  @override
  State<_OccasionFormPage> createState() => _OccasionFormPageState();
}

class _OccasionFormPageState extends State<_OccasionFormPage> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  String? _kind;
  late DateTime? _date = widget.date;
  DateTime? _endDate;
  bool _recurring = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final title = _title.text.trim();
    final kind = _kind;
    final date = _date;
    if (title.isEmpty || kind == null || date == null) {
      setState(() => _error = t('العنوان والنوع والتاريخ مطلوبة', 'Title, kind and date are required'));
      return;
    }
    final end = _endDate;
    if (end != null && end.isBefore(date)) {
      setState(() => _error = t('تاريخ النهاية قبل تاريخ البداية', 'The end date is before the start date'));
      return;
    }
    final svc = context.marketingService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final msg = await svc.addOccasion(
      title: title,
      kind: kind,
      date: mkYmd(date),
      endDate: end == null ? null : mkYmd(end),
      recurring: _recurring,
      notes: _trimOrNull(_notes.text),
    );
    if (!mounted) return;
    if (msg != null) {
      Navigator.of(context).pop(msg.isEmpty ? t('أُضيفت المناسبة', 'Occasion added') : msg);
    } else {
      setState(() {
        _saving = false;
        _error = svc.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final kinds = _occasionKinds(context);
    return _FormPage(
      title: t('مناسبة جديدة', 'New occasion'),
      saveLabel: t('حفظ', 'Save'),
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        MkLabel(t('العنوان *', 'Title *')),
        PlainInput(controller: _title, hint: t('مثال: اليوم العالمي للسكري', 'e.g. World Diabetes Day')),
        MkLabel(t('النوع *', 'Kind *')),
        MkPickerField(
          value: _kind == null ? null : MkOptions.labelOf(kinds, _kind),
          placeholder: t('اختر النوع', 'Pick a kind'),
          onTap: () async {
            final k = await mkPickOption(context, t('النوع', 'Kind'), kinds, selected: _kind);
            if (k != null && mounted) setState(() => _kind = k);
          },
        ),
        MkLabel(t('التاريخ *', 'Date *')),
        MkPickerField(
          value: _date == null ? null : mkShortDate(context, mkYmd(_date!)),
          placeholder: t('اختر التاريخ', 'Pick a date'),
          onTap: () async {
            final d = await mkPickDate(context, initial: _date);
            if (d == null || !mounted) return;
            setState(() {
              _date = d;
              // Keep the range valid.
              if (_endDate != null && _endDate!.isBefore(d)) _endDate = null;
            });
          },
        ),
        MkLabel(t('تاريخ النهاية (لعدة أيام)', 'End date (multi-day)')),
        MkPickerField(
          value: _endDate == null ? null : mkShortDate(context, mkYmd(_endDate!)),
          placeholder: t('اختياري', 'Optional'),
          onTap: () async {
            final d = await mkPickDate(context, initial: _endDate ?? _date, minDate: _date);
            if (d != null && mounted) setState(() => _endDate = d);
          },
          onClear: () => setState(() => _endDate = null),
        ),
        SizedBox(height: ds.spacing.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: MkChip(
            label: t('يتكرر كل سنة', 'Repeats every year'),
            selected: _recurring,
            onTap: () => setState(() => _recurring = !_recurring),
          ),
        ),
        MkLabel(t('ملاحظات', 'Notes')),
        MkTextArea(controller: _notes, hint: t('اختياري', 'Optional')),
      ],
    );
  }
}
