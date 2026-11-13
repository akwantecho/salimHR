import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/components/line_icons.dart';
import '../../../design_system/ds_provider.dart';
import '../../../design_system/primitives/ds_button.dart';
import '../../../design_system/primitives/ds_card.dart';
import '../../../design_system/primitives/ds_text.dart';
import '../../../models/marketing.dart';
import '../../../services/api_provider.dart';
import '../../../services/marketing_service.dart';
import '../../i18n.dart';
import '../../ui/blocks.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/plain_input.dart';
import '../../widgets/reason_prompt.dart';
import 'mk_common.dart';
import 'mk_more.dart' show MkOccasionsScreen, mkAddOccasion;

// The content calendar and its two-approval flow:
//   idea → (officer) idea_review → (approver) in_progress | back to idea
//   in_progress → (officer uploads the work) review → (approver) ready | back
//   ready → published
// Each post carries its one next action (`next_step`) for the officer, and
// `can_review` for the approver; the screens just follow them.

/// The single action a post offers the current user, if any.
enum MkPostAction { review, submitIdea, submitWork, publish }

MkPostAction? _actionFor(MkPost p) {
  if (p.canReview) return MkPostAction.review;
  switch (p.nextStep?.action) {
    case 'submit_idea':
      return MkPostAction.submitIdea;
    case 'submit':
      return MkPostAction.submitWork;
    case 'publish':
      return MkPostAction.publish;
  }
  return null;
}

/// Runs a post's action. Returns the updated post and the server's message
/// (null post when cancelled or failed — then [MarketingService.error]).
Future<(MkPost?, String?)> _runAction(BuildContext context, MkPost p, MkPostAction a) async {
  final svc = context.marketingService;
  String t(String ar, String en) => tr(context, ar: ar, en: en);
  switch (a) {
    case MkPostAction.review:
      final r = await mkPush<MkResult<MkPost>>(context, MkReviewScreen(postId: p.id));
      return (r?.data, r?.message);
    case MkPostAction.submitWork:
      final r = await mkPush<MkResult<MkPost>>(context, MkSubmitWorkScreen(postId: p.id));
      return (r?.data, r?.message);
    case MkPostAction.submitIdea:
      final r = await svc.setStatus(p.id, 'idea_review');
      return (r.data, r.message);
    case MkPostAction.publish:
      final ok = await showConfirmDialog(
        context,
        title: t('تم النشر', 'Published'),
        message: t('تأكيد إن «${p.title}» انتشر؟', 'Confirm «${p.title}» is published?'),
        confirmLabel: t('تم النشر', 'Published'),
      );
      if (ok != true || !context.mounted) return (null, null);
      final r = await svc.setStatus(p.id, 'published');
      return (r.data, r.message);
  }
}

String _actionLabel(BuildContext context, MkPost p, MkPostAction a) {
  String t(String ar, String en) => tr(context, ar: ar, en: en);
  if (a == MkPostAction.review) {
    return p.status == 'idea_review' ? t('مراجعة الفكرة', 'Review the idea') : t('مراجعة العمل', 'Review the work');
  }
  return p.nextStep?.label ?? '';
}

// ==================== CALENDAR ====================

class MkCalendarScreen extends StatefulWidget {
  /// True inside the officer's bottom-nav shell (no own header).
  final bool embedded;

  const MkCalendarScreen({super.key, this.embedded = false});

  @override
  State<MkCalendarScreen> createState() => _MkCalendarScreenState();
}

