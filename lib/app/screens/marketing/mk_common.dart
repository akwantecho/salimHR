import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:video_player/video_player.dart';

import '../../../design_system/components/line_icons.dart';
import '../../../design_system/ds_provider.dart';
import '../../../design_system/primitives/ds_button.dart';
import '../../../design_system/primitives/ds_card.dart';
import '../../../design_system/primitives/ds_text.dart';
import '../../../models/marketing.dart';
import '../../../services/api_provider.dart';
import '../../../services/marketing_service.dart';
import '../../../utils/currency.dart';
import '../../i18n.dart';

// Shared building blocks for the marketing section screens.

// ==================== dates & formats ====================

String mkMonthKey(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';

String mkYmd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? mkParseDate(String? s) => s == null ? null : DateTime.tryParse(s)?.toLocal();

const _arMonths = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];
const _enMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

bool mkIsAr(BuildContext context) => tr(context, ar: 'ar', en: 'en') == 'ar';

String mkMonthName(BuildContext context, DateTime m) =>
    '${(mkIsAr(context) ? _arMonths : _enMonths)[m.month - 1]} ${m.year}';

/// "13 نوفمبر" style short date from `YYYY-MM-DD`.
String mkShortDate(BuildContext context, String? ymd) {
  final d = mkParseDate(ymd);
  if (d == null) return ymd ?? '';
  return '${d.day} ${(mkIsAr(context) ? _arMonths : _enMonths)[d.month - 1]}';
}

/// "13/11 10:30" from an ISO datetime.
String mkDateTime(String? iso) {
  final d = mkParseDate(iso);
  if (d == null) return iso ?? '';
  return '${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String mkMoney(BuildContext context, num v) =>
    tr(context, ar: '${v.toStringAsFixed(3)} $omrSign', en: '$omrSign ${v.toStringAsFixed(3)}');

// ==================== colours ====================

Color mkPostStatusColor(String status) {
  switch (status) {
    case 'idea':
      return const Color(0xFF94A3B8);
    case 'idea_review':
      return const Color(0xFFA855F7);
    case 'in_progress':
      return const Color(0xFF3B82F6);
    case 'review':
      return const Color(0xFFF59E0B);
    case 'ready':
      return const Color(0xFF10B981);
    case 'published':
      return const Color(0xFF6366F1);
    default:
      return const Color(0xFF94A3B8);
  }
}

Color mkLeadStageColor(String stage) {
  switch (stage) {
    case 'new':
      return const Color(0xFF3B82F6);
    case 'contacted':
      return const Color(0xFFF59E0B);
    case 'booked':
      return const Color(0xFFA855F7);
    case 'converted':
      return const Color(0xFF10B981);
    case 'lost':
      return const Color(0xFF94A3B8);
    default:
      return const Color(0xFF94A3B8);
  }
}

Color mkOccasionColor(String kind) {
  switch (kind) {
    case 'holiday':
      return const Color(0xFFEF4444);
    case 'national':
      return const Color(0xFF10B981);
    case 'religious':
      return const Color(0xFF6366F1);
    case 'health':
      return const Color(0xFF0EA5E9);
    default:
      return const Color(0xFFF59E0B);
  }
}

const mkRed = Color(0xFFEF4444);
const mkGreen = Color(0xFF10B981);
const mkOrange = Color(0xFFF97316);

// ==================== navigation ====================

Future<T?> mkPush<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(PageRouteBuilder(pageBuilder: (_, _, _) => page));

/// Shows a modal page over the current one (dimmed background).
Future<T?> mkSheet<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: const Color(0x99000000),
        pageBuilder: (_, _, _) => page,
      ),
    );

// ==================== page frame ====================

/// Pushed-page frame: back arrow, title, optional trailing actions,
/// keyboard-aware bottom padding.
class MkPage extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  final VoidCallback? onBack;

  const MkPage({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.onBack,
  });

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
                    onTap: onBack ?? () => Navigator.of(context).pop(),
                    behavior: HitTestBehavior.opaque,
                    child: DSLineIcon(
                      type: LineIconType.arrowBack,
                      color: ds.colors.primary,
                      size: ds.spacing.lg,
                    ),
                  ),
                  SizedBox(width: ds.spacing.md),
                  Expanded(child: DSText(title, role: DSTextRole.headline, maxLines: 1)),
                  ...actions,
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

