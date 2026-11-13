import 'package:flutter/widgets.dart';

import '../../../design_system/components/line_icons.dart';
import '../../../design_system/ds_provider.dart';
import '../../../design_system/primitives/ds_card.dart';
import '../../../design_system/primitives/ds_text.dart';
import '../../../models/marketing.dart';
import '../../../models/promo_banner.dart';
import '../../../services/api_provider.dart';
import '../../app_state.dart';
import '../../i18n.dart';
import '../../ui/blocks.dart';
import '../specialist_requests.dart' show LeaveRequestScreen;
import '../specialist_screens.dart' show PromoBannerCarousel;
import 'mk_common.dart';
import 'mk_leads.dart';
import 'mk_more.dart';
import 'mk_posts.dart';

// The marketing home: what needs attention now (leads, posts waiting,
// overdue), the coming week's posts, this month's budget and goals, and the
// next two weeks' occasions — plus links into every marketing section.

/// Admin entry to the marketing section (a pushed page around the home).
class MkHubScreen extends StatelessWidget {
  const MkHubScreen({super.key});

  @override
  Widget build(BuildContext context) => MkPage(
        title: tr(context, ar: 'التسويق', en: 'Marketing'),
        child: const MkHomeScreen(embedded: true),
      );
}

class MkHomeScreen extends StatefulWidget {
  /// True inside a shell/hub that already shows a title.
  final bool embedded;

  const MkHomeScreen({super.key, this.embedded = false});

  @override
  State<MkHomeScreen> createState() => _MkHomeScreenState();
}

class _MkHomeScreenState extends State<MkHomeScreen> {
  MkSummary? _summary;
  MkOptions _options = const MkOptions();
  List<PromoBanner> _banners = [];
  bool _loading = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// The officer's own account (not an admin browsing the section): gets
  /// the staff extras — banners and a leave request — like other employees.
  bool get _isOfficer => context.authService.currentUser?.marketingOnly ?? false;

  Future<void> _load() async {
    final svc = context.marketingService;
    final hr = context.hrService;
    final lang = AppScope.of(context).locale.languageCode;
    final results = await Future.wait<Object?>([
      svc.loadOptions(),
      svc.summary(),
      if (_isOfficer) hr.fetchPromoBanners(lang: lang),
    ]);
    if (!mounted) return;
    setState(() {
      if (results.length > 2) _banners = results[2] as List<PromoBanner>;
      _options = (results[0] as MkOptions?) ?? _options;
      _summary = results[1] as MkSummary? ?? _summary;
      _error = results[1] == null ? svc.error : null;
      _loading = false;
    });
  }

  Future<void> _go(Widget page) async {
    await mkPush(context, page);
    if (mounted) _load();
  }

