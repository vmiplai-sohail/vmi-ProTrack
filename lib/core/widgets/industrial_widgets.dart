import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../data/demo/demo_state.dart';
import '../../domain/entities/entities.dart';
import '../localization/app_strings.dart';
import '../theme/app_theme.dart';

class CompanyLogoMark extends StatelessWidget {
  const CompanyLogoMark({super.key, this.size = 38, this.light = false});

  final double size;
  final bool light;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: light ? Colors.white : AppColors.navy,
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: Text(
        'VM',
        style: TextStyle(
          color: light ? AppColors.navy : Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.38,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    if (AppConfig.environment == AppEnv.prod) return const SizedBox.shrink();
    final effectiveLabel = AppConfig.isDemo ? 'Demo Mode' : 'Test Environment';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppConfig.isDemo ? AppColors.orangeSoft : AppColors.blueSoft,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: (AppConfig.isDemo ? AppColors.orange : AppColors.blue)
              .withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            AppConfig.isDemo
                ? Icons.science_outlined
                : Icons.verified_user_outlined,
            size: 13,
            color: AppConfig.isDemo ? AppColors.orange : AppColors.blue,
          ),
          const SizedBox(width: 5),
          Text(
            effectiveLabel,
            style: TextStyle(
              color: AppConfig.isDemo
                  ? const Color(0xFFB45309)
                  : AppColors.navy,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class ConnectionBadge extends ConsumerWidget {
  const ConnectionBadge({super.key, this.interactive = true});
  final bool interactive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);
    final s = app.strings;
    final (color, bg, icon, text) = switch (app.connectionMode) {
      ConnectionMode.online => (
          AppColors.green,
          AppColors.greenSoft,
          Icons.wifi,
          s.online,
        ),
      ConnectionMode.offline => (
          AppColors.orange,
          AppColors.orangeSoft,
          Icons.wifi_off,
          s.offline,
        ),
      ConnectionMode.synchronizing => (
          AppColors.blue,
          AppColors.blueSoft,
          Icons.sync,
          s.synchronizing,
        ),
      ConnectionMode.syncAttention => (
          AppColors.red,
          AppColors.redSoft,
          Icons.sync_problem,
          s.syncAttention,
        ),
    };

    final isNarrow = MediaQuery.sizeOf(context).width < 520;
    final child = Container(
      padding: EdgeInsets.symmetric(
        horizontal: isNarrow ? 7 : 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          if (!isNarrow) ...[
            const SizedBox(width: 6),
            Text(
              text,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ],
        ],
      ),
    );

    if (!interactive || !AppConfig.isDemo) return child;
    return Tooltip(
      message: 'Tap to simulate connection state',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => ref.read(demoAppProvider.notifier).cycleConnectionMode(),
        child: child,
      ),
    );
  }
}

class LanguageSelector extends ConsumerWidget {
  const LanguageSelector({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(demoAppProvider.select((s) => s.language));
    return PopupMenuButton<AppLanguage>(
      tooltip: 'Change language',
      initialValue: current,
      onSelected: (lang) =>
          ref.read(demoAppProvider.notifier).setLanguage(lang),
      itemBuilder: (_) => AppLanguage.values
          .map(
            (lang) => PopupMenuItem(
              value: lang,
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      lang.shortCode,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(lang.nativeName),
                  if (lang == current) ...[
                    const Spacer(),
                    const Icon(Icons.check, size: 16, color: AppColors.blue),
                  ],
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.borderStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.translate, size: 16, color: AppColors.navy),
            const SizedBox(width: 6),
            Text(
              compact ? current.shortCode : current.nativeName,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.arrow_drop_down,
                size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
    this.backgroundColor,
  });

  final String label;
  final Color color;
  final IconData icon;
  final Color? backgroundColor;

  factory StatusPill.fpi(FpiStatus status, {AppStrings? strings}) {
    final lbl = strings?.fpiStatusLabel(status.key) ?? status.label;
    return switch (status) {
      FpiStatus.approved => StatusPill(
          label: lbl,
          color: AppColors.green,
          backgroundColor: AppColors.greenSoft,
          icon: Icons.verified_outlined,
        ),
      FpiStatus.draft => StatusPill(
          label: lbl,
          color: AppColors.blue,
          backgroundColor: AppColors.blueSoft,
          icon: Icons.edit_note,
        ),
      FpiStatus.pendingQualityApproval => StatusPill(
          label: lbl,
          color: const Color(0xFFB45309),
          backgroundColor: AppColors.orangeSoft,
          icon: Icons.hourglass_top,
        ),
      FpiStatus.qualityHold => StatusPill(
          label: lbl,
          color: AppColors.red,
          backgroundColor: AppColors.redSoft,
          icon: Icons.pause_circle_outline,
        ),
      FpiStatus.rejected => StatusPill(
          label: lbl,
          color: AppColors.red,
          backgroundColor: AppColors.redSoft,
          icon: Icons.cancel_outlined,
        ),
      FpiStatus.reinspectionRequired => StatusPill(
          label: lbl,
          color: AppColors.blue,
          backgroundColor: AppColors.blueSoft,
          icon: Icons.refresh,
        ),
      FpiStatus.notSubmitted => StatusPill(
          label: lbl,
          color: AppColors.textSecondary,
          backgroundColor: AppColors.background,
          icon: Icons.fact_check_outlined,
        ),
    };
  }

  factory StatusPill.job(JobStatus status, {AppStrings? strings}) {
    final lbl = strings?.jobStatusLabel(status.key) ?? status.label;
    return switch (status) {
      JobStatus.active => StatusPill(
          label: lbl,
          color: AppColors.blue,
          backgroundColor: AppColors.blueSoft,
          icon: Icons.play_circle_outline,
        ),
      JobStatus.submitted => StatusPill(
          label: lbl,
          color: const Color(0xFFB45309),
          backgroundColor: AppColors.orangeSoft,
          icon: Icons.pending_actions,
        ),
      JobStatus.returned => StatusPill(
          label: lbl,
          color: AppColors.red,
          backgroundColor: AppColors.redSoft,
          icon: Icons.undo,
        ),
      JobStatus.approved => StatusPill(
          label: lbl,
          color: AppColors.green,
          backgroundColor: AppColors.greenSoft,
          icon: Icons.check_circle_outline,
        ),
      JobStatus.onHold => StatusPill(
          label: lbl,
          color: AppColors.red,
          backgroundColor: AppColors.redSoft,
          icon: Icons.gpp_maybe_outlined,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? color.withValues(alpha: 0.1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class KpiCard extends StatelessWidget {
  const KpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    this.subtitle,
    this.accent = AppColors.navy,
    this.onTap,
  });

  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: content,
    );
  }
}

/// Large industrial touch-friendly numeric keypad (60dp+ buttons).
class NumericKeypad extends StatelessWidget {
  const NumericKeypad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
    this.allowDecimal = false,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final bool allowDecimal;

  @override
  Widget build(BuildContext context) {
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      [allowDecimal ? '.' : 'CLR', '0', 'BS'],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows) ...[
          Row(
            children: [
              for (var i = 0; i < row.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _KeypadButton(
                    token: row[i],
                    onTap: () {
                      final t = row[i];
                      if (t == 'CLR') {
                        onClear();
                      } else if (t == 'BS') {
                        onBackspace();
                      } else {
                        onDigit(t);
                      }
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _KeypadButton extends StatelessWidget {
  const _KeypadButton({required this.token, required this.onTap});
  final String token;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isAction = token == 'CLR' || token == 'BS';
    return SizedBox(
      height: 58,
      child: Material(
        color: isAction ? AppColors.background : AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AppColors.borderStrong),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Center(
            child: token == 'BS'
                ? const Icon(Icons.backspace_outlined,
                    size: 22, color: AppColors.navy)
                : Text(
                    token,
                    style: TextStyle(
                      fontSize: isAction ? 14 : 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class InfoNoticeBar extends StatelessWidget {
  const InfoNoticeBar({
    super.key,
    required this.message,
    this.color = AppColors.blue,
    this.backgroundColor = AppColors.blueSoft,
    this.icon = Icons.info_outline,
  });

  final String message;
  final Color color;
  final Color backgroundColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                color: color == AppColors.orange
                    ? const Color(0xFF92400E)
                    : color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Prominent body-level connection & simulated sync status banner (Stage 1.2).
class ConnectionStatusBanner extends ConsumerWidget {
  const ConnectionStatusBanner({super.key, this.showWhenOnline = false});
  final bool showWhenOnline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);
    final s = app.strings;
    final pendingCount =
        app.jobs.where((j) => j.isOfflinePending).length;

    if (app.connectionMode == ConnectionMode.online && !showWhenOnline) {
      return const SizedBox.shrink();
    }

    final (msg, color, bg, icon) = switch (app.connectionMode) {
      ConnectionMode.online => (
          s.bannerOnline,
          AppColors.green,
          AppColors.greenSoft,
          Icons.cloud_done_outlined,
        ),
      ConnectionMode.offline => (
          '${s.bannerOffline}${pendingCount > 0 ? " ($pendingCount pending)" : ""}',
          const Color(0xFFB45309),
          AppColors.orangeSoft,
          Icons.wifi_off,
        ),
      ConnectionMode.synchronizing => (
          s.bannerSyncing,
          AppColors.blue,
          AppColors.blueSoft,
          Icons.sync,
        ),
      ConnectionMode.syncAttention => (
          s.bannerSyncAttention,
          AppColors.red,
          AppColors.redSoft,
          Icons.sync_problem,
        ),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InfoNoticeBar(
        message: msg,
        color: color,
        backgroundColor: bg,
        icon: icon,
      ),
    );
  }
}