// ==================== small widgets ====================

class MkChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;

  const MkChip({super.key, required this.label, required this.selected, this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final c = color ?? ds.colors.primary;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(horizontal: ds.spacing.md, vertical: ds.spacing.xs),
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          color: selected ? c : ds.colors.surfaceAlt,
          borderRadius: BorderRadius.circular(ds.radii.pill),
          border: Border.all(color: selected ? c : ds.colors.border),
        ),
        child: DSText(label,
            role: DSTextRole.caption,
            maxLines: 1,
            color: selected ? const Color(0xFFFFFFFF) : ds.colors.textPrimary),
      ),
    );
  }
}

/// A horizontally scrolling row of [MkChip]s.
class MkChipRow extends StatelessWidget {
  final List<Widget> chips;

  const MkChipRow({super.key, required this.chips});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < chips.length; i++) ...[
            if (i > 0) SizedBox(width: ds.spacing.xs),
            chips[i],
          ],
        ],
      ),
    );
  }
}

class MkPill extends StatelessWidget {
  final String label;
  final Color color;

  const MkPill({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Container(
      padding: EdgeInsetsDirectional.symmetric(horizontal: ds.spacing.xs, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(ds.radii.small),
      ),
      child: DSText(label, role: DSTextRole.caption, color: color, maxLines: 1),
    );
  }
}

class MkSection extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final Widget? trailing;

  const MkSection({super.key, this.title, required this.children, this.trailing});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(child: DSText(title!, role: DSTextRole.label, color: ds.colors.primary)),
                ?trailing,
              ],
            ),
            SizedBox(height: ds.spacing.sm),
          ],
          ...children,
        ],
      ),
    );
  }
}

class MkInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const MkInfoRow(this.label, this.value, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: ds.spacing.xs / 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DSText('$label: ', role: DSTextRole.body, color: ds.colors.textSecondary),
          Expanded(child: DSText(value, role: DSTextRole.body, color: color)),
        ],
      ),
    );
  }
}

class MkLabel extends StatelessWidget {
  final String text;

  const MkLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: ds.spacing.xs, top: ds.spacing.sm),
      child: DSText(text, role: DSTextRole.caption, color: ds.colors.textSecondary),
    );
  }
}

/// Red error / green notice line. Renders nothing for null text.
class MkMessage extends StatelessWidget {
  final String? text;
  final bool error;

  const MkMessage(this.text, {super.key, this.error = true});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    if (text == null || text!.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsetsDirectional.only(top: ds.spacing.xs, bottom: ds.spacing.xs),
      child: DSText(text!, role: DSTextRole.caption, color: error ? mkRed : mkGreen),
    );
  }
}

class MkIconTap extends StatelessWidget {
  final LineIconType icon;
  final VoidCallback? onTap;
  final Color? color;

  const MkIconTap({super.key, required this.icon, this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: onTap == null ? 0.3 : 1,
        child: Padding(
          padding: EdgeInsetsDirectional.all(ds.spacing.xs),
          child: DSLineIcon(type: icon, color: color ?? ds.colors.primary, size: ds.spacing.md),
        ),
      ),
    );
  }
}

/// Colored stat tile (title + big value).
class MkStat extends StatelessWidget {
  final String title;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  const MkStat({super.key, required this.title, required this.value, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsetsDirectional.all(ds.spacing.sm),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(ds.radii.large),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DSText(title, role: DSTextRole.caption, color: ds.colors.textSecondary, maxLines: 1),
            SizedBox(height: ds.spacing.xs),
            DSText(value, role: DSTextRole.title, color: color, maxLines: 1),
          ],
        ),
      ),
    );
  }
}

/// Thin progress bar, 0..1.
class MkProgressBar extends StatelessWidget {
  final double value;
  final Color color;

  const MkProgressBar({super.key, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(ds.radii.pill),
      child: Container(
        height: 8,
        color: ds.colors.surfaceAlt,
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0, 1).toDouble(),
          child: Container(color: color),
        ),
      ),
    );
  }
}