  Future<void> _act(MkPost p, MkPostAction a) async {
    // Same flow as the calendar card: open the detail, which runs actions.
    await _go(MkPostDetailScreen(postId: p.id));
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    if (_loading) return const ShimmerLoading();
    final s = _summary;

    final links = <(String, LineIconType, Color, Widget)>[
      (t('تقويم المحتوى', 'Calendar'), LineIconType.calendar, const Color(0xFF6366F1), const MkCalendarScreen()),
      (t('العملاء المحتملون', 'Leads'), LineIconType.chat, const Color(0xFF3B82F6), const MkLeadsScreen()),
      (t('بنك الأفكار', 'Idea bank'), LineIconType.heart, const Color(0xFFF59E0B), const MkIdeasScreen()),
      (t('الميزانية', 'Budget'), LineIconType.chart, const Color(0xFF10B981), const MkBudgetScreen()),
      (t('المناسبات', 'Occasions'), LineIconType.bookmark, const Color(0xFFEF4444), const MkOccasionsScreen()),
      if (_isOfficer)
        (
          t('طلب إجازة', 'Leave request'),
          LineIconType.calendar,
          const Color(0xFF6366F1),
          Builder(builder: (ctx) => LeaveRequestScreen(onBack: () => Navigator.of(ctx).pop())),
        ),
      if (_options.canApprovePosts)
        (t('بانتظار موافقتك', 'To approve'), LineIconType.check, const Color(0xFFF97316), const MkAwaitingReviewScreen()),
    ];

    return ListView(
      children: [
        if (_banners.isNotEmpty) ...[
          PromoBannerCarousel(banners: _banners),
          SizedBox(height: ds.spacing.md),
        ],
        MkMessage(_error),
        MkMessage(_notice, error: false),
        // Quick links, 3 per row.
        for (var r = 0; r < links.length; r += 3) ...[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < 3; c++) ...[
                  if (c > 0) SizedBox(width: ds.spacing.sm),
                  Expanded(
                    child: r + c < links.length
                        ? _LinkCard(
                            label: links[r + c].$1,
                            icon: links[r + c].$2,
                            color: links[r + c].$3,
                            onTap: () => _go(links[r + c].$4),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: ds.spacing.sm),
        ],
        if (s != null) ...[
          SizedBox(height: ds.spacing.xs),
          // What needs attention.
          Row(
            children: [
              Expanded(
                child: MkStat(
                  title: t('عملاء مفتوحين', 'Open leads'),
                  value: '${s.leadsOpen}',
                  color: const Color(0xFF3B82F6),
                  onTap: () => _go(const MkLeadsScreen()),
                ),
              ),
              SizedBox(width: ds.spacing.sm),
              Expanded(
                child: MkStat(
                  title: t('متابعات متأخرة', 'Overdue follow-ups'),
                  value: '${s.leadsOverdue}',
                  color: s.leadsOverdue > 0 ? mkRed : mkGreen,
                  onTap: () => _go(const MkLeadsScreen()),
                ),
              ),
            ],
          ),
          SizedBox(height: ds.spacing.sm),
          Row(
            children: [
              Expanded(
                child: MkStat(
                  title: t('بانتظار الموافقة', 'Awaiting approval'),
                  value: '${s.awaitingReview}',
                  color: const Color(0xFFF59E0B),
                  onTap: _options.canApprovePosts
                      ? () => _go(const MkAwaitingReviewScreen())
                      : () => _go(const MkCalendarScreen()),
                ),
              ),
              SizedBox(width: ds.spacing.sm),
              Expanded(
                child: MkStat(
                  title: t('منشورات متأخرة', 'Overdue posts'),
                  value: '${s.postsOverdue}',
                  color: s.postsOverdue > 0 ? mkRed : mkGreen,
                  onTap: () => _go(const MkCalendarScreen()),
                ),
              ),
            ],
          ),
          SizedBox(height: ds.spacing.lg),
          // This week's posts.
          SectionHeader(title: t('منشورات الأسبوع', "This week's posts")),
          if (s.upcoming.isEmpty)
            DSText(t('ما فيه منشورات هالأسبوع', 'No posts this week'),
                role: DSTextRole.body, color: ds.colors.textSecondary),
          for (final p in s.upcoming) ...[
            MkPostCard(
              post: p,
              onTap: () => _go(MkPostDetailScreen(postId: p.id)),
              onAction: (a) => _act(p, a),
            ),
            SizedBox(height: ds.spacing.sm),
          ],
          SizedBox(height: ds.spacing.md),
          // Budget.
          SectionHeader(
            title: t('ميزانية الشهر', "This month's budget"),
            actionLabel: t('فتح', 'Open'),
            onAction: () => _go(const MkBudgetScreen()),
          ),
          if (s.budget == null)
            DSText(t('ما انحددت ميزانية هذا الشهر بعد', 'No budget set for this month yet'),
                role: DSTextRole.body, color: ds.colors.textSecondary)
          else
            _BudgetCard(budget: s.budget!, onTap: () => _go(const MkBudgetScreen())),
          SizedBox(height: ds.spacing.lg),
          // Goals.
          SectionHeader(title: t('أهداف الشهر', "This month's goals")),
          if (s.goals.where((g) => g.hasTarget).isEmpty)
            DSText(t('ما انحددت أهداف لهذا الشهر — تنحدد من الويب', 'No goals set — set them on the web'),
                role: DSTextRole.body, color: ds.colors.textSecondary),
          for (final g in s.goals.where((g) => g.hasTarget)) ...[
            _GoalRow(goal: g),
            SizedBox(height: ds.spacing.sm),
          ],
          SizedBox(height: ds.spacing.md),
          // Upcoming occasions: tap one to plan a post for it.
          SectionHeader(
            title: t('مناسبات قريبة (14 يوم)', 'Upcoming occasions (14 days)'),
            actionLabel: t('الكل', 'All'),
            onAction: () => _go(const MkOccasionsScreen()),
          ),
          if (s.upcomingOccasions.isEmpty)
            DSText(t('ما فيه مناسبات قريبة', 'No upcoming occasions'),
                role: DSTextRole.body, color: ds.colors.textSecondary),
          for (final o in s.upcomingOccasions) ...[
            GestureDetector(
              onTap: () async {
                final post = await mkPush<MkPost>(
                  context,
                  MkPostEditorScreen(date: mkParseDate(o.date), title: o.title),
                );
                if (post != null && mounted) {
                  setState(() => _notice = t('انضاف «${post.title}» للتقويم', 'Added «${post.title}»'));
                  _load();
                }
              },
              behavior: HitTestBehavior.opaque,
              child: DSCard(
                padding: EdgeInsetsDirectional.all(ds.spacing.sm),
                child: Row(
                  children: [
                    Container(
                      width: 4,
                      height: 32,
                      color: mkOccasionColor(o.kind),
                    ),
                    SizedBox(width: ds.spacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DSText(o.title, role: DSTextRole.label),
                          DSText(
                            [mkShortDate(context, o.date), ?o.kindLabel,
                              if (o.approx) t('تقريبي', 'approx.')].join(' · '),
                            role: DSTextRole.caption,
                            color: ds.colors.textMuted,
                          ),
                        ],
                      ),
                    ),
                    DSText(t('+ منشور', '+ Post'), role: DSTextRole.caption, color: ds.colors.primary),
                  ],
                ),
              ),
            ),
            SizedBox(height: ds.spacing.xs),
          ],
        ],
        SizedBox(height: ds.spacing.xl),
      ],
    );
  }
}