class _MkCalendarScreenState extends State<MkCalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _day;
  String? _status;
  MkPostsMonth _data = const MkPostsMonth();
  List<MkOccasion> _occasions = [];
  MkOptions _options = const MkOptions();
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
    final key = mkMonthKey(_month);
    final results = await Future.wait([
      svc.loadOptions(),
      svc.posts(key, status: _status),
      svc.occasions(key),
    ]);
    if (!mounted) return;
    setState(() {
      _options = (results[0] as MkOptions?) ?? _options;
      final posts = results[1] as MkPostsMonth?;
      _data = posts ?? const MkPostsMonth();
      _occasions = (results[2] as List<MkOccasion>?) ?? [];
      _error = posts == null ? svc.error : null;
      _loading = false;
    });
  }

  void _setMonth(DateTime m) {
    setState(() {
      _month = m;
      _day = null;
      _notice = null;
    });
    _load();
  }

  Future<void> _openPost(MkPost p) async {
    final changed = await mkPush<bool>(context, MkPostDetailScreen(postId: p.id));
    if (changed == true && mounted) _load();
  }

  Future<void> _newPost({DateTime? date, String? title}) async {
    final post = await mkPush<MkPost>(
      context,
      MkPostEditorScreen(date: date ?? _day, title: title),
    );
    if (post != null && mounted) {
      setState(() => _notice = tr(context, ar: 'انضاف «${post.title}»', en: 'Added «${post.title}»'));
      _load();
    }
  }

  Future<void> _act(MkPost p, MkPostAction a) async {
    final (updated, message) = await _runAction(context, p, a);
    if (!mounted) return;
    final svc = context.marketingService;
    setState(() {
      if (updated != null) {
        _notice = message;
        _error = null;
      } else if (svc.error != null) {
        _error = svc.error;
      }
    });
    if (updated != null) _load();
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);

    // Dots per day: post status colours, then occasions.
    final dots = <int, List<Color>>{};
    for (final p in _data.posts) {
      final d = mkParseDate(p.publishDate);
      if (d != null) (dots[d.day] ??= []).add(mkPostStatusColor(p.status));
    }
    for (final o in _occasions) {
      final d = mkParseDate(o.date);
      if (d != null) (dots[d.day] ??= []).insert(0, mkOccasionColor(o.kind));
    }

    final dayKey = _day == null ? null : mkYmd(_day!);
    final posts = dayKey == null ? _data.posts : _data.posts.where((p) => p.publishDate == dayKey).toList();
    final occasions = dayKey == null
        ? <MkOccasion>[]
        : _occasions.where((o) => o.date == dayKey).toList();

    final body = ListView(
      children: [
        Row(
          children: [
            Expanded(child: MkMonthSwitcher(month: _month, onChanged: _setMonth)),
            MkIconTap(
              icon: LineIconType.calendar,
              onTap: () async {
                await mkPush(context, MkOccasionsScreen(month: _month));
                if (mounted) _load();
              },
            ),
          ],
        ),
        SizedBox(height: ds.spacing.sm),
        if (_data.awaitingReview > 0 && _options.canApprovePosts)
          GestureDetector(
            onTap: () {
              setState(() => _status = null);
              mkPush(context, const MkAwaitingReviewScreen()).then((_) {
                if (mounted) _load();
              });
            },
            child: Container(
              margin: EdgeInsetsDirectional.only(bottom: ds.spacing.sm),
              padding: EdgeInsetsDirectional.all(ds.spacing.sm),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(ds.radii.medium),
                border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
              ),
              child: DSText(
                t('${_data.awaitingReview} بانتظار موافقتك — اضغط للمراجعة',
                    '${_data.awaitingReview} awaiting your approval — tap to review'),
                role: DSTextRole.label,
                color: const Color(0xFFB45309),
              ),
            ),
          ),
        DSCard(
          padding: EdgeInsetsDirectional.all(ds.spacing.xs),
          child: MkMonthGrid(
            month: _month,
            selected: _day,
            dots: dots,
            onTap: (d) => setState(() => _day = (_day != null && mkYmd(_day!) == mkYmd(d)) ? null : d),
          ),
        ),
        SizedBox(height: ds.spacing.sm),
        MkChipRow(chips: [
          MkChip(
            label: t('الكل', 'All'),
            selected: _status == null,
            onTap: () {
              setState(() => _status = null);
              _load();
            },
          ),
          for (final s in _options.postStatuses)
            MkChip(
              label: '${s.label} ${_data.counts[s.key] ?? 0}',
              selected: _status == s.key,
              color: mkPostStatusColor(s.key),
              onTap: () {
                setState(() => _status = s.key);
                _load();
              },
            ),
        ]),
        MkMessage(_notice, error: false),
        MkMessage(_error),
        SizedBox(height: ds.spacing.sm),
        Row(
          children: [
            Expanded(
              child: DSText(
                _day == null
                    ? t('منشورات الشهر (${posts.length})', "This month's posts (${posts.length})")
                    : mkShortDate(context, dayKey),
                role: DSTextRole.title,
              ),
            ),
            DSButton(
              label: t('منشور جديد', 'New post'),
              leading: DSLineIcon(type: LineIconType.plus, color: const Color(0xFFFFFFFF), size: ds.spacing.md),
              onPressed: () => _newPost(),
            ),
          ],
        ),
        SizedBox(height: ds.spacing.sm),
        // The day's occasions: tapping one starts a post on that date.
        for (final o in occasions) ...[
          _OccasionTile(occasion: o, onTap: () => _newPost(date: _day, title: o.title)),
          SizedBox(height: ds.spacing.xs),
        ],
        if (_loading)
          const SizedBox(height: 120, child: ShimmerLoading())
        else if (posts.isEmpty)
          Padding(
            padding: EdgeInsetsDirectional.all(ds.spacing.lg),
            child: Center(
              child: DSText(t('ما فيه منشورات', 'No posts'),
                  role: DSTextRole.body, color: ds.colors.textSecondary),
            ),
          )
        else
          for (final p in posts) ...[
            MkPostCard(post: p, onTap: () => _openPost(p), onAction: (a) => _act(p, a)),
            SizedBox(height: ds.spacing.sm),
          ],
        SizedBox(height: ds.spacing.xl),
      ],
    );

    if (widget.embedded) return body;
    return MkPage(title: t('تقويم المحتوى', 'Content calendar'), child: body);
  }
}