/// Red danger button (delete etc.).
class MkDangerButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const MkDangerButton({super.key, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsetsDirectional.all(ds.spacing.sm),
        decoration: BoxDecoration(
          color: mkRed.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(ds.radii.medium),
          border: Border.all(color: mkRed.withValues(alpha: 0.3)),
        ),
        child: Center(child: DSText(label, role: DSTextRole.label, color: mkRed)),
      ),
    );
  }
}

/// A tappable field showing a value (or placeholder) — opens a picker.
class MkPickerField extends StatelessWidget {
  final String? value;
  final String placeholder;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const MkPickerField({
    super.key,
    required this.value,
    required this.placeholder,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(horizontal: ds.spacing.md, vertical: ds.spacing.sm),
        decoration: BoxDecoration(
          color: ds.colors.surfaceAlt,
          borderRadius: BorderRadius.circular(ds.radii.medium),
          border: Border.all(color: ds.colors.border, width: 1.2),
        ),
        child: Row(
          children: [
            Expanded(
              child: DSText(value ?? placeholder,
                  role: DSTextRole.body,
                  maxLines: 1,
                  color: value == null ? ds.colors.textMuted : ds.colors.textPrimary),
            ),
            if (value != null && onClear != null)
              MkIconTap(icon: LineIconType.trash, color: ds.colors.textMuted, onTap: onClear),
          ],
        ),
      ),
    );
  }
}

/// Picks one option from a list in a modal sheet. Returns its key.
Future<String?> mkPickOption(BuildContext context, String title, List<MkOption> options,
    {String? selected}) {
  return mkSheet<String>(
    context,
    _OptionSheet(title: title, options: options, selected: selected),
  );
}

class _OptionSheet extends StatelessWidget {
  final String title;
  final List<MkOption> options;
  final String? selected;

