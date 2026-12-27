/// Stage 3.2D — Comprehensive Quality Management Dashboard.
///
/// Serves Quality Supervisor (actionable), Plant Head & Operational Head (read-only):
///  - 7 clickable KPI cards
///  - 6 tabs: Pending | Approved | Rejected / NG | Reinspection | Quality Hold | History
///  - Split-screen review panel with REAL signed engineering drawing (when available)
///  - Actual observations, tolerances, deviation, bold NG warning (hard-blocks Approve!)
///  - AsyncActionButton for Approve FPI / Request Reinspection / Reject & Hold / Resolve Hold
///  - STRICTLY ZERO financial fields ever shown!
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/security/rbac.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/async_action_button.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../domain/entities/entities.dart';
import '../masters/drawing_and_balloon_screens.dart';
import 'management_shell.dart';

class QualityManagementDashboard extends ConsumerStatefulWidget {
  const QualityManagementDashboard({
    super.key,
    required this.activeRoute,
    required this.title,
    required this.allowActions,
    this.initialTab = 0,
  });

  final String activeRoute;
  final String title;
  final bool allowActions;
  final int initialTab;

  @override
  ConsumerState<QualityManagementDashboard> createState() =>
      _QualityManagementDashboardState();
}

class _QualityManagementDashboardState
    extends ConsumerState<QualityManagementDashboard>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _searchCtrl = TextEditingController();
  String? _selectedReportId;
  String? _signedPartId;
  String? _signedUrl;
  bool _signedIsPdf = false;
  bool _loadingDrawing = false;

  static const _tabLabels = [
    'Pending',
    'Approved',
    'Rejected / NG',
    'Reinspection',
    'Quality Hold',
    'History',
  ];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: _tabLabels.length,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, _tabLabels.length - 1),
    );
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _ensureDrawing(String partId) async {
    if (_signedPartId == partId) return;
    _signedPartId = partId;
    if (AppConfig.isDemo) {
      setState(() {
        _signedUrl = null;
        _loadingDrawing = false;
      });
      return;
    }
    final live = ref.read(liveBackendServiceProvider);
    final doc = live.drawingRefByPartId[partId];
    if (doc == null) {
      setState(() {
        _signedUrl = null;
        _loadingDrawing = false;
      });
      return;
    }
    final bucket = doc['storage_bucket']?.toString() ?? 'engineering-drawings';
    final path = doc['storage_path']?.toString() ?? '';
    final mime = (doc['mime_type']?.toString() ?? '').toLowerCase();
    final fname = (doc['original_filename']?.toString() ?? '').toLowerCase();
    setState(() => _loadingDrawing = true);
    final url = await live.createSignedDrawingUrl(bucket, path);
    if (!mounted || _signedPartId != partId) return;
    setState(() {
      _signedUrl = url;
      _signedIsPdf = mime.contains('pdf') || fname.endsWith('.pdf');
      _loadingDrawing = false;
    });
  }

  String _waitingAge(DateTime? submittedAt) {
    if (submittedAt == null) return '—';
    final diff = DateTime.now().difference(submittedAt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h ${diff.inMinutes % 60}m';
    return '${diff.inDays}d ${diff.inHours % 24}h';
  }

  List<InspectionReport> _reportsForTab(
    List<InspectionReport> all,
    int tabIndex,
  ) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return all.where((r) {
      if (q.isNotEmpty) {
        final hit = r.reportCode.toLowerCase().contains(q) ||
            r.partNumber.toLowerCase().contains(q) ||
            r.machineNumber.toLowerCase().contains(q) ||
            r.displayBatchNumber.toLowerCase().contains(q) ||
            r.employeeName.toLowerCase().contains(q);
        if (!hit) return false;
      }
      return switch (tabIndex) {
        0 => r.status == FpiStatus.pendingQualityApproval,
        1 => r.status == FpiStatus.approved,
        2 => r.status == FpiStatus.rejected,
        3 => r.status == FpiStatus.reinspectionRequired,
        4 => r.status == FpiStatus.qualityHold,
        _ => true,
      };
    }).toList();
  }

  Future<String?> _promptReason(String title, String hint) async {
    final ctrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 2,
          decoration: InputDecoration(labelText: 'Mandatory Reason', hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (ctrl.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(ctrl.text.trim());
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return res;
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(demoAppProvider.select((s) => s.session));
    final allInsp = ref.watch(scopedInspectionsProvider);
    final jobs = ref.watch(scopedJobsProvider);
    final canAct = widget.allowActions &&
        PermissionService.has(session, AppPermission.approveFpi);

    final pendingList =
        allInsp.where((r) => r.status == FpiStatus.pendingQualityApproval).toList();
    final approvedCount =
        allInsp.where((r) => r.status == FpiStatus.approved).length;
    final rejectedCount =
        allInsp.where((r) => r.status == FpiStatus.rejected).length;
    final reinspectCount =
        allInsp.where((r) => r.status == FpiStatus.reinspectionRequired).length;
    final holdCount =
        allInsp.where((r) => r.status == FpiStatus.qualityHold).length;
    final ctqFailures = allInsp
        .expand((r) => r.observations)
        .where((o) => o.param.isCtq && o.isOk == false)
        .length;

    DateTime? oldest;
    for (final r in pendingList) {
      if (oldest == null || r.submittedAt.isBefore(oldest)) {
        oldest = r.submittedAt;
      }
    }

    final filtered = _reportsForTab(allInsp, _tabs.index);
    final selected = filtered.where((r) => r.id == _selectedReportId).firstOrNull ??
        filtered.firstOrNull;
    final selectedJob = selected != null
        ? jobs.where((j) => j.id == selected.jobId).firstOrNull
        : null;

    if (selectedJob != null && _signedPartId != selectedJob.partId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ensureDrawing(selectedJob.partId);
      });
    }

    return ManagementScaffold(
      pageTitle: widget.title,
      activeRoute: widget.activeRoute,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 7 Clickable KPI Cards
                LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth >= 1150 ? 7 : c.maxWidth >= 780 ? 4 : 2;
                    final w = (c.maxWidth - (cols - 1) * 8) / cols;
                    Widget tile(String t, String v, Color accent, int tab) =>
                        SizedBox(
                          width: w,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _tabs.animateTo(tab),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 10),
                              decoration: BoxDecoration(
                                color: AppColors.card,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _tabs.index == tab
                                      ? accent
                                      : AppColors.border,
                                  width: _tabs.index == tab ? 1.6 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(t,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          color: AppColors.textSecondary,
                                          fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text(v,
                                      style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: accent)),
                                ],
                              ),
                            ),
                          ),
                        );
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        tile('Pending FPI', '${pendingList.length}',
                            AppColors.orange, 0),
                        tile('Approved', '$approvedCount', AppColors.green, 1),
                        tile('Rejected / NG', '$rejectedCount', AppColors.red, 2),
                        tile('Reinspection', '$reinspectCount', AppColors.blue, 3),
                        tile('Quality Hold', '$holdCount', AppColors.red, 4),
                        tile('CTQ Failures', '$ctqFailures', AppColors.red, 5),
                        tile('Oldest Pending', _waitingAge(oldest),
                            AppColors.navy, 0),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText:
                                'Search report, part, machine, batch, employee...',
                            prefixIcon: Icon(Icons.search, size: 18),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.card,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: TabBar(
                          controller: _tabs,
                          isScrollable: true,
                          tabAlignment: TabAlignment.start,
                          tabs: [
                            for (var i = 0; i < _tabLabels.length; i++)
                              Tab(
                                text:
                                    '${_tabLabels[i]} (${_reportsForTab(allInsp, i).length})',
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Split Screen Queue + Detailed Review
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              child: filtered.isEmpty
                  ? Card(
                      child: Center(
                        child: Text(
                          'No inspections in ${_tabLabels[_tabs.index]}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Left Queue
                        SizedBox(
                          width: 310,
                          child: Card(
                            clipBehavior: Clip.antiAlias,
                            child: ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final r = filtered[i];
                                final active = selected?.id == r.id;
                                final hasNg = r.observations
                                    .any((o) => o.isOk == false);
                                return ListTile(
                                  selected: active,
                                  selectedTileColor: AppColors.blueSoft,
                                  title: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${r.machineNumber} • ${r.partNumber}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13),
                                        ),
                                      ),
                                      if (hasNg)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: AppColors.redSoft,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: const Text('NG',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppColors.red)),
                                        ),
                                    ],
                                  ),
                                  subtitle: Text(
                                    '${r.displayBatchNumber} • Attempt #${r.attemptNo}\n${r.employeeName} • Wait ${_waitingAge(r.submittedAt)}',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                  isThreeLine: true,
                                  onTap: () => setState(() {
                                    _selectedReportId = r.id;
                                  }),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Right Review Panel
                        Expanded(
                          child: selected == null
                              ? const SizedBox.shrink()
                              : _buildReviewPanel(
                                  context,
                                  selected,
                                  selectedJob,
                                  canAct,
                                ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewPanel(
    BuildContext context,
    InspectionReport report,
    ProductionJob? job,
    bool canAct,
  ) {
    final failedObs = report.observations.where((o) => o.isOk == false).toList();
    final hasMandatoryNg = failedObs.any((o) => o.param.isMandatory);
    final isActionable = canAct &&
        (report.status == FpiStatus.pendingQualityApproval ||
            report.status == FpiStatus.reinspectionRequired ||
            report.status == FpiStatus.qualityHold);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(14),
            color: AppColors.background,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${report.reportCode} • Attempt #${report.attemptNo} (${report.partNumber})',
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy),
                      ),
                      Text(
                        'Batch ${report.displayBatchNumber} • Machine ${report.machineNumber} • Submitted by ${report.employeeName}',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                StatusPill.fpi(report.status),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasMandatoryNg) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.redSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: AppColors.red.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error, color: AppColors.red),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Mandatory NG detected (${failedObs.map((e) => e.param.name).join(", ")}). Normal FPI approval is BLOCKED. Corrective action & reinspection required.',
                              style: const TextStyle(
                                color: AppColors.red,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // Engineering Drawing Preview (Real signed image/PDF only!)
                  if (_loadingDrawing)
                    const SizedBox(
                      height: 180,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_signedUrl != null)
                    SizedBox(
                      height: 240,
                      child: EngineeringDrawingCanvas(
                        title: '${report.partNumber} Drawing',
                        revision: job?.drawingRevision ?? 'R01',
                        signedImageUrl: _signedUrl,
                        isPdf: _signedIsPdf,
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.architecture_outlined,
                              size: 18, color: AppColors.textMuted),
                          SizedBox(width: 8),
                          Text(
                            'Drawing unavailable. Contact your supervisor if required.',
                            style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  // Compact Observations Table
                  DataTable(
                    headingRowColor:
                        WidgetStateProperty.all(AppColors.background),
                    columnSpacing: 16,
                    columns: const [
                      DataColumn(label: Text('Parameter')),
                      DataColumn(label: Text('Limits')),
                      DataColumn(label: Text('Actual')),
                      DataColumn(label: Text('Deviation')),
                      DataColumn(label: Text('Result')),
                    ],
                    rows: report.observations.map((o) {
                      final isNum = o.param.observationType == 'numeric';
                      String dev = '—';
                      if (isNum &&
                          o.numericValue != null &&
                          o.param.minValue != null &&
                          o.param.maxValue != null) {
                        if (o.numericValue! < o.param.minValue! - 1e-9) {
                          dev = (o.numericValue! - o.param.minValue!)
                              .toStringAsFixed(2);
                        } else if (o.numericValue! > o.param.maxValue! + 1e-9) {
                          dev =
                              '+${(o.numericValue! - o.param.maxValue!).toStringAsFixed(2)}';
                        }
                      }
                      final ok = o.isOk;
                      return DataRow(
                        color: ok == false
                            ? WidgetStateProperty.all(
                                AppColors.redSoft.withValues(alpha: 0.45))
                            : null,
                        cells: [
                          DataCell(Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${o.param.paramNo}. ${o.param.name}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                              if (o.param.isCtq) ...[
                                const SizedBox(width: 5),
                                const Text('CTQ',
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy)),
                              ],
                            ],
                          )),
                          DataCell(Text(isNum && o.param.minValue != null
                              ? '${o.param.minValue!.toStringAsFixed(2)} – ${o.param.maxValue!.toStringAsFixed(2)}'
                              : 'Visual')),
                          DataCell(Text(
                            isNum
                                ? (o.numericValue?.toStringAsFixed(2) ?? '—')
                                : (o.choiceValue ?? '—'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          )),
                          DataCell(Text(dev,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: dev == '—'
                                      ? AppColors.textMuted
                                      : AppColors.red))),
                          DataCell(Text(
                            ok == null ? 'Pending' : (ok ? 'OK' : 'NG'),
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: ok == null
                                    ? AppColors.textMuted
                                    : (ok ? AppColors.green : AppColors.red)),
                          )),
                        ],
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          // Action Footer
          if (isActionable) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  AsyncActionButton(
                    outlined: true,
                    foregroundColor: AppColors.blue,
                    label: 'Request Reinspection',
                    loadingLabel: 'Sending...',
                    onPressed: () async {
                      final r = await _promptReason('Request Reinspection',
                          'e.g. Recheck bore after tool offset adjustment');
                      if (r == null) return false;
                      final notifier = ref.read(demoAppProvider.notifier);
                      String? err;
                      if (!AppConfig.isDemo) {
                        err = await notifier.decideInspectionLive(
                          report: report,
                          decision: FpiStatus.reinspectionRequired,
                          remarks: r,
                        );
                      } else {
                        final ok = notifier.decideInspection(
                          report: report,
                          decision: FpiStatus.reinspectionRequired,
                          remarks: r,
                        );
                        if (!ok) err = 'Unable to request reinspection.';
                      }
                      if (!context.mounted) return false;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(err != null
                              ? friendlyErrorMessage(err)
                              : 'Reinspection requested.')));
                      return err == null;
                    },
                  ),
                  AsyncActionButton(
                    outlined: true,
                    foregroundColor: AppColors.red,
                    label: report.status == FpiStatus.qualityHold
                        ? 'Resolve Hold (Reject)'
                        : 'Reject & Hold',
                    loadingLabel: 'Updating...',
                    onPressed: () async {
                      final r = await _promptReason('Reject & Hold',
                          'e.g. Bore oversize by +0.06 mm');
                      if (r == null) return false;
                      final notifier = ref.read(demoAppProvider.notifier);
                      String? err;
                      if (!AppConfig.isDemo) {
                        err = await notifier.decideInspectionLive(
                          report: report,
                          decision: FpiStatus.rejected,
                          remarks: r,
                        );
                      } else {
                        final ok = notifier.decideInspection(
                          report: report,
                          decision: FpiStatus.rejected,
                          remarks: r,
                        );
                        if (!ok) err = 'Unable to reject inspection.';
                      }
                      if (!context.mounted) return false;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(err != null
                              ? friendlyErrorMessage(err)
                              : 'Inspection rejected & held.')));
                      return err == null;
                    },
                  ),
                  AsyncActionButton(
                    backgroundColor: AppColors.green,
                    label: 'Approve FPI',
                    loadingLabel: 'Approving...',
                    enabled: !hasMandatoryNg,
                    onPressed: () async {
                      final notifier = ref.read(demoAppProvider.notifier);
                      String? err;
                      if (!AppConfig.isDemo) {
                        err = await notifier.decideInspectionLive(
                          report: report,
                          decision: FpiStatus.approved,
                          remarks: 'Approved by Quality Supervisor',
                        );
                      } else {
                        final ok = notifier.decideInspection(
                          report: report,
                          decision: FpiStatus.approved,
                          remarks: 'Approved by Quality Supervisor',
                        );
                        if (!ok) {
                          err = 'Cannot approve inspection with NG readings.';
                        }
                      }
                      if (!context.mounted) return false;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(err != null
                              ? friendlyErrorMessage(err)
                              : '${report.reportCode} approved.')));
                      return err == null;
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