class _OccasionTile extends StatelessWidget {
  final MkOccasion occasion;
  final VoidCallback onTap;

  const _OccasionTile({required this.occasion, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final o = occasion;
    final c = mkOccasionColor(o.kind);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsetsDirectional.all(ds.spacing.sm),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(ds.radii.medium),
          border: BorderDirectional(start: BorderSide(color: c, width: 3)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DSText(o.title, role: DSTextRole.label),
                  DSText(
                    [
                      ?o.kindLabel,
                      if (o.approx) t('تقريبي (هجري)', 'approx. (Hijri)'),
                    ].join(' · '),
                    role: DSTextRole.caption,
                    color: ds.colors.textMuted,
                  ),
                ],
              ),
            ),
            DSText(t('+ منشور', '+ Post'), role: DSTextRole.caption, color: c),
          ],
        ),
      ),
    );
  }
}

// ==================== POST CARD ====================

class MkPostCard extends StatelessWidget {
  final MkPost post;
  final VoidCallback onTap;
  final void Function(MkPostAction) onAction;

  const MkPostCard({super.key, required this.post, required this.onTap, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final p = post;
    final action = _actionFor(p);
    final meta = [
      '${mkShortDate(context, p.publishDate)}${p.publishTime != null ? ' ${p.publishTime}' : ''}',
      ?p.platformLabel,
      ?p.formatLabel,
      ?p.assignee?.name,
    ].join(' · ');

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: DSCard(
        padding: EdgeInsetsDirectional.all(ds.spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: DSText(p.title, role: DSTextRole.title)),
                SizedBox(width: ds.spacing.xs),
                MkPill(label: p.statusLabel ?? p.status, color: mkPostStatusColor(p.status)),
              ],
            ),
            SizedBox(height: ds.spacing.xs / 2),
            Row(
              children: [
                Expanded(child: DSText(meta, role: DSTextRole.caption, color: ds.colors.textMuted)),
                if (p.isOverdue) MkPill(label: t('متأخر', 'Overdue'), color: mkRed),
              ],
            ),
            if (p.reviewNote != null) ...[
              SizedBox(height: ds.spacing.xs),
              _ReviewNote(note: p.reviewNote!),
            ],
            if (action != null) ...[
              SizedBox(height: ds.spacing.sm),
              DSButton(
                label: _actionLabel(context, p, action),
                variant: action == MkPostAction.review ? DSButtonVariant.primary : DSButtonVariant.ghost,
                expanded: true,
                onPressed: () => onAction(action),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Why the approver sent it back — in red.
class _ReviewNote extends StatelessWidget {
  final String note;

  const _ReviewNote({required this.note});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Container(
      padding: EdgeInsetsDirectional.all(ds.spacing.sm),
      decoration: BoxDecoration(
        color: mkRed.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(ds.radii.medium),
        border: const BorderDirectional(start: BorderSide(color: mkRed, width: 3)),
      ),
      child: DSText('${tr(context, ar: 'ملاحظة المراجعة', en: 'Review note')}: $note',
          role: DSTextRole.body, color: mkRed),
    );
  }
}

// ==================== AWAITING REVIEW (approver) ====================

/// Everything waiting on the approver, across months: ideas and work.
class MkAwaitingReviewScreen extends StatefulWidget {
  const MkAwaitingReviewScreen({super.key});

  @override
  State<MkAwaitingReviewScreen> createState() => _MkAwaitingReviewScreenState();
}

class _MkAwaitingReviewScreenState extends State<MkAwaitingReviewScreen> {
  bool _loading = true;
  List<MkPost> _posts = [];
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// The list endpoint is per month, so look at last month through a few
  /// months ahead for both awaiting statuses.
  Future<void> _load() async {
    final svc = context.marketingService;
    final now = DateTime.now();
    final months = [for (var i = -1; i <= 3; i++) mkMonthKey(DateTime(now.year, now.month + i))];
    final results = await Future.wait([
      for (final m in months) ...[svc.posts(m, status: 'idea_review'), svc.posts(m, status: 'review')],
    ]);
    if (!mounted) return;
    setState(() {
      _posts = [for (final r in results) ...?r?.posts]
        ..sort((a, b) => a.publishDate.compareTo(b.publishDate));
      _error = results.every((r) => r == null) ? svc.error : null;
      _loading = false;
    });
  }

  Future<void> _review(MkPost p) async {
    final r = await mkPush<MkResult<MkPost>>(context, MkReviewScreen(postId: p.id));
    if (!mounted || r?.data == null) return;
    setState(() {
      _notice = r!.message;
      _posts.removeWhere((x) => x.id == p.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return MkPage(
      title: t('بانتظار موافقتك', 'Awaiting your approval'),
      child: _loading
          ? const ShimmerLoading()
          : ListView(
              children: [
                MkMessage(_notice, error: false),
                MkMessage(_error),
                if (_posts.isEmpty)
                  Padding(
                    padding: EdgeInsetsDirectional.all(ds.spacing.xl),
                    child: Center(
                      child: DSText(t('ما فيه شي بانتظارك 👍', 'Nothing waiting 👍'),
                          role: DSTextRole.body, color: ds.colors.textSecondary),
                    ),
                  ),
                for (final p in _posts) ...[
                  MkPostCard(post: p, onTap: () => _review(p), onAction: (_) => _review(p)),
                  SizedBox(height: ds.spacing.sm),
                ],
              ],
            ),
    );
  }
}

// ==================== POST DETAIL ====================

/// Pops `true` if the post changed (so lists reload).
class MkPostDetailScreen extends StatefulWidget {
  final int postId;

  const MkPostDetailScreen({super.key, required this.postId});

  @override
  State<MkPostDetailScreen> createState() => _MkPostDetailScreenState();
}

class _MkPostDetailScreenState extends State<MkPostDetailScreen> {
  MkPost? _post;
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final svc = context.marketingService;
    final p = await svc.post(widget.postId);
    if (!mounted) return;
    setState(() {
      _post = p ?? _post;
      _error = p == null ? svc.error : null;
      _loading = false;
    });
  }

  /// Applies a write result: new post + message, or the error.
  void _apply(MkPost? updated, String? message) {
    final svc = context.marketingService;
    setState(() {
      _busy = false;
      if (updated != null) {
        _post = updated;
        _changed = true;
        _notice = message;
        _error = null;
      } else if (svc.error != null) {
        _error = svc.error;
      }
    });
    // Write responses lack assets_count etc. — refresh the full detail.
    if (updated != null) _load();
  }

  Future<void> _act(MkPostAction a) async {
    setState(() => _busy = true);
    final (updated, message) = await _runAction(context, _post!, a);
    if (mounted) _apply(updated, message);
  }

  Future<void> _edit() async {
    final updated = await mkPush<MkPost>(context, MkPostEditorScreen(post: _post));
    if (updated != null && mounted) _apply(updated, tr(context, ar: 'انحفظ', en: 'Saved'));
  }

  Future<void> _move() async {
    final p = _post!;
    final d = await mkPickDate(context,
        initial: mkParseDate(p.publishDate), title: tr(context, ar: 'نقل إلى تاريخ', en: 'Move to date'));
    if (d == null || !mounted) return;
    setState(() => _busy = true);
    final r = await context.marketingService.movePost(p.id, mkYmd(d));
    if (mounted) _apply(r.data, r.message);
  }

  Future<void> _delete() async {
    final ok = await showConfirmDialog(
      context,
      title: tr(context, ar: 'حذف المنشور', en: 'Delete post'),
      message: tr(context, ar: 'حذف «${_post!.title}» وملفاته نهائياً؟', en: 'Delete «${_post!.title}» and its files?'),
      confirmLabel: tr(context, ar: 'حذف', en: 'Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    setState(() => _busy = true);
    if (await svc.deletePost(_post!.id)) {
      if (mounted) Navigator.of(context).pop(true);
      return;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = svc.error;
      });
    }
  }

  Future<void> _deleteAsset(MkAsset a) async {
    final ok = await showConfirmDialog(
      context,
      title: tr(context, ar: 'حذف الملف', en: 'Delete file'),
      message: tr(context, ar: 'حذف «${a.title}»؟', en: 'Delete «${a.title}»?'),
      confirmLabel: tr(context, ar: 'حذف', en: 'Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final svc = context.marketingService;
    if (await svc.deleteAsset(a.id)) {
      _changed = true;
      _load();
    } else if (mounted) {
      setState(() => _error = svc.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final p = _post;
    final action = p == null ? null : _actionFor(p);

    return MkPage(
      title: p?.title ?? t('المنشور', 'Post'),
      onBack: () => Navigator.of(context).pop(_changed),
      actions: [
        if (p != null) MkIconTap(icon: LineIconType.bookmark, onTap: _busy ? null : _edit),
      ],
      child: _loading
          ? const ShimmerLoading()
          : p == null
              ? Center(child: MkMessage(_error ?? t('تعذّر التحميل', 'Could not load')))
              : ListView(
                  children: [
                    Row(
                      children: [
                        MkPill(label: p.statusLabel ?? p.status, color: mkPostStatusColor(p.status)),
                        SizedBox(width: ds.spacing.xs),
                        if (p.isOverdue) MkPill(label: t('متأخر', 'Overdue'), color: mkRed),
                        const Spacer(),
                        DSText(
                          '${mkShortDate(context, p.publishDate)}${p.publishTime != null ? ' · ${p.publishTime}' : ''}',
                          role: DSTextRole.caption,
                          color: ds.colors.textMuted,
                        ),
                      ],
                    ),
                    MkMessage(_notice, error: false),
                    MkMessage(_error),
                    if (p.reviewNote != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      _ReviewNote(note: p.reviewNote!),
                    ],
                    if (action != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      DSButton(
                        label: _actionLabel(context, p, action),
                        expanded: true,
                        size: DSButtonSize.large,
                        onPressed: _busy ? null : () => _act(action),
                      ),
                    ],
                    SizedBox(height: ds.spacing.sm),
                    MkSection(
                      title: t('التفاصيل', 'Details'),
                      children: [
                        MkInfoRow(t('المنصة', 'Platform'), p.platformLabel ?? p.platform),
                        MkInfoRow(t('النوع', 'Format'), p.formatLabel ?? p.format),
                        if (p.assignee != null) MkInfoRow(t('المسؤول', 'Assignee'), p.assignee!.name),
                        if (p.reviewedBy != null)
                          MkInfoRow(t('راجعه', 'Reviewed by'),
                              '${p.reviewedBy}${p.reviewedAt != null ? ' · ${mkDateTime(p.reviewedAt)}' : ''}'),
                        if (p.reach != null) MkInfoRow(t('الوصول', 'Reach'), '${p.reach}'),
                        if (p.engagements != null) MkInfoRow(t('التفاعل', 'Engagements'), '${p.engagements}'),
                        if (p.notes != null) MkInfoRow(t('ملاحظات', 'Notes'), p.notes!),
                      ],
                    ),
                    if (p.caption != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      MkSection(
                        title: t('النص', 'Caption'),
                        children: [DSText(p.caption!, role: DSTextRole.body)],
                      ),
                    ],
                    if (p.sourceUrl != null || p.link != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      MkSection(
                        title: t('روابط', 'Links'),
                        children: [
                          if (p.sourceUrl != null)
                            _LinkRow(label: t('مرجع / إلهام', 'Reference'), url: p.sourceUrl!),
                          if (p.link != null) _LinkRow(label: t('رابط المنشور', 'Published link'), url: p.link!),
                        ],
                      ),
                    ],
                    if (p.deliverables.isNotEmpty) ...[
                      SizedBox(height: ds.spacing.sm),
                      _AssetsSection(
                        title: t('العمل المسلَّم', 'Delivered work'),
                        assets: p.deliverables,
                        onDelete: p.isPublished ? null : _deleteAsset,
                      ),
                    ],
                    if (p.references.isNotEmpty) ...[
                      SizedBox(height: ds.spacing.sm),
                      _AssetsSection(
                        title: t('مراجع ومرفقات', 'References'),
                        assets: p.references,
                        onDelete: _deleteAsset,
                      ),
                    ],
                    SizedBox(height: ds.spacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: DSButton(
                            label: t('تعديل', 'Edit'),
                            variant: DSButtonVariant.ghost,
                            onPressed: _busy ? null : _edit,
                          ),
                        ),
                        if (!p.isPublished) ...[
                          SizedBox(width: ds.spacing.sm),
                          Expanded(
                            child: DSButton(
                              label: t('نقل التاريخ', 'Move date'),
                              variant: DSButtonVariant.ghost,
                              onPressed: _busy ? null : _move,
                            ),
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: ds.spacing.sm),
                    MkDangerButton(label: t('حذف المنشور', 'Delete post'), onTap: _busy ? null : _delete),
                    SizedBox(height: ds.spacing.xl),
                  ],
                ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final String label;
  final String url;

  const _LinkRow({required this.label, required this.url});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsetsDirectional.only(bottom: ds.spacing.xs),
        child: Row(
          children: [
            DSText('$label: ', role: DSTextRole.body, color: ds.colors.textSecondary),
            Expanded(child: DSText(url, role: DSTextRole.body, color: ds.colors.primary, maxLines: 1)),
          ],
        ),
      ),
    );
  }
}

class _AssetsSection extends StatelessWidget {
  final String title;
  final List<MkAsset> assets;
  final void Function(MkAsset)? onDelete;

  const _AssetsSection({required this.title, required this.assets, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return MkSection(
      title: '$title (${assets.length})',
      children: [
        Wrap(
          spacing: ds.spacing.xs,
          runSpacing: ds.spacing.xs,
          children: [
            for (final a in assets)
              MkAssetTile(asset: a, onDelete: onDelete == null ? null : () => onDelete!(a)),
          ],
        ),
      ],
    );
  }
}

// ==================== SUBMIT WORK (officer) ====================

/// «أرسل للموافقة»: upload the finished work (≥1 file unless some was
/// uploaded before) and the final caption. Pops the [MkResult].
class MkSubmitWorkScreen extends StatefulWidget {
  final int postId;

  const MkSubmitWorkScreen({super.key, required this.postId});

  @override
  State<MkSubmitWorkScreen> createState() => _MkSubmitWorkScreenState();
}

class _MkSubmitWorkScreenState extends State<MkSubmitWorkScreen> {
  MkPost? _post;
  final _caption = TextEditingController();
  List<MkUpload> _files = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final svc = context.marketingService;
      final p = await svc.post(widget.postId);
      if (!mounted) return;
      setState(() {
        _post = p;
        _caption.text = p?.caption ?? '';
        _error = p == null ? svc.error : null;
        _loading = false;
      });
    });
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final p = _post!;
    if (_files.isEmpty && p.deliverables.isEmpty) {
      setState(() => _error = tr(context,
          ar: 'ارفع العمل أولاً (صورة أو فيديو أو ملف)', en: 'Upload the work first (image, video or file)'));
      return;
    }
    final svc = context.marketingService;
    setState(() {
      _sending = true;
      _error = null;
    });
    final r = await svc.submitWork(p.id, _files, caption: _caption.text);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
      return;
    }
    setState(() {
      _sending = false;
      _error = svc.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final p = _post;
    return MkPage(
      title: t('إرسال العمل للموافقة', 'Send the work for approval'),
      child: _loading
          ? const ShimmerLoading()
          : p == null
              ? Center(child: MkMessage(_error))
              : ListView(
                  children: [
                    DSText(p.title, role: DSTextRole.title),
                    if (p.reviewNote != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      _ReviewNote(note: p.reviewNote!),
                    ],
                    if (p.deliverables.isNotEmpty) ...[
                      SizedBox(height: ds.spacing.sm),
                      _AssetsSection(title: t('مرفوع من قبل', 'Already uploaded'), assets: p.deliverables),
                    ],
                    SizedBox(height: ds.spacing.sm),
                    MkSection(
                      title: t('العمل', 'The work'),
                      children: [
                        MkFilesField(files: _files, onChanged: (f) => setState(() => _files = f)),
                      ],
                    ),
                    SizedBox(height: ds.spacing.sm),
                    MkSection(
                      title: t('النص النهائي', 'Final caption'),
                      children: [MkTextArea(controller: _caption, minLines: 4)],
                    ),
                    MkMessage(_error),
                    SizedBox(height: ds.spacing.md),
                    DSButton(
                      label: _sending ? t('جارٍ الرفع...', 'Uploading...') : t('📤 أرسل للموافقة', '📤 Send for approval'),
                      expanded: true,
                      size: DSButtonSize.large,
                      onPressed: _sending ? null : _send,
                    ),
                    SizedBox(height: ds.spacing.xl),
                  ],
                ),
    );
  }
}

// ==================== REVIEW (approver) ====================

/// The approver's review: the work shown large (images, playable video,
/// documents) and the caption, then approve or send back with a note.
/// Pops the [MkResult].
class MkReviewScreen extends StatefulWidget {
  final int postId;

  const MkReviewScreen({super.key, required this.postId});

  @override
  State<MkReviewScreen> createState() => _MkReviewScreenState();
}

class _MkReviewScreenState extends State<MkReviewScreen> {
  MkPost? _post;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final svc = context.marketingService;
      final p = await svc.post(widget.postId);
      if (!mounted) return;
      setState(() {
        _post = p;
        _error = p == null ? svc.error : null;
        _loading = false;
      });
    });
  }

  Future<void> _approve() async {
    final svc = context.marketingService;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await svc.approvePost(_post!.id);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
      return;
    }
    setState(() {
      _busy = false;
      _error = svc.error;
    });
  }

  Future<void> _return() async {
    final note = await promptForReason(
      context,
      title: tr(context, ar: 'ملاحظاتك', en: 'Your notes'),
      hint: tr(context, ar: 'وش المطلوب يتعدّل؟ توصل لمسؤول التسويق.', en: 'What should change? Goes to the marketing officer.'),
      confirmLabel: tr(context, ar: 'إرجاع بالملاحظات', en: 'Send back'),
    );
    if (note == null || !mounted) return;
    final svc = context.marketingService;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await svc.returnPost(_post!.id, note);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r);
      return;
    }
    setState(() {
      _busy = false;
      _error = svc.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final p = _post;
    final isIdea = p?.status == 'idea_review';
    // For an idea, the references are what's being judged; for the work,
    // the deliverables.
    final shown = p == null ? <MkAsset>[] : (isIdea ? p.references : p.deliverables);

    return MkPage(
      title: isIdea ? t('مراجعة الفكرة', 'Review the idea') : t('مراجعة العمل', 'Review the work'),
      child: _loading
          ? const ShimmerLoading()
          : p == null
              ? Center(child: MkMessage(_error))
              : ListView(
                  children: [
                    DSText(p.title, role: DSTextRole.headline),
                    DSText(
                      [
                        '${mkShortDate(context, p.publishDate)}${p.publishTime != null ? ' ${p.publishTime}' : ''}',
                        ?p.platformLabel,
                        ?p.formatLabel,
                        ?p.assignee?.name,
                      ].join(' · '),
                      role: DSTextRole.caption,
                      color: ds.colors.textMuted,
                    ),
                    SizedBox(height: ds.spacing.md),
                    for (final a in shown) ...[
                      if (a.isImage)
                        GestureDetector(
                          onTap: () => mkOpenAsset(context, a),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(ds.radii.large),
                            child: MkAuthImage(a.url, fit: BoxFit.contain),
                          ),
                        )
                      else if (a.isVideo)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(ds.radii.large),
                          child: MkVideoPlayer(a.url),
                        )
                      else
                        DSButton(
                          label: '📄 ${a.title}.${a.extension}',
                          variant: DSButtonVariant.ghost,
                          expanded: true,
                          onPressed: () => mkOpenAsset(context, a),
                        ),
                      SizedBox(height: ds.spacing.sm),
                    ],
                    if (shown.isEmpty && !isIdea)
                      MkMessage(t('ما فيه عمل مرفوع لهذا المنشور', 'No work uploaded for this post')),
                    if (p.caption != null)
                      MkSection(
                        title: t('النص', 'Caption'),
                        children: [DSText(p.caption!, role: DSTextRole.body)],
                      ),
                    if (p.notes != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      MkSection(
                        title: t('ملاحظات الفريق', 'Team notes'),
                        children: [DSText(p.notes!, role: DSTextRole.body)],
                      ),
                    ],
                    if (p.sourceUrl != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      _LinkRow(label: t('مرجع', 'Reference'), url: p.sourceUrl!),
                    ],
                    if (p.reviewNote != null) ...[
                      SizedBox(height: ds.spacing.sm),
                      _ReviewNote(note: p.reviewNote!),
                    ],
                    MkMessage(_error),
                    SizedBox(height: ds.spacing.md),
                    if (p.canReview)
                      Row(
                        children: [
                          Expanded(
                            child: DSButton(
                              label: _busy ? t('جارٍ الحفظ...', 'Saving...') : t('✓ موافقة', '✓ Approve'),
                              size: DSButtonSize.large,
                              onPressed: _busy ? null : _approve,
                            ),
                          ),
                          SizedBox(width: ds.spacing.sm),
                          Expanded(
                            child: DSButton(
                              label: t('إرجاع بملاحظات', 'Send back'),
                              variant: DSButtonVariant.ghost,
                              size: DSButtonSize.large,
                              onPressed: _busy ? null : _return,
                            ),
                          ),
                        ],
                      )
                    else
                      MkMessage(t('المنشور ما عاد بانتظار المراجعة', 'This post is no longer awaiting review'),
                          error: false),
                    SizedBox(height: ds.spacing.xl),
                  ],
                ),
    );
  }
}

// ==================== EDITOR ====================

/// Create (no [post]) or edit a post. Pops the saved [MkPost].
class MkPostEditorScreen extends StatefulWidget {
  final MkPost? post;
  final DateTime? date;
  final String? title;

  const MkPostEditorScreen({super.key, this.post, this.date, this.title});

  @override
  State<MkPostEditorScreen> createState() => _MkPostEditorScreenState();
}

class _MkPostEditorScreenState extends State<MkPostEditorScreen> {
  final _title = TextEditingController();
  final _caption = TextEditingController();
  final _time = TextEditingController();
  final _sourceUrl = TextEditingController();
  final _link = TextEditingController();
  final _notes = TextEditingController();
  MkOptions _options = const MkOptions();
  String _platform = 'instagram';
  String _format = 'post';
  String _status = 'idea';
  DateTime _date = DateTime.now();
  int? _assigneeId;
  List<MkUpload> _files = [];
  bool _saving = false;
  String? _error;

  bool get _editing => widget.post != null;

  @override
  void initState() {
    super.initState();
    final p = widget.post;
    if (p != null) {
      _title.text = p.title;
      _caption.text = p.caption ?? '';
      _time.text = p.publishTime ?? '';
      _sourceUrl.text = p.sourceUrl ?? '';
      _link.text = p.link ?? '';
      _notes.text = p.notes ?? '';
      _platform = p.platform;
      _format = p.format;
      _status = p.status;
      _date = mkParseDate(p.publishDate) ?? _date;
      _assigneeId = p.assignee?.id;
    } else {
      _title.text = widget.title ?? '';
      _date = widget.date ?? _date;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final o = await context.marketingService.loadOptions();
      if (mounted && o != null) setState(() => _options = o);
    });
  }

  @override
  void dispose() {
    for (final c in [_title, _caption, _time, _sourceUrl, _link, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    if (_title.text.trim().isEmpty) {
      setState(() => _error = t('اكتب عنوان المنشور', 'Enter a title'));
      return;
    }
    final time = _time.text.trim();
    if (time.isNotEmpty && !RegExp(r'^\d{1,2}:\d{2}$').hasMatch(time)) {
      setState(() => _error = t('الوقت بصيغة 18:30', 'Time as 18:30'));
      return;
    }
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final svc = context.marketingService;
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await svc.savePost(
      id: widget.post?.id,
      fields: {
        'title': _title.text.trim(),
        'caption': opt(_caption),
        'platform': _platform,
        'format': _format,
        'status': _status,
        'publish_date': mkYmd(_date),
        'publish_time': time.isEmpty ? null : time.padLeft(5, '0'),
        'assignee_id': _assigneeId,
        'source_url': opt(_sourceUrl),
        'link': opt(_link),
        'notes': opt(_notes),
      },
      attachments: _files,
    );
    if (!mounted) return;
    if (r.ok) {
      // A status that needs the work first comes back held — say why.
      if (r.heldForWork && r.message != null) {
        await showConfirmDialog(context, title: t('تنبيه', 'Note'), message: r.message!, confirmLabel: t('تمام', 'OK'));
        if (!mounted) return;
      }
      Navigator.of(context).pop(r.data);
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
    String? teamName(int? id) => o.team.where((p) => p.id == id).firstOrNull?.name;

    return MkPage(
      title: _editing ? t('تعديل المنشور', 'Edit post') : t('منشور جديد', 'New post'),
      child: ListView(
        children: [
          MkLabel(t('العنوان', 'Title')),
          PlainInput(controller: _title),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MkLabel(t('المنصة', 'Platform')),
                    MkPickerField(
                      value: MkOptions.labelOf(o.platforms, _platform),
                      placeholder: '',
                      onTap: () async {
                        final k = await mkPickOption(context, t('المنصة', 'Platform'), o.platforms, selected: _platform);
                        if (k != null) setState(() => _platform = k);
                      },
                    ),
                  ],
                ),
              ),
              SizedBox(width: ds.spacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MkLabel(t('النوع', 'Format')),
                    MkPickerField(
                      value: MkOptions.labelOf(o.formats, _format),
                      placeholder: '',
                      onTap: () async {
                        final k = await mkPickOption(context, t('النوع', 'Format'), o.formats, selected: _format);
                        if (k != null) setState(() => _format = k);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MkLabel(t('تاريخ النشر', 'Publish date')),
                    MkPickerField(
                      value: mkYmd(_date),
                      placeholder: '',
                      onTap: () async {
                        final d = await mkPickDate(context, initial: _date);
                        if (d != null) setState(() => _date = d);
                      },
                    ),
                  ],
                ),
              ),
              SizedBox(width: ds.spacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MkLabel(t('الوقت (اختياري)', 'Time (optional)')),
                    PlainInput(controller: _time, hint: '18:30', number: true),
                  ],
                ),
              ),
            ],
          ),
          MkLabel(t('الحالة', 'Status')),
          MkPickerField(
            value: MkOptions.labelOf(o.postStatuses, _status),
            placeholder: '',
            onTap: () async {
              final k = await mkPickOption(context, t('الحالة', 'Status'), o.postStatuses, selected: _status);
              if (k != null) setState(() => _status = k);
            },
          ),
          MkLabel(t('المسؤول', 'Assignee')),
          MkPickerField(
            value: teamName(_assigneeId),
            placeholder: t('الافتراضي (الأدمن)', 'Default (admin)'),
            onClear: () => setState(() => _assigneeId = null),
            onTap: () async {
              final k = await mkPickOption(
                context,
                t('المسؤول', 'Assignee'),
                [for (final p in o.team) MkOption('${p.id}', p.name)],
                selected: _assigneeId?.toString(),
              );
              if (k != null) setState(() => _assigneeId = int.tryParse(k));
            },
          ),
          MkLabel(t('النص (الكابشن)', 'Caption')),
          MkTextArea(controller: _caption, minLines: 4),
          MkLabel(t('رابط مرجع / إلهام (اختياري)', 'Reference link (optional)')),
          PlainInput(controller: _sourceUrl, hint: 'https://'),
          if (_editing) ...[
            MkLabel(t('رابط المنشور بعد النشر (اختياري)', 'Published link (optional)')),
            PlainInput(controller: _link, hint: 'https://'),
          ],
          MkLabel(t('ملاحظات (اختياري)', 'Notes (optional)')),
          MkTextArea(controller: _notes, minLines: 2),
          MkLabel(t('مرفقات', 'Attachments')),
          MkFilesField(files: _files, onChanged: (f) => setState(() => _files = f)),
          MkMessage(_error),
          SizedBox(height: ds.spacing.md),
          DSButton(
            label: _saving ? t('جارٍ الحفظ...', 'Saving...') : t('حفظ', 'Save'),
            expanded: true,
            size: DSButtonSize.large,
            onPressed: _saving ? null : _save,
          ),
          SizedBox(height: ds.spacing.xl),
        ],
      ),
    );
  }
}

/// Opens the occasion form for [date] (used from the home screen too).
Future<bool> mkQuickOccasion(BuildContext context, DateTime date) => mkAddOccasion(context, date: date);
