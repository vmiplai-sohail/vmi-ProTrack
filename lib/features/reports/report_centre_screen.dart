/// Stage 3.2F — Interactive 32-Report Centre (Role-Scoped).
///
/// Supports live search, category chips, filters, on-screen preview table
/// with totals, Export Excel (`.xlsx`), and Printable A4 HTML/PDF download.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/async_action_button.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../management/management_shell.dart';
import '../masters/file_download.dart';
import 'report_engine.dart';

class ReportCentreScreen extends ConsumerStatefulWidget {
  const ReportCentreScreen({
    super.key,
    required this.activeRoute,
    this.title = 'Reports & Analytics',
    this.initialCategory,
  });

  final String activeRoute;
  final String title;
  final ReportCategory? initialCategory;

  @override
  ConsumerState<ReportCentreScreen> createState() => _ReportCentreScreenState();
}

class _ReportCentreScreenState extends ConsumerState<ReportCentreScreen> {
  final _catalogSearch = TextEditingController();
  final _dataSearch = TextEditingController();
  ReportCategory? _category;
  String? _selectedReportId;
  String? _machineFilter;
  String? _employeeFilter;
  String? _shiftFilter;
  String _datePreset = 'all'; // all | today | yesterday | week | last_week | month | prev_month | custom
  DateTimeRange? _customRange;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory;
  }

  @override
  void dispose() {
    _catalogSearch.dispose();
    _dataSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final live = ref.read(liveBackendServiceProvider);
    final jobs = ref.watch(scopedJobsProvider).where((j) {
      if (_datePreset == 'all') return true;
      final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
      final today = DateTime(now.year, now.month, now.day);
      final jd = DateTime(j.shiftDate.year, j.shiftDate.month, j.shiftDate.day);
      return switch (_datePreset) {
        'today' => jd == today,
        'yesterday' => jd == today.subtract(const Duration(days: 1)),
        'week' => !jd.isBefore(today.subtract(const Duration(days: 6))),
        'last_week' => !jd.isBefore(today.subtract(const Duration(days: 13))) &&
            jd.isBefore(today.subtract(const Duration(days: 6))),
        'month' => jd.year == today.year && jd.month == today.month,
        'prev_month' => () {
            final pm = DateTime(today.year, today.month - 1, 1);
            return jd.year == pm.year && jd.month == pm.month;
          }(),
        'custom' => _customRange == null
            ? true
            : (!jd.isBefore(DateTime(_customRange!.start.year,
                    _customRange!.start.month, _customRange!.start.day)) &&
                !jd.isAfter(DateTime(_customRange!.end.year,
                    _customRange!.end.month, _customRange!.end.day))),
        _ => true,
      };
    }).toList();
    final insp = ref.watch(scopedInspectionsProvider);
    final visible = ReportEngine.visibleFor(app.session);

    final cats = visible.map((r) => r.category).toSet().toList();
    final q = _catalogSearch.text.trim().toLowerCase();
    final filteredCatalog = visible.where((r) {
      if (_category != null && r.category != _category) return false;
      if (q.isNotEmpty) {
        return r.title.toLowerCase().contains(q) ||
            r.code.toLowerCase().contains(q) ||
            r.description.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final selectedDef = filteredCatalog
            .where((r) => r.id == _selectedReportId)
            .firstOrNull ??
        filteredCatalog.firstOrNull;

    final generated = selectedDef == null
        ? null
        : ReportEngine.generate(
            def: selectedDef,
            jobs: jobs,
            inspections: insp,
            batches: app.batches,
            employees: app.employees,
            businessUnits: app.businessUnits,
            parts: app.parts,
            machines: app.machines,
            operations: app.operations,
            auditLogs: app.auditLog,
            earningsLedger: live.earningsLedger,
            filter: ReportFilter(
              search: _dataSearch.text,
              machine: _machineFilter,
              employee: _employeeFilter,
              shift: _shiftFilter,
            ),
          );

    final machines = jobs.map((j) => j.machineNumber).toSet().toList()..sort();
    final employees = jobs.map((j) => j.employeeName).toSet().toList()..sort();

    return ManagementScaffold(
      pageTitle: widget.title,
      activeRoute: widget.activeRoute,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Left Report Catalogue
            SizedBox(
              width: 310,
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Report Catalogue (${visible.length})',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                                color: AppColors.navy),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 38,
                            child: TextField(
                              controller: _catalogSearch,
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: 'Find report...',
                                prefixIcon: Icon(Icons.search, size: 17),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ChoiceChip(
                                label: const Text('All',
                                    style: TextStyle(fontSize: 11)),
                                selected: _category == null,
                                onSelected: (_) =>
                                    setState(() => _category = null),
                              ),
                              for (final c in cats)
                                ChoiceChip(
                                  label: Text(c.label,
                                      style: const TextStyle(fontSize: 11)),
                                  selected: _category == c,
                                  onSelected: (_) =>
                                      setState(() => _category = c),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.separated(
                        itemCount: filteredCatalog.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final r = filteredCatalog[i];
                          final active = selectedDef?.id == r.id;
                          return ListTile(
                            dense: true,
                            selected: active,
                            selectedTileColor: AppColors.blueSoft,
                            title: Text(
                              r.title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 12.5),
                            ),
                            subtitle: Text(
                              '${r.code} • ${r.category.label}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            onTap: () => setState(() {
                              _selectedReportId = r.id;
                            }),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            // Right Preview & Export Area
            Expanded(
              child: generated == null
                  ? const Card(
                      child: Center(
                        child: Text('No reports available for your role.'),
                      ),
                    )
                  : Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(14),
                            color: AppColors.background,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${generated.definition.code} • ${generated.definition.title}',
                                        style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.navy),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        generated.definition.description,
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textSecondary),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          for (final p in const [
                                            ('all', 'All Dates'),
                                            ('today', 'Today'),
                                            ('yesterday', 'Yesterday'),
                                            ('week', 'This Week'),
                                            ('last_week', 'Last Week'),
                                            ('month', 'This Month'),
                                            ('prev_month', 'Last Month'),
                                          ])
                                            ChoiceChip(
                                              label: Text(p.$2,
                                                  style: const TextStyle(
                                                      fontSize: 11)),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              selected: _datePreset == p.$1,
                                              onSelected: (_) => setState(
                                                  () => _datePreset = p.$1),
                                            ),
                                          ActionChip(
                                            avatar: const Icon(Icons.date_range,
                                                size: 14),
                                            label: Text(
                                              _datePreset == 'custom' &&
                                                      _customRange != null
                                                  ? '${_customRange!.start.day}/${_customRange!.start.month}–${_customRange!.end.day}/${_customRange!.end.month}'
                                                  : 'Custom Range',
                                              style:
                                                  const TextStyle(fontSize: 11),
                                            ),
                                            visualDensity: VisualDensity.compact,
                                            onPressed: () async {
                                              final picked =
                                                  await showDateRangePicker(
                                                context: context,
                                                firstDate: DateTime(2025, 1, 1),
                                                lastDate: DateTime(2030, 12, 31),
                                                initialDateRange: _customRange,
                                              );
                                              if (picked != null) {
                                                setState(() {
                                                  _customRange = picked;
                                                  _datePreset = 'custom';
                                                });
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                AsyncActionButton(
                                  outlined: true,
                                  foregroundColor: AppColors.navy,
                                  icon: Icons.print_outlined,
                                  label: 'Print / PDF',
                                  loadingLabel: 'Preparing...',
                                  onPressed: () async {
                                    final bytes =
                                        ReportEngine.toPrintableHtmlBytes(
                                            generated);
                                    final ok = await downloadBytesFile(
                                      filename:
                                          'VMI_ProTrack_${generated.definition.code}.html',
                                      bytes: bytes,
                                      mimeType: 'text/html;charset=utf-8',
                                    );
                                    if (!context.mounted) return false;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(ok
                                            ? 'Printable report downloaded — open and click Print / Save as PDF.'
                                            : 'Download unavailable on this platform.'),
                                      ),
                                    );
                                    return ok;
                                  },
                                ),
                                const SizedBox(width: 8),
                                AsyncActionButton(
                                  backgroundColor: AppColors.green,
                                  icon: Icons.download,
                                  label: 'Export Excel',
                                  loadingLabel: 'Exporting...',
                                  onPressed: () async {
                                    final bytes =
                                        ReportEngine.toXlsxBytes(generated);
                                    final ok = await downloadBytesFile(
                                      filename:
                                          'VMI_ProTrack_${generated.definition.code}.xlsx',
                                      bytes: bytes,
                                      mimeType:
                                          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                                    );
                                    if (!context.mounted) return false;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(ok
                                            ? '${generated.definition.code} exported to Excel (.xlsx).'
                                            : 'Download unavailable on this platform.'),
                                      ),
                                    );
                                    return ok;
                                  },
                                ),
                              ],
                            ),
                          ),
                          // Data filters
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                SizedBox(
                                  width: 210,
                                  height: 38,
                                  child: TextField(
                                    controller: _dataSearch,
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      hintText: 'Filter rows...',
                                      prefixIcon: Icon(Icons.search, size: 17),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 155,
                                  child: DropdownButtonFormField<String?>(
                                    initialValue: _machineFilter,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                        labelText: 'Machine', isDense: true),
                                    items: [
                                      const DropdownMenuItem(
                                          value: null, child: Text('All')),
                                      ...machines.map((m) => DropdownMenuItem(
                                          value: m, child: Text(m))),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => _machineFilter = v),
                                  ),
                                ),
                                SizedBox(
                                  width: 175,
                                  child: DropdownButtonFormField<String?>(
                                    initialValue: _employeeFilter,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                        labelText: 'Employee', isDense: true),
                                    items: [
                                      const DropdownMenuItem(
                                          value: null, child: Text('All')),
                                      ...employees.map((e) => DropdownMenuItem(
                                          value: e, child: Text(e))),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => _employeeFilter = v),
                                  ),
                                ),
                                SizedBox(
                                  width: 145,
                                  child: DropdownButtonFormField<String?>(
                                    initialValue: _shiftFilter,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                        labelText: 'Shift', isDense: true),
                                    items: const [
                                      DropdownMenuItem(
                                          value: null, child: Text('All')),
                                      DropdownMenuItem(
                                          value: 'Day Shift',
                                          child: Text('Day Shift')),
                                      DropdownMenuItem(
                                          value: 'Night Shift',
                                          child: Text('Night Shift')),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => _shiftFilter = v),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => setState(() {
                                    _dataSearch.clear();
                                    _machineFilter = null;
                                    _employeeFilter = null;
                                    _shiftFilter = null;
                                  }),
                                  child: const Text('Clear'),
                                ),
                                Text(
                                  '${generated.rows.length} rows',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: generated.isEmpty
                                ? const Center(
                                    child: Text(
                                      'No records found for the selected filters.',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary),
                                    ),
                                  )
                                : SingleChildScrollView(
                                    scrollDirection: Axis.vertical,
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: DataTable(
                                        headingRowColor:
                                            WidgetStateProperty.all(
                                                AppColors.background),
                                        columnSpacing: 14,
                                        horizontalMargin: 12,
                                        columns: [
                                          for (var i = 0;
                                              i < generated.headers.length;
                                              i++)
                                            DataColumn(
                                              label: Text(generated.headers[i]),
                                              numeric: generated.numericColumns
                                                  .contains(i),
                                            ),
                                        ],
                                        rows: [
                                          for (final r in generated.rows)
                                            DataRow(
                                              cells: [
                                                for (final cell in r)
                                                  DataCell(Text(cell)),
                                              ],
                                            ),
                                          if (generated.totalsRow != null)
                                            DataRow(
                                              color: WidgetStateProperty.all(
                                                  AppColors.blueSoft
                                                      .withValues(alpha: 0.6)),
                                              cells: [
                                                for (final cell
                                                    in generated.totalsRow!)
                                                  DataCell(Text(
                                                    cell,
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w800),
                                                  )),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
