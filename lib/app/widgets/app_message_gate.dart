import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/ds_provider.dart';
import '../../design_system/primitives/ds_button.dart';
import '../../design_system/primitives/ds_text.dart';
import '../../models/models.dart';
import '../../services/api_provider.dart';
import '../app_state.dart';
import '../i18n.dart';

const _storage = FlutterSecureStorage();
const _kDismissedNotice = 'notice_dismissed_id';
const _kSkippedUpdate = 'update_skipped_code';
const _defaultStoreUrl =
    'https://play.google.com/store/apps/details?id=com.akwan.salimerp';

/// True while the gate is running, so a resume during startup doesn't stack
/// a second copy of the same dialog.
bool _gateRunning = false;

/// After login (and whenever the app comes back to the foreground), fetch
/// the admin-controlled app-open messages and show, in order: a blocking
/// "must update" prompt, else a dismissible "update available" prompt, then
/// a one-time announcement. Fails silent — an error never blocks the app.
Future<void> runAppMessageGate(BuildContext context) async {
  if (_gateRunning) return;
  _gateRunning = true;
  try {
    await _runGate(context);
  } catch (e, st) {
    debugPrint('App message gate failed: $e\n$st');
  } finally {
    _gateRunning = false;
  }
}

/// What makes an announcement "the same one": its id plus its text, so
/// editing the message in the panel shows it again even if the id field was
/// left as is (or empty — the server then sends a fixed "announcement").
String _noticeFingerprint(AppNotice n) =>
    '${n.id}\u0000${n.title ?? ''}\u0000${n.message}';

Future<void> _runGate(BuildContext context) async {
  final meta = await context.hrService.fetchAppMeta(
    lang: AppScope.of(context).locale.languageCode,
  );
  if (!context.mounted) return;

  String current = '0.0.0';
  try {
    final info = await PackageInfo.fromPlatform();
    current = info.version; // e.g. "1.0.0"
  } catch (_) {}
  if (!context.mounted) return;

  final status = meta.status;
  if (status != null) {
    // 1) Maintenance — blocking, cannot be dismissed.
    if (status.maintenanceEnabled) {
      await _showMaintenanceDialog(context, status);
      return;
    }
    // 2) Force update — blocking.
    if (status.forceRequired(current)) {
      await _showUpdateDialog(context, status, force: true);
      return;
    }
    // 3) Soft update — dismissible, shown once per version (either button
    //    dismisses it for this version so it doesn't nag on every launch).
    if (status.softAvailable(current)) {
      final skipped = await _storage.read(key: _kSkippedUpdate);
      if (skipped != status.latest) {
        if (!context.mounted) return;
        await _showUpdateDialog(context, status, force: false);
        await _storage.write(key: _kSkippedUpdate, value: status.latest ?? '');
      }
    }
  }

  // 4) Announcement — shown once per id.
  final notice = meta.notice;
  if (notice != null && context.mounted) {
    final dismissed = await _storage.read(key: _kDismissedNotice);
    final fingerprint = _noticeFingerprint(notice);
    if (notice.dismissible && dismissed == fingerprint) return;
    if (!context.mounted) return;
    await _showNoticeDialog(context, notice);
    await _storage.write(key: _kDismissedNotice, value: fingerprint);
  }
}

Color _toneColor(String type) {
  switch (type) {
    case 'warning':
      return const Color(0xFFF59E0B);
    case 'success':
      return const Color(0xFF059669);
    default:
      return const Color(0xFF3B82F6);
  }
}