class _LinkCard extends StatelessWidget {
  final String label;
  final LineIconType icon;
  final Color color;
  final VoidCallback onTap;

  const _LinkCard({required this.label, required this.icon, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(vertical: ds.spacing.md, horizontal: ds.spacing.xs),
        decoration: BoxDecoration(
          color: ds.colors.surface,
          borderRadius: BorderRadius.circular(ds.radii.large),
          border: Border.all(color: ds.colors.border),
        ),
        child: Column(
          children: [
            Container(
              width: ds.spacing.xl,
              height: ds.spacing.xl,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(ds.radii.medium),
              ),
              child: Center(child: DSLineIcon(type: icon, color: color, size: ds.spacing.md)),
            ),
            SizedBox(height: ds.spacing.xs),
            DSText(label, role: DSTextRole.caption, color: ds.colors.textSecondary, maxLines: 1),
          ],
        ),
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  final MkBudget budget;
  final VoidCallback onTap;

  const _BudgetCard({required this.budget, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final b = budget;
    final used = b.amount <= 0 ? 0.0 : (b.allocated / b.amount).toDouble();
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
                Expanded(child: DSText(mkMoney(context, b.amount), role: DSTextRole.title)),
                MkPill(
                  label: b.statusLabel ?? b.status,
                  color: b.status == 'approved'
                      ? mkGreen
                      : b.status == 'returned'
                          ? mkRed
                          : const Color(0xFFF59E0B),
                ),
              ],
            ),
            SizedBox(height: ds.spacing.sm),
            MkProgressBar(value: used, color: used > 1 ? mkRed : ds.colors.primary),
            SizedBox(height: ds.spacing.xs),
            DSText(
              '${t('الموزّع', 'Allocated')} ${mkMoney(context, b.allocated)} · ${t('المتبقي', 'Left')} ${mkMoney(context, b.remaining)}',
              role: DSTextRole.caption,
              color: ds.colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalRow extends StatelessWidget {
  final MkGoal goal;

  const _GoalRow({required this.goal});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    final g = goal;
    final pct = (g.progress ?? 0).toDouble();
    // Spend is a ceiling: under target is the good side.
    final color = g.met == true
        ? mkGreen
        : g.ceiling
            ? mkRed
            : pct >= 50
                ? const Color(0xFFF59E0B)
                : mkRed;
    String v(num n) {
      if (g.ceiling) return mkMoney(context, n);
      return n % 1 == 0 ? '${n.toInt()}' : n.toStringAsFixed(1);
    }

    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: DSText(g.label, role: DSTextRole.label)),
              DSText('${pct.round()}%', role: DSTextRole.label, color: color),
            ],
          ),
          SizedBox(height: ds.spacing.xs),
          MkProgressBar(value: pct / 100, color: color),
          SizedBox(height: ds.spacing.xs),
          DSText(
            t('المحقّق ${v(g.actual)} من ${v(g.target!)}', '${v(g.actual)} of ${v(g.target!)}'),
            role: DSTextRole.caption,
            color: ds.colors.textSecondary,
          ),
        ],
      ),
    );
  }
}