  const _OptionSheet({required this.title, required this.options, this.selected});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        padding: EdgeInsetsDirectional.all(ds.spacing.lg),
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
              DSText(title, role: DSTextRole.title),
              SizedBox(height: ds.spacing.sm),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final o in options)
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(o.key),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: EdgeInsetsDirectional.symmetric(vertical: ds.spacing.sm),
                          child: Row(
                            children: [
                              Expanded(child: DSText(o.label, role: DSTextRole.body)),
                              if (o.key == selected)
                                DSLineIcon(type: LineIconType.check, color: ds.colors.primary, size: ds.spacing.md),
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

// ==================== month switcher & grid ====================

class MkMonthSwitcher extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  const MkMonthSwitcher({super.key, required this.month, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return DSCard(
      padding: EdgeInsetsDirectional.all(ds.spacing.xs),
      child: Row(
        children: [
          MkIconTap(
            icon: LineIconType.arrowBack,
            onTap: () => onChanged(DateTime(month.year, month.month - 1)),
          ),
          Expanded(child: Center(child: DSText(mkMonthName(context, month), role: DSTextRole.title))),
          Transform.flip(
            flipX: true,
            child: MkIconTap(
              icon: LineIconType.arrowBack,
              onTap: () => onChanged(DateTime(month.year, month.month + 1)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Month calendar grid (Saturday-first, as in Oman). Each day can carry up to
/// a few colored dots ([dots]) and is tappable.
class MkMonthGrid extends StatelessWidget {
  final DateTime month;
  final DateTime? selected;
  final Map<int, List<Color>> dots;
  final ValueChanged<DateTime> onTap;

  /// Days before this are greyed and not tappable.
  final DateTime? minDate;

  const MkMonthGrid({
    super.key,
    required this.month,
    required this.onTap,
    this.selected,
    this.dots = const {},
    this.minDate,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final first = DateTime(month.year, month.month);
    final days = DateTime(month.year, month.month + 1, 0).day;
    // DateTime.weekday: Mon=1..Sun=7 → Saturday-first column 0..6.
    final lead = (first.weekday + 1) % 7;
    final today = DateTime.now();
    final heads = mkIsAr(context)
        ? const ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج']
        : const ['Sa', 'Su', 'Mo', 'Tu', 'We', 'Th', 'Fr'];
    final cells = <Widget>[
      for (final h in heads)
        Center(child: DSText(h, role: DSTextRole.caption, color: ds.colors.textMuted)),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++) _dayCell(context, DateTime(month.year, month.month, d), today),
    ];
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      rows.add(Row(
        children: [
          for (var c = 0; c < 7; c++)
            Expanded(child: i + c < cells.length ? cells[i + c] : const SizedBox.shrink()),
        ],
      ));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  Widget _dayCell(BuildContext context, DateTime day, DateTime today) {
    final ds = DSProvider.of(context);
    final isToday = day.year == today.year && day.month == today.month && day.day == today.day;
    final isSel = selected != null &&
        day.year == selected!.year && day.month == selected!.month && day.day == selected!.day;
    final disabled = minDate != null &&
        day.isBefore(DateTime(minDate!.year, minDate!.month, minDate!.day));
    final marks = dots[day.day] ?? const <Color>[];
    return GestureDetector(
      onTap: disabled ? null : () => onTap(day),
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 44,
        margin: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: isSel ? ds.colors.primary : (isToday ? ds.colors.primary.withValues(alpha: 0.1) : null),
          borderRadius: BorderRadius.circular(ds.radii.medium),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DSText('${day.day}',
                role: DSTextRole.body,
                color: isSel
                    ? const Color(0xFFFFFFFF)
                    : disabled
                        ? ds.colors.textMuted.withValues(alpha: 0.4)
                        : ds.colors.textPrimary),
            if (marks.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final c in marks.take(4))
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        color: isSel ? const Color(0xFFFFFFFF) : c,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Date picker sheet (month grid). Returns the chosen day or null.
Future<DateTime?> mkPickDate(BuildContext context, {DateTime? initial, DateTime? minDate, String? title}) {
  return mkSheet<DateTime>(context, _DatePickerSheet(initial: initial, minDate: minDate, title: title));
}

class _DatePickerSheet extends StatefulWidget {
  final DateTime? initial;
  final DateTime? minDate;
  final String? title;

  const _DatePickerSheet({this.initial, this.minDate, this.title});

  @override
  State<_DatePickerSheet> createState() => _DatePickerSheetState();
}

class _DatePickerSheetState extends State<_DatePickerSheet> {
  late DateTime _month = DateTime((widget.initial ?? DateTime.now()).year, (widget.initial ?? DateTime.now()).month);

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: EdgeInsetsDirectional.all(ds.spacing.lg),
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
              DSText(widget.title ?? tr(context, ar: 'اختر التاريخ', en: 'Pick a date'), role: DSTextRole.title),
              SizedBox(height: ds.spacing.sm),
              MkMonthSwitcher(month: _month, onChanged: (m) => setState(() => _month = m)),
              SizedBox(height: ds.spacing.sm),
              MkMonthGrid(
                month: _month,
                selected: widget.initial,
                minDate: widget.minDate,
                onTap: (d) => Navigator.of(context).pop(d),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== protected assets ====================

Map<String, String> mkAuthHeaders(BuildContext context) {
  final token = context.apiClient.cachedToken;
  return {if (token != null) 'Authorization': 'Bearer $token', 'Accept': '*/*'};
}

/// Image from a protected marketing asset URL (sends the Bearer token).
class MkAuthImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? height;
  final double? width;

  const MkAuthImage(this.url, {super.key, this.fit = BoxFit.cover, this.height, this.width});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Image.network(
      url,
      headers: mkAuthHeaders(context),
      fit: fit,
      height: height,
      width: width,
      errorBuilder: (_, _, _) => Container(
        height: height,
        width: width,
        color: ds.colors.surfaceAlt,
        child: Center(child: DSLineIcon(type: LineIconType.bookmark, color: ds.colors.textMuted)),
      ),
    );
  }
}

/// Inline video player for a protected asset URL: tap to play/pause.
class MkVideoPlayer extends StatefulWidget {
  final String url;

  const MkVideoPlayer(this.url, {super.key});

  @override
  State<MkVideoPlayer> createState() => _MkVideoPlayerState();
}

class _MkVideoPlayerState extends State<MkVideoPlayer> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final c = VideoPlayerController.networkUrl(Uri.parse(widget.url),
          httpHeaders: mkAuthHeaders(context));
      try {
        await c.initialize();
        c.addListener(() {
          if (mounted) setState(() {});
        });
        if (mounted) setState(() => _c = c);
      } catch (_) {
        await c.dispose();
        if (mounted) setState(() => _failed = true);
      }
    });
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final c = _c;
    if (_failed) {
      return Container(
        height: 200,
        color: const Color(0xFF000000),
        child: Center(
          child: DSText(tr(context, ar: 'تعذّر تشغيل الفيديو', en: 'Could not play the video'),
              role: DSTextRole.caption, color: const Color(0xFFFFFFFF)),
        ),
      );
    }
    if (c == null) {
      return Container(
        height: 200,
        color: const Color(0xFF000000),
        child: Center(
          child: DSText(tr(context, ar: 'جارٍ تحميل الفيديو...', en: 'Loading video...'),
              role: DSTextRole.caption, color: const Color(0xFFFFFFFF)),
        ),
      );
    }
    final pos = c.value.position;
    final dur = c.value.duration;
    String fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    return GestureDetector(
      onTap: () => c.value.isPlaying ? c.pause() : c.play(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
          if (!c.value.isPlaying)
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
              child: Center(
                child: Transform.flip(
                  flipX: ds.textDirection == TextDirection.rtl,
                  child: const DSLineIcon(type: LineIconType.send, color: Color(0xFFFFFFFF)),
                ),
              ),
            ),
          PositionedDirectional(
            bottom: 6,
            end: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              color: const Color(0x99000000),
              child: DSText('${fmt(pos)} / ${fmt(dur)}',
                  role: DSTextRole.caption, color: const Color(0xFFFFFFFF)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens an asset: images and videos full screen in the app, documents
/// downloaded (with the token) and handed to the system viewer.
Future<void> mkOpenAsset(BuildContext context, MkAsset asset) async {
  if (asset.isImage || asset.isVideo) {
    await mkPush(context, _AssetViewer(asset: asset));
    return;
  }
  final svc = context.marketingService;
  final file = await svc.downloadAsset(asset);
  if (file != null) await OpenFilex.open(file.path);
}

class _AssetViewer extends StatelessWidget {
  final MkAsset asset;

  const _AssetViewer({required this.asset});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF000000),
      child: SafeArea(
        child: Stack(
          children: [
            Center(
              child: asset.isVideo
                  ? MkVideoPlayer(asset.url)
                  : InteractiveViewer(child: MkAuthImage(asset.url, fit: BoxFit.contain)),
            ),
            PositionedDirectional(
              top: 8,
              start: 8,
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
                  child: const DSLineIcon(type: LineIconType.arrowBack, color: Color(0xFFFFFFFF), size: 22),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thumbnail tile for an asset: tap opens it; optional delete.
class MkAssetTile extends StatelessWidget {
  final MkAsset asset;
  final VoidCallback? onDelete;
  final double size;

  const MkAssetTile({super.key, required this.asset, this.onDelete, this.size = 96});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final a = asset;
    Widget thumb;
    if (a.isImage) {
      thumb = MkAuthImage(a.url, width: size, height: size);
    } else {
      thumb = Container(
        width: size,
        height: size,
        color: a.isVideo ? const Color(0xFF111827) : ds.colors.surfaceAlt,
        padding: EdgeInsetsDirectional.all(ds.spacing.xs),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DSText(a.isVideo ? '▶' : a.extension.toUpperCase(),
                role: DSTextRole.title,
                color: a.isVideo ? const Color(0xFFFFFFFF) : ds.colors.primary),
            SizedBox(height: ds.spacing.xs / 2),
            DSText(a.title,
                role: DSTextRole.caption,
                maxLines: 1,
                color: a.isVideo ? const Color(0xFFFFFFFF) : ds.colors.textSecondary),
          ],
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          GestureDetector(
            onTap: () => mkOpenAsset(context, a),
            child: ClipRRect(borderRadius: BorderRadius.circular(ds.radii.medium), child: thumb),
          ),
          if (onDelete != null)
            PositionedDirectional(
              top: 2,
              end: 2,
              child: GestureDetector(
                onTap: onDelete,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(color: Color(0xCCEF4444), shape: BoxShape.circle),
                  child: const DSLineIcon(type: LineIconType.trash, color: Color(0xFFFFFFFF), size: 14),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A row of local (not yet uploaded) files with remove buttons.
class MkUploadList extends StatelessWidget {
  final List<MkUpload> files;
  final ValueChanged<int> onRemove;

  const MkUploadList({super.key, required this.files, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return Wrap(
      spacing: ds.spacing.xs,
      runSpacing: ds.spacing.xs,
      children: [
        for (var i = 0; i < files.length; i++)
          Container(
            padding: EdgeInsetsDirectional.only(start: ds.spacing.sm, end: ds.spacing.xs, top: 2, bottom: 2),
            decoration: BoxDecoration(
              color: ds.colors.surfaceAlt,
              borderRadius: BorderRadius.circular(ds.radii.pill),
              border: Border.all(color: ds.colors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: DSText(files[i].filename, role: DSTextRole.caption, maxLines: 1),
                ),
                MkIconTap(icon: LineIconType.trash, color: mkRed, onTap: () => onRemove(i)),
              ],
            ),
          ),
      ],
    );
  }
}

// ==================== picking files ====================

const mkMaxFileBytes = 50 * 1024 * 1024;
const mkMaxVideoSeconds = 60;
const _allowedExt = {
  'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'mp4', 'mov',
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
};

/// The outcome of picking files: what passed the checks, plus why any were
/// refused (too big, too long a video, unsupported type).
class MkPickResult {
  final List<MkUpload> files;
  final String? problem;

  const MkPickResult(this.files, this.problem);
}

/// Lets the user pick photos/videos/documents for a post, checking the
/// server's rules on the device first: ≤ 50 MB each, MP4/MOV videos ≤ 60 s.
Future<MkPickResult?> mkPickFiles(BuildContext context) async {
  String t(String ar, String en) => tr(context, ar: ar, en: en);
  final source = await mkPickOption(context, t('إضافة ملف', 'Add a file'), [
    MkOption('camera', t('تصوير صورة', 'Take a photo')),
    MkOption('gallery', t('صور من المعرض', 'Photos from gallery')),
    MkOption('video', t('فيديو من المعرض (حتى دقيقة)', 'Video from gallery (up to a minute)')),
    MkOption('record', t('تصوير فيديو (حتى دقيقة)', 'Record a video (up to a minute)')),
    MkOption('file', t('ملف (PDF / Word / Excel / PowerPoint)', 'File (PDF / Office)')),
  ]);
  if (source == null || !context.mounted) return null;

  final picked = <(String name, String? path, Future<Uint8List> Function() bytes, int size)>[];
  final picker = ImagePicker();
  switch (source) {
    case 'camera':
      final x = await picker.pickImage(source: ImageSource.camera, imageQuality: 85);
      if (x != null) picked.add((x.name, x.path, x.readAsBytes, await x.length()));
    case 'gallery':
      for (final x in await picker.pickMultiImage(imageQuality: 85)) {
        picked.add((x.name, x.path, x.readAsBytes, await x.length()));
      }
    case 'video':
    case 'record':
      final x = await picker.pickVideo(
        source: source == 'record' ? ImageSource.camera : ImageSource.gallery,
        maxDuration: const Duration(seconds: mkMaxVideoSeconds),
      );
      if (x != null) picked.add((x.name, x.path, x.readAsBytes, await x.length()));
    case 'file':
      final res = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: _allowedExt.toList(),
      );
      for (final f in res?.files ?? const <PlatformFile>[]) {
        final p = f.path;
        if (p == null) continue;
        picked.add((f.name, p, () => File(p).readAsBytes(), f.size));
      }
  }

  final ok = <MkUpload>[];
  final problems = <String>[];
  for (final (name, path, readBytes, size) in picked) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    if (!_allowedExt.contains(ext)) {
      problems.add(t('«$name»: نوع غير مدعوم', '«$name»: unsupported type'));
      continue;
    }
    if (size > mkMaxFileBytes) {
      problems.add(t('«$name» أكبر من 50 ميجا', '«$name» is over 50 MB'));
      continue;
    }
    if ((ext == 'mp4' || ext == 'mov') && path != null) {
      final secs = await mkVideoSeconds(path);
      if (secs == null) {
        problems.add(t('ما قدرنا نقرأ طول «$name» — ارفعه MP4 أو MOV', 'Couldn’t read the length of «$name»'));
        continue;
      }
      if (secs > mkMaxVideoSeconds + 0.5) {
        problems.add(t('«$name» طوله ${secs.round()} ثانية — الحد دقيقة', '«$name» is ${secs.round()} s — the limit is a minute'));
        continue;
      }
    }
    ok.add(MkUpload(bytes: await readBytes(), filename: name, path: path));
  }
  return MkPickResult(ok, problems.isEmpty ? null : problems.join('\n'));
}

/// A local video's length in seconds (null if unreadable).
Future<double?> mkVideoSeconds(String path) async {
  final c = VideoPlayerController.file(File(path));
  try {
    await c.initialize();
    return c.value.duration.inMilliseconds / 1000;
  } catch (_) {
    return null;
  } finally {
    await c.dispose();
  }
}

/// Shared "Add files" button + list, used by the post editor and the submit
/// sheet. [onChanged] receives the full list.
class MkFilesField extends StatefulWidget {
  final List<MkUpload> files;
  final ValueChanged<List<MkUpload>> onChanged;
  final String? label;

  const MkFilesField({super.key, required this.files, required this.onChanged, this.label});

  @override
  State<MkFilesField> createState() => _MkFilesFieldState();
}

class _MkFilesFieldState extends State<MkFilesField> {
  String? _problem;

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    String t(String ar, String en) => tr(context, ar: ar, en: en);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.files.isNotEmpty) ...[
          MkUploadList(
            files: widget.files,
            onRemove: (i) => widget.onChanged([...widget.files]..removeAt(i)),
          ),
          SizedBox(height: ds.spacing.sm),
        ],
        DSButton(
          label: widget.label ?? t('إضافة صور / فيديو / ملفات', 'Add photos / video / files'),
          variant: DSButtonVariant.ghost,
          leading: DSLineIcon(type: LineIconType.plus, color: ds.colors.primary, size: ds.spacing.md),
          onPressed: widget.files.length >= 10
              ? null
              : () async {
                  final r = await mkPickFiles(context);
                  if (r == null || !mounted) return;
                  setState(() => _problem = r.problem);
                  final all = [...widget.files, ...r.files];
                  widget.onChanged(all.take(10).toList());
                },
        ),
        DSText(t('حتى 10 ملفات، 50 ميجا للملف، والفيديو MP4/MOV حتى دقيقة',
                'Up to 10 files, 50 MB each; video MP4/MOV up to a minute'),
            role: DSTextRole.caption, color: ds.colors.textMuted),
        MkMessage(_problem),
      ],
    );
  }
}

/// Multi-line text field (captions, notes). The app has no Material TextField.
class MkTextArea extends StatefulWidget {
  final TextEditingController controller;
  final String? hint;
  final int minLines;

  const MkTextArea({super.key, required this.controller, this.hint, this.minLines = 3});

  @override
  State<MkTextArea> createState() => _MkTextAreaState();
}

class _MkTextAreaState extends State<MkTextArea> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(MkTextArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focus.dispose();
    super.dispose();
  }

  void _onText() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    return GestureDetector(
      onTap: _focus.requestFocus,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(horizontal: ds.spacing.md, vertical: ds.spacing.sm),
        decoration: BoxDecoration(
          color: ds.colors.surfaceAlt,
          borderRadius: BorderRadius.circular(ds.radii.medium),
          border: Border.all(color: ds.colors.border, width: 1.2),
        ),
        child: Stack(
          children: [
            if (widget.hint != null && widget.controller.text.isEmpty)
              IgnorePointer(
                child: DSText(widget.hint!, role: DSTextRole.body, color: ds.colors.textMuted),
              ),
            EditableText(
              controller: widget.controller,
              focusNode: _focus,
              style: ds.typography.body.copyWith(color: ds.colors.textPrimary),
              cursorColor: ds.colors.primary,
              backgroundCursorColor: ds.colors.textMuted,
              keyboardType: TextInputType.multiline,
              maxLines: null,
              minLines: widget.minLines,
              textAlign: ds.textDirection == TextDirection.rtl ? TextAlign.right : TextAlign.left,
            ),
          ],
        ),
      ),
    );
  }
}