Future<void> _openStore(String? url) async {
  if (url == null || url.isEmpty) return;
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Returns true if the user tapped "Update".
Future<bool> _showUpdateDialog(
  BuildContext context,
  AppStatus status, {
  required bool force,
}) async {
  final result = await Navigator.of(context).push<bool>(
    PageRouteBuilder<bool>(
      opaque: false,
      barrierDismissible: !force,
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, _) => _MessageCard(
        tone: const Color(0xFF059669),
        force: force,
        title: tr(ctx,
            ar: force ? 'تحديث مطلوب' : 'تحديث متوفّر',
            en: force ? 'Update required' : 'Update available'),
        message: status.updateMessage ??
            tr(ctx,
                ar: force
                    ? 'يجب تحديث التطبيق للمتابعة.'
                    : 'يتوفّر إصدار جديد من التطبيق.',
                en: force
                    ? 'You must update the app to continue.'
                    : 'A new version of the app is available.'),
        primaryLabel: status.primaryLabel ??
            tr(ctx, ar: 'تحديث الآن', en: 'Update now'),
        onPrimary: () async {
          await _openStore(status.androidUrl ?? _defaultStoreUrl);
        },
        secondaryLabel: force
            ? null
            : (status.secondaryLabel ?? tr(ctx, ar: 'لاحقاً', en: 'Later')),
      ),
    ),
  );
  return result ?? false;
}

Future<void> _showMaintenanceDialog(BuildContext context, AppStatus status) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      barrierColor: const Color(0xCC000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, _) => _MessageCard(
        tone: const Color(0xFFF59E0B),
        force: true,
        title: tr(ctx, ar: 'صيانة مؤقتة', en: 'Under maintenance'),
        message: status.maintenanceMessage ??
            tr(ctx,
                ar: 'التطبيق تحت الصيانة حالياً، يرجى المحاولة لاحقاً.',
                en: 'The app is under maintenance. Please try again later.'),
        primaryLabel: tr(ctx, ar: 'إعادة المحاولة', en: 'Retry'),
        onPrimary: () async {
          // Re-run the gate; if maintenance is over, this dialog is replaced.
          if (ctx.mounted) {
            Navigator.of(ctx).pop();
            await _runGate(ctx);
          }
        },
        secondaryLabel: null,
      ),
    ),
  );
}

Future<void> _showNoticeDialog(BuildContext context, AppNotice notice) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: notice.dismissible,
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 150),
      // A non-dismissible announcement can't be closed by tapping outside or
      // Back, and comes back on every launch — but its button always closes
      // it. Only maintenance / force-update may lock the app.
      pageBuilder: (ctx, _, _) => _MessageCard(
        tone: _toneColor(notice.type),
        force: false,
        blockBack: !notice.dismissible,
        title: notice.title ?? tr(ctx, ar: 'إشعار', en: 'Notice'),
        message: notice.message,
        primaryLabel: notice.buttonLabel ?? tr(ctx, ar: 'حسناً', en: 'OK'),
        onPrimary: () async {},
        secondaryLabel: null,
      ),
    ),
  );
}

/// A centered message card used by both the update and announcement dialogs.
class _MessageCard extends StatelessWidget {
  final Color tone;
  final bool force;
  final String title;
  final String message;
  final String primaryLabel;
  final Future<void> Function() onPrimary;
  final String? secondaryLabel;

  /// Blocks Back without making the button stay open (see [force]).
  final bool blockBack;

  const _MessageCard({
    required this.tone,
    required this.force,
    this.blockBack = false,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final card = Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(ds.spacing.lg),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: EdgeInsetsDirectional.all(ds.spacing.lg),
          decoration: BoxDecoration(
            color: ds.colors.surface,
            borderRadius: BorderRadius.circular(ds.radii.xLarge),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 8,
                height: 8,
                margin: EdgeInsetsDirectional.only(bottom: ds.spacing.sm),
                decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
              ),
              DSText(title, role: DSTextRole.headline),
              SizedBox(height: ds.spacing.sm),
              DSText(message,
                  role: DSTextRole.body, color: ds.colors.textSecondary),
              SizedBox(height: ds.spacing.lg),
              DSButton(
                label: primaryLabel,
                variant: DSButtonVariant.primary,
                size: DSButtonSize.large,
                onPressed: () async {
                  await onPrimary();
                  // Force dialogs stay open (blocking); others close.
                  if (!force && context.mounted) {
                    Navigator.of(context).pop(true);
                  }
                },
              ),
              if (secondaryLabel != null) ...[
                SizedBox(height: ds.spacing.sm),
                DSButton(
                  label: secondaryLabel!,
                  variant: DSButtonVariant.ghost,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    // Block the Android back button when the dialog must not be dismissed.
    return PopScope(canPop: !force && !blockBack, child: card);
  }
}
