/// Stage 3B & 3C Reusable Master Data CRUD Scaffold + Concrete Master Screens.
///
/// Every master screen supports:
///  - Total / Active / Inactive counts
///  - Search, Active/Inactive filter, Sort, Pagination
///  - Add New, Edit, Activate / Deactivate with dependency warning
///  - Modification History (from `master_change_log`)
///  - Download Blank Template & Export Current Excel
///  - Role authorization (Plant Head only for mutations)
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_seed.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../management/management_shell.dart';
import 'employee_photo_helper.dart';
import 'master_data_service.dart';
import 'simple_master_excel.dart';

// -----------------------------------------------------------------------------
// Shared Paginated Master Scaffold (3 simple actions: Add, Sample Excel, Import)
// -----------------------------------------------------------------------------
class _MasterListScaffold extends ConsumerStatefulWidget {
  const _MasterListScaffold({
    required this.title,
    required this.templateSheetName,
    required this.records,
    required this.columns,
    required this.rowBuilder,
    required this.searchPredicate,
    this.excelMasterKey,
    this.onAdd,
    this.onRefresh,
    this.extraHeader,
    this.addLabel = 'Add New',
  });

  final String title;
  final String? templateSheetName;
  final String? excelMasterKey;
  final List<Map<String, dynamic>> records;
  final List<DataColumn> columns;
  final DataRow Function(Map<String, dynamic> r) rowBuilder;
  final bool Function(Map<String, dynamic> r, String query) searchPredicate;
  final VoidCallback? onAdd;
  final VoidCallback? onRefresh;
  final Widget? extraHeader;
  final String addLabel;
  static const int _rowsPerPage = 15;

  @override
  ConsumerState<_MasterListScaffold> createState() => _MasterListScaffoldState();
}

class _MasterListScaffoldState extends ConsumerState<_MasterListScaffold> {
  String _search = '';
  String _statusFilter = 'all';
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final total = widget.records.length;
    final activeCount =
        widget.records.where((r) => r['is_active'] != false).length;
    final inactiveCount = total - activeCount;

    final filtered = widget.records.where((r) {
      if (_statusFilter == 'active' && r['is_active'] == false) return false;
      if (_statusFilter == 'inactive' && r['is_active'] != false) return false;
      if (_search.trim().isNotEmpty &&
          !widget.searchPredicate(r, _search.toLowerCase().trim())) {
        return false;
      }
      return true;
    }).toList();

    final pageCount = (filtered.length / _MasterListScaffold._rowsPerPage).ceil().clamp(1, 999);
    final safePage = _page.clamp(0, pageCount - 1);
    final slice = filtered
        .skip(safePage * _MasterListScaffold._rowsPerPage)
        .take(_MasterListScaffold._rowsPerPage)
        .toList();

    return ManagementScaffold(
      pageTitle: widget.title,
      activeRoute: '/management/masters',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/management/masters'),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('Master Data'),
                ),
                Chip(label: Text('Total: $total')),
                Chip(
                  backgroundColor: AppColors.greenSoft,
                  label: Text('Active: $activeCount',
                      style: const TextStyle(color: AppColors.green)),
                ),
                Chip(
                  backgroundColor: AppColors.background,
                  label: Text('Inactive: $inactiveCount'),
                ),
                const SizedBox(width: 8),
                if (widget.onAdd != null)
                  FilledButton.icon(
                    onPressed: widget.onAdd,
                    icon: const Icon(Icons.add),
                    label: Text(widget.addLabel),
                  ),
                if (widget.excelMasterKey != null) ...[
                  OutlinedButton.icon(
                    onPressed: () => SimpleMasterExcel.downloadSample(
                      context,
                      widget.excelMasterKey!,
                    ),
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Download Sample Excel'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => SimpleMasterExcel.pickPreviewAndImport(
                      context,
                      ref,
                      widget.excelMasterKey!,
                      displayName: widget.title,
                    ),
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: const Text('Import Excel'),
                  ),
                ],
                if (widget.onRefresh != null)
                  IconButton.outlined(
                    tooltip: 'Refresh',
                    onPressed: widget.onRefresh,
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
            if (widget.extraHeader != null) ...[
              const SizedBox(height: 12),
              widget.extraHeader!,
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search by code, name, or reference...',
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() {
                      _search = v;
                      _page = 0;
                    }),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 155,
                  child: DropdownButtonFormField<String>(
                    initialValue: _statusFilter,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Status',
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All')),
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(
                          value: 'inactive', child: Text('Inactive')),
                    ],
                    onChanged: (v) => setState(() {
                      _statusFilter = v ?? 'all';
                      _page = 0;
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (slice.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('No matching records found.')),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, c) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: c.maxWidth),
                            child: DataTable(
                              columnSpacing: 18,
                              horizontalMargin: 10,
                              headingRowHeight: 42,
                              dataRowMinHeight: 42,
                              dataRowMaxHeight: 56,
                              columns: widget.columns,
                              rows: slice.map(widget.rowBuilder).toList(),
                            ),
                          ),
                        ),
                      ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'Showing ${slice.length} of ${filtered.length} (Page ${safePage + 1} / $pageCount)',
                          style: const TextStyle(
                              fontSize: 12.5, color: AppColors.textSecondary),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: safePage > 0
                              ? () => setState(() => _page = safePage - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        IconButton(
                          onPressed: safePage + 1 < pageCount
                              ? () => setState(() => _page = safePage + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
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

void _showHistoryDialog(
  BuildContext context,
  WidgetRef ref,
  String entityType,
  String entityId,
  String label,
) async {
  final rows = await ref
      .read(stage3MasterProvider.notifier)
      .fetchChangeHistory(entityType, entityId);
  if (!context.mounted) return;
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Modification History — $label'),
      content: SizedBox(
        width: 520,
        child: rows.isEmpty
            ? const Text('No modification log entries recorded yet.')
            : ListView.separated(
                shrinkWrap: true,
                itemCount: rows.length,
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: (_, i) {
                  final r = rows[i];
                  return ListTile(
                    dense: true,
                    title: Text('${(r['action'] ?? '').toString().toUpperCase()} • ${r['created_at'] ?? ''}'),
                    subtitle: Text('Revised: ${r['revised_value'] ?? {}}'),
                  );
                },
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

Widget _activePill(bool isActive) => StatusPill(
      label: isActive ? 'Active' : 'Inactive',
      color: isActive ? AppColors.green : AppColors.textSecondary,
      backgroundColor: isActive ? AppColors.greenSoft : AppColors.background,
      icon: isActive ? Icons.check_circle_outline : Icons.block_outlined,
    );

void _toast(BuildContext context, String msg, {bool isError = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: isError ? AppColors.red : AppColors.navy,
    ),
  );
}

Future<void> _confirmAndDelete(
  BuildContext context,
  WidgetRef ref, {
  required String masterKey,
  required String id,
  required String label,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete Record?'),
      content: Text(
        'Permanently delete "$label"?\n\nIf this record is already used in production, inspections, or earnings history, deletion will be blocked safely.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.red),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final err =
      await ref.read(stage3MasterProvider.notifier).deleteMaster(masterKey, id);
  if (!context.mounted) return;
  _toast(
    context,
    err ?? 'Deleted "$label".',
    isError: err != null,
  );
}

Widget _deleteIcon(
  BuildContext context,
  WidgetRef ref, {
  required String masterKey,
  required String id,
  required String label,
}) =>
    IconButton(
      tooltip: 'Delete',
      icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.red),
      onPressed: () => _confirmAndDelete(
        context,
        ref,
        masterKey: masterKey,
        id: id,
        label: label,
      ),
    );

// -----------------------------------------------------------------------------
// 1. EMPLOYEE MASTER (+ PIN Setup Pending & Secure PIN Init/Reset)
// -----------------------------------------------------------------------------
class EmployeeMasterScreen extends ConsumerStatefulWidget {
  const EmployeeMasterScreen({super.key});

  @override
  ConsumerState<EmployeeMasterScreen> createState() =>
      _EmployeeMasterScreenState();
}

class _EmployeeMasterScreenState extends ConsumerState<EmployeeMasterScreen> {
  String _filterMode = 'all'; // all | pin_pending | contr_pending | bu_assigned | bu_pending
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(stage3MasterProvider.notifier).loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(stage3MasterProvider);
    final pendingPin = m.employees
        .where((e) => e['is_active'] == true && e['has_pin'] == false)
        .length;
    final pendingContr = m.employees
        .where((e) =>
            e['employment_type'] == 'contract' &&
            (e['contractor_id'] == null ||
                (e['contractor_id'] ?? '').toString().isEmpty))
        .length;
    final buAssigned = m.employees
        .where((e) =>
            e['default_bu_id'] != null &&
            (e['default_bu_id'] ?? '').toString().isNotEmpty)
        .length;
    final buPending = m.employees.length - buAssigned;

    final list = switch (_filterMode) {
      'pin_pending' => m.employees
          .where((e) => e['is_active'] == true && e['has_pin'] == false)
          .toList(),
      'contr_pending' => m.employees
          .where((e) =>
              e['employment_type'] == 'contract' &&
              (e['contractor_id'] == null ||
                  (e['contractor_id'] ?? '').toString().isEmpty))
          .toList(),
      'bu_assigned' => m.employees
          .where((e) =>
              e['default_bu_id'] != null &&
              (e['default_bu_id'] ?? '').toString().isNotEmpty)
          .toList(),
      'bu_pending' => m.employees
          .where((e) =>
              e['default_bu_id'] == null ||
              (e['default_bu_id'] ?? '').toString().isEmpty)
          .toList(),
      _ => m.employees,
    };

    final allVisibleIds = list.map((e) => e['id'].toString()).toSet();
    final allSelected =
        allVisibleIds.isNotEmpty && allVisibleIds.every(_selectedIds.contains);

    return _MasterListScaffold(
      title: 'Employee Master',
      templateSheetName: '02_Employees',
      excelMasterKey: 'employee',
      records: list,
      addLabel: 'Add Employee',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: () => _openEmployeeDialog(context, m, null),
      extraHeader: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: Text('All (${m.employees.length})'),
                selected: _filterMode == 'all',
                onSelected: (_) => setState(() => _filterMode = 'all'),
              ),
              ChoiceChip(
                label: Text('Contractor Pending ($pendingContr)'),
                selected: _filterMode == 'contr_pending',
                onSelected: (_) => setState(() => _filterMode = 'contr_pending'),
              ),
              ChoiceChip(
                label: Text('BU Assigned ($buAssigned)'),
                selected: _filterMode == 'bu_assigned',
                onSelected: (_) => setState(() => _filterMode = 'bu_assigned'),
              ),
              ChoiceChip(
                label: Text('BU Pending ($buPending)'),
                selected: _filterMode == 'bu_pending',
                onSelected: (_) => setState(() => _filterMode = 'bu_pending'),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.pin_outlined, size: 16),
                label: Text('PIN Pending ($pendingPin)'),
                selected: _filterMode == 'pin_pending',
                onSelected: (_) => setState(() => _filterMode = 'pin_pending'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/management/masters/contractors'),
                icon: const Icon(Icons.business_center_outlined, size: 17),
                label: Text('Contractor Master (${m.contractors.length})'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _selectedIds.isEmpty ? AppColors.background : AppColors.blueSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Checkbox(
                  value: allSelected,
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _selectedIds.addAll(allVisibleIds);
                    } else {
                      _selectedIds.removeAll(allVisibleIds);
                    }
                  }),
                ),
                Text(
                  '${_selectedIds.length} selected',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                if (_selectedIds.isNotEmpty) ...[
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.business_center_outlined, size: 16),
                    label: const Text('Assign Contractor'),
                    onPressed: () => _openBulkContractorDialog(context, m),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.factory_outlined, size: 16),
                    label: const Text('Assign Business Unit'),
                    onPressed: () => _openBulkBuDialog(context, m),
                  ),
                  OutlinedButton(
                    onPressed: () => _openBulkTypeDialog(context),
                    child: const Text('Employment Type'),
                  ),
                  OutlinedButton(
                    onPressed: () => _runBulk('activate'),
                    child: const Text('Activate'),
                  ),
                  OutlinedButton(
                    onPressed: () => _runBulk('deactivate'),
                    child: const Text('Deactivate'),
                  ),
                  TextButton(
                    onPressed: () => setState(_selectedIds.clear),
                    child: const Text('Clear'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      searchPredicate: (r, q) =>
          (r['employee_code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['full_name'] ?? '').toString().toLowerCase().contains(q) ||
          (r['designation'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Sel')),
        DataColumn(label: Text('Code')),
        DataColumn(label: Text('Name')),
        DataColumn(label: Text('Type')),
        DataColumn(label: Text('Contractor')),
        DataColumn(label: Text('Default BU')),
        DataColumn(label: Text('PIN Status')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Actions')),
      ],
      rowBuilder: (r) {
        final eid = (r['id'] ?? '').toString();
        final isActive = r['is_active'] != false;
        final hasPin = r['has_pin'] == true;
        final isContract = r['employment_type'] == 'contract';
        final hasContr = r['contractor_id'] != null &&
            r['contractor_id'].toString().isNotEmpty;
        return DataRow(cells: [
          DataCell(Checkbox(
            value: _selectedIds.contains(eid),
            onChanged: (v) => setState(() {
              if (v == true) {
                _selectedIds.add(eid);
              } else {
                _selectedIds.remove(eid);
              }
            }),
          )),
          DataCell(Text((r['employee_code'] ?? '').toString(),
              style: const TextStyle(fontWeight: FontWeight.w700))),
          DataCell(Text((r['full_name'] ?? '').toString())),
          DataCell(Text(isContract ? 'Contract' : 'Direct')),
          DataCell(Text(isContract
              ? (hasContr
                  ? m.contractorNameById(r['contractor_id'] as String?)
                  : 'Unassigned')
              : '—')),
          DataCell(Text((r['default_bu_id'] == null || (r['default_bu_id'] as String).isEmpty)
              ? 'Not Assigned'
              : m.buNameById(r['default_bu_id'] as String?))),
          DataCell(StatusPill(
            label: hasPin ? 'Configured' : 'PIN Pending',
            color: hasPin ? AppColors.green : const Color(0xFFB45309),
            backgroundColor:
                hasPin ? AppColors.greenSoft : AppColors.orangeSoft,
            icon: hasPin ? Icons.lock_outline : Icons.warning_amber_outlined,
          )),
          DataCell(_activePill(isActive)),
          DataCell(Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Initialize / Reset PIN',
                icon: const Icon(Icons.pin_outlined, size: 19, color: AppColors.navy),
                onPressed: () => _openPinDialog(
                  context,
                  (r['id'] ?? '').toString(),
                  (r['employee_code'] ?? '').toString(),
                  (r['full_name'] ?? '').toString(),
                ),
              ),
              IconButton(
                tooltip: 'Assign / Transfer Business Units',
                icon: const Icon(Icons.factory_outlined, size: 19, color: AppColors.blue),
                onPressed: () => _openBuAssignmentDialog(context, m, r),
              ),
              IconButton(
                tooltip: 'Edit Employee',
                icon: const Icon(Icons.edit_outlined, size: 19),
                onPressed: () => _openEmployeeDialog(context, m, r),
              ),
              IconButton(
                tooltip: 'History',
                icon: const Icon(Icons.history, size: 19),
                onPressed: () => _showHistoryDialog(
                  context,
                  ref,
                  'employee',
                  (r['id'] ?? '').toString(),
                  (r['employee_code'] ?? '').toString(),
                ),
              ),
              _deleteIcon(
                context,
                ref,
                masterKey: 'employee',
                id: (r['id'] ?? '').toString(),
                label: '${r['employee_code']} — ${r['full_name']}',
              ),
            ],
          )),
        ]);
      },
    );
  }

  void _openPinDialog(BuildContext context, String empId, String code, String name) {
    final pinCtrl = TextEditingController();
    final reasonCtrl = TextEditingController(text: 'Plant Head PIN initialization');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Set / Reset 4-Digit PIN — $code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Employee: $name', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            const Text(
              'Stored securely as a server-side PBKDF2-SHA256 hash. Existing PINs are never displayed or exported.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              maxLength: 4,
              keyboardType: TextInputType.number,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New 4-Digit PIN *'),
            ),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Audit Reason *'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final pin = pinCtrl.text.trim();
              if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
                _toast(ctx, 'Enter exactly 4 digits.', isError: true);
                return;
              }
              final err = await ref.read(stage3MasterProvider.notifier).setEmployeePin(
                    employeeId: empId,
                    newPin: pin,
                    reason: reasonCtrl.text.trim(),
                  );
              if (ctx.mounted) {
                Navigator.pop(ctx);
                _toast(
                  context,
                  err ?? 'PIN updated securely for $code.',
                  isError: err != null,
                );
              }
            },
            child: const Text('Save PIN'),
          ),
        ],
      ),
    );
  }

  void _openEmployeeDialog(
    BuildContext context,
    Stage3MasterState m,
    Map<String, dynamic>? existing,
  ) {
    final codeCtrl = TextEditingController(text: (existing?['employee_code'] ?? '').toString());
    final nameCtrl = TextEditingController(text: (existing?['full_name'] ?? '').toString());
    final desigCtrl = TextEditingController(text: (existing?['designation'] ?? 'Operator').toString());
    final photoCtrl = TextEditingController(text: (existing?['profile_photo_url'] ?? '').toString());
    var empType = (existing?['employment_type'] ?? 'direct').toString();
    String? buId = existing?['default_bu_id'] as String?;
    var contractorId = existing?['contractor_id'] as String?;
    var isActive = existing?['is_active'] != false;
    var photoBusy = false;
    String? photoMsg;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Employee' : 'Edit Employee ${existing['employee_code']}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'Employee Code (TEXT, preserves leading zeros) *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: desigCtrl,
                    decoration: const InputDecoration(labelText: 'Designation'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: empType,
                    decoration: const InputDecoration(labelText: 'Employment Type *'),
                    items: const [
                      DropdownMenuItem(value: 'direct', child: Text('Direct')),
                      DropdownMenuItem(value: 'contract', child: Text('Contract')),
                    ],
                    onChanged: (v) => setD(() => empType = v ?? 'direct'),
                  ),
                  if (empType == 'contract') ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      initialValue: contractorId,
                      decoration: const InputDecoration(
                        labelText: 'Contractor (Optional — assign later)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Unassigned (assign later)'),
                        ),
                        ...m.contractors.map((c) => DropdownMenuItem<String?>(
                              value: c['id'] as String,
                              child: Text('${c['code']} — ${c['name']}'),
                            )),
                      ],
                      onChanged: (v) => setD(() => contractorId = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: buId,
                    decoration: const InputDecoration(
                      labelText: 'Default Business Unit (Optional)',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Not Assigned (assign later)'),
                      ),
                      ...m.businessUnits.map((b) => DropdownMenuItem<String?>(
                            value: b['id'] as String,
                            child: Text((b['name'] ?? '').toString()),
                          )),
                    ],
                    onChanged: (v) => setD(() => buId = v),
                  ),
                  if (existing != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Employee Photograph (400×400 WebP/JPEG, max 150 KB, private)',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.navy),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                icon: const Icon(Icons.camera_alt_outlined, size: 16),
                                label: const Text('Capture Photo'),
                                onPressed: photoBusy
                                    ? null
                                    : () async {
                                        final captured = await captureEmployeePhotoFromCamera();
                                        if (captured == null) return;
                                        setD(() {
                                          photoBusy = true;
                                          photoMsg = 'Compressing & uploading...';
                                        });
                                        final err = await ref.read(stage3MasterProvider.notifier).uploadEmployeePhoto(
                                              employeeId: existing['id'] as String,
                                              bytes: captured.bytes,
                                              mimeType: captured.mimeType,
                                              extension: captured.extension,
                                            );
                                        setD(() {
                                          photoBusy = false;
                                          photoMsg = err ?? 'Photo saved (${(captured.bytes.length / 1024).toStringAsFixed(0)} KB).';
                                        });
                                      },
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.upload_outlined, size: 16),
                                label: const Text('Upload Photo'),
                                onPressed: photoBusy
                                    ? null
                                    : () async {
                                        final files = await FilePicker.pickFiles(
                                          type: FileType.custom,
                                          allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
                                        );
                                        if (files.isEmpty) return;
                                        final raw = await files.first.readAsBytes();
                                        final comp = await compressEmployeePhotoBytes(raw);
                                        if (comp == null) {
                                          setD(() => photoMsg = 'Could not compress image to 150 KB.');
                                          return;
                                        }
                                        setD(() {
                                          photoBusy = true;
                                          photoMsg = 'Uploading compressed photo...';
                                        });
                                        final err = await ref.read(stage3MasterProvider.notifier).uploadEmployeePhoto(
                                              employeeId: existing['id'] as String,
                                              bytes: comp.bytes,
                                              mimeType: comp.mimeType,
                                              extension: comp.extension,
                                            );
                                        setD(() {
                                          photoBusy = false;
                                          photoMsg = err ?? 'Photo saved (${(comp.bytes.length / 1024).toStringAsFixed(0)} KB).';
                                        });
                                      },
                              ),
                              if ((existing['profile_photo_url'] ?? '').toString().isNotEmpty)
                                TextButton.icon(
                                  icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.red),
                                  label: const Text('Remove Photo', style: TextStyle(color: AppColors.red)),
                                  onPressed: photoBusy
                                      ? null
                                      : () async {
                                          setD(() => photoBusy = true);
                                          final err = await ref.read(stage3MasterProvider.notifier).removeEmployeePhoto(
                                                existing['id'] as String,
                                              );
                                          setD(() {
                                            photoBusy = false;
                                            photoMsg = err ?? 'Photo removed.';
                                          });
                                        },
                                ),
                            ],
                          ),
                          if (photoMsg != null) ...[
                            const SizedBox(height: 6),
                            Text(photoMsg!, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active Status'),
                    value: isActive,
                    onChanged: (v) => setD(() => isActive = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final err = await ref.read(stage3MasterProvider.notifier).upsertMaster(
                  'employee',
                  {
                    if (existing != null) 'id': existing['id'],
                    'employee_code': codeCtrl.text.trim(),
                    'full_name': nameCtrl.text.trim(),
                    'designation': desigCtrl.text.trim(),
                    'profile_photo_url': photoCtrl.text.trim().isEmpty
                        ? null
                        : photoCtrl.text.trim(),
                    'employment_type': empType,
                    'contractor_id': empType == 'contract' ? contractorId : null,
                    'default_bu_id': buId,
                    'is_active': isActive,
                  },
                );
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  _toast(context, err ?? 'Employee saved.', isError: err != null);
                }
              },
              child: const Text('Save Employee'),
            ),
          ],
        ),
      ),
    );
  }

  void _openBuAssignmentDialog(
    BuildContext context,
    Stage3MasterState m,
    Map<String, dynamic> emp,
  ) {
    final empId = emp['id'] as String;
    final reasonCtrl = TextEditingController(text: 'Authorized BU assignment update');
    final selected = <String>{
      if (emp['default_bu_id'] != null) emp['default_bu_id'] as String,
    };
    List<Map<String, dynamic>> history = const [];
    var loaded = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          if (!loaded) {
            loaded = true;
            ref.read(stage3MasterProvider.notifier).getEmployeeBuAssignments(empId).then((rows) {
              if (!ctx.mounted) return;
              setD(() {
                history = rows;
                for (final h in rows) {
                  if (h['is_active'] == true && h['business_unit_id'] != null) {
                    selected.add(h['business_unit_id'] as String);
                  }
                }
              });
            });
          }
          return AlertDialog(
            title: Text('Business Units — ${emp['employee_code']} ${emp['full_name']}'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Select 0, 1, or multiple authorized Business Units. Unassigned employees cannot start production.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    for (final b in m.businessUnits)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: selected.contains(b['id']),
                        title: Text((b['name'] ?? '').toString()),
                        subtitle: Text(b['is_active'] == true ? 'Active' : 'Inactive'),
                        onChanged: (v) => setD(() {
                          final bid = b['id'] as String;
                          if (v == true) {
                            selected.add(bid);
                          } else {
                            selected.remove(bid);
                          }
                        }),
                      ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(labelText: 'Transfer / Assignment Reason'),
                    ),
                    if (history.isNotEmpty) ...[
                      const Divider(height: 22),
                      const Text('Assignment History', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                      const SizedBox(height: 6),
                      for (final h in history.take(6))
                        Text(
                          '• ${h['business_unit_name']} (${h['effective_from']} → ${h['effective_until'] ?? 'Present'})',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final err = await ref.read(stage3MasterProvider.notifier).assignEmployeeBusinessUnits(
                        employeeId: empId,
                        businessUnitIds: selected.toList(),
                        defaultBuId: selected.isNotEmpty ? selected.first : null,
                        reason: reasonCtrl.text.trim(),
                      );
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    _toast(context, err ?? 'Business unit assignment saved.', isError: err != null);
                  }
                },
                child: const Text('Save Assignments'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _runBulk(
    String action, {
    String? contractorId,
    String? businessUnitId,
    String? employmentType,
    String? reason,
  }) async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    final res = await ref.read(stage3MasterProvider.notifier).bulkUpdateEmployees(
          employeeIds: ids,
          action: action,
          contractorId: contractorId,
          businessUnitId: businessUnitId,
          employmentType: employmentType,
          reason: reason,
        );
    if (!mounted) return;
    if (res.error == null) setState(_selectedIds.clear);
    _toast(
      context,
      res.error ?? 'Updated ${res.updatedCount} employee(s).',
      isError: res.error != null,
    );
  }

  void _openBulkContractorDialog(BuildContext context, Stage3MasterState m) {
    String? selectedContrId = m.contractors.firstOrNull?['id'] as String?;
    final newNameCtrl = TextEditingController();
    final reasonCtrl = TextEditingController(text: 'Bulk contractor assignment');
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Assign Contractor (${_selectedIds.length} employees)'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (m.contractors.isNotEmpty)
                    DropdownButtonFormField<String?>(
                      initialValue: selectedContrId,
                      decoration: const InputDecoration(labelText: 'Select Contractor'),
                      items: m.contractors
                          .map((c) => DropdownMenuItem<String?>(
                                value: c['id'] as String,
                                child: Text('${c['code']} — ${c['name']}'),
                              ))
                          .toList(),
                      onChanged: (v) => setD(() => selectedContrId = v),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: newNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Or create new contractor name',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          final cname = newNameCtrl.text.trim();
                          if (cname.isEmpty) return;
                          final err = await ref.read(stage3MasterProvider.notifier).upsertMaster(
                                'contractor',
                                {'name': cname, 'is_active': true},
                              );
                          if (err != null) {
                            if (ctx.mounted) _toast(ctx, err, isError: true);
                            return;
                          }
                          final latest = ref.read(stage3MasterProvider).contractors;
                          final added = latest.where((c) => (c['name'] ?? '').toString().toLowerCase() == cname.toLowerCase()).firstOrNull;
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            if (added != null) {
                              await _runBulk('assign_contractor', contractorId: added['id'] as String, reason: reasonCtrl.text.trim());
                            }
                          }
                        },
                        child: const Text('Add & Assign'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(labelText: 'Audit Reason'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: selectedContrId == null
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      _runBulk('assign_contractor', contractorId: selectedContrId, reason: reasonCtrl.text.trim());
                    },
              child: const Text('Assign Selected'),
            ),
          ],
        ),
      ),
    );
  }

  void _openBulkBuDialog(BuildContext context, Stage3MasterState m) {
    String? buId = m.businessUnits.where((b) => b['is_active'] == true).firstOrNull?['id'] as String?;
    final reasonCtrl = TextEditingController(text: 'Bulk business unit assignment');
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Assign Business Unit (${_selectedIds.length} employees)'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String?>(
                  initialValue: buId,
                  decoration: const InputDecoration(labelText: 'Select Business Unit'),
                  items: m.businessUnits
                      .map((b) => DropdownMenuItem<String?>(
                            value: b['id'] as String,
                            child: Text('${b['name']} (${b['is_active'] == true ? 'Active' : 'Inactive'})'),
                          ))
                      .toList(),
                  onChanged: (v) => setD(() => buId = v),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(labelText: 'Audit Reason'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: buId == null
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      _runBulk('assign_bu', businessUnitId: buId, reason: reasonCtrl.text.trim());
                    },
              child: const Text('Assign BU'),
            ),
          ],
        ),
      ),
    );
  }

  void _openBulkTypeDialog(BuildContext context) {
    var nextType = 'contract';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Change Employment Type (${_selectedIds.length} employees)'),
          content: DropdownButtonFormField<String>(
            initialValue: nextType,
            decoration: const InputDecoration(labelText: 'Employment Type'),
            items: const [
              DropdownMenuItem(value: 'contract', child: Text('Contract')),
              DropdownMenuItem(value: 'direct', child: Text('Direct')),
            ],
            onChanged: (v) => setD(() => nextType = v ?? 'contract'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _runBulk('change_employment_type', employmentType: nextType);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 2. CONTRACTOR MASTER
// -----------------------------------------------------------------------------
class ContractorMasterScreen extends ConsumerWidget {
  const ContractorMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Contractor Master',
      templateSheetName: '04_Contractors',
      excelMasterKey: 'contractor',
      records: m.contractors,
      addLabel: 'Add Contractor',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: () => _openDialog(context, ref, null),
      searchPredicate: (r, q) =>
          (r['code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['name'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Code')),
        DataColumn(label: Text('Name')),
        DataColumn(label: Text('Contact Person')),
        DataColumn(label: Text('Phone')),
        DataColumn(label: Text('Employees')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Actions')),
      ],
      rowBuilder: (r) {
        final empCount =
            m.employees.where((e) => e['contractor_id'] == r['id']).length;
        return DataRow(cells: [
          DataCell(Text((r['code'] ?? '').toString(),
              style: const TextStyle(fontWeight: FontWeight.w700))),
          DataCell(Text((r['name'] ?? '').toString())),
          DataCell(Text((r['contact_person'] ?? '—').toString())),
          DataCell(Text((r['phone'] ?? '—').toString())),
          DataCell(TextButton(
            onPressed: () => context.go('/management/masters/employees'),
            child: Text('$empCount workers'),
          )),
          DataCell(_activePill(r['is_active'] != false)),
          DataCell(Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Edit Contractor',
                icon: const Icon(Icons.edit_outlined, size: 19),
                onPressed: () => _openDialog(context, ref, r),
              ),
              _deleteIcon(
                context,
                ref,
                masterKey: 'contractor',
                id: (r['id'] ?? '').toString(),
                label: '${r['code']} — ${r['name']}',
              ),
            ],
          )),
        ]);
      },
    );
  }

  void _openDialog(
      BuildContext context, WidgetRef ref, Map<String, dynamic>? ex) {
    final code = TextEditingController(text: (ex?['code'] ?? '').toString());
    final name = TextEditingController(text: (ex?['name'] ?? '').toString());
    final person = TextEditingController(text: (ex?['contact_person'] ?? '').toString());
    final phone = TextEditingController(text: (ex?['phone'] ?? '').toString());
    final email = TextEditingController(text: (ex?['email'] ?? '').toString());
    var active = ex?['is_active'] != false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(ex == null ? 'Add Contractor' : 'Edit Contractor'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: code,
                  decoration: const InputDecoration(
                    labelText: 'Contractor Code (leave blank to auto-generate)',
                    hintText: 'Auto: CONT-001, CONT-002...',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Contractor Name *')),
                const SizedBox(height: 8),
                TextField(controller: person, decoration: const InputDecoration(labelText: 'Contact Person')),
                const SizedBox(height: 8),
                TextField(controller: phone, decoration: const InputDecoration(labelText: 'Phone')),
                const SizedBox(height: 8),
                TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: active, onChanged: (v) => setD(() => active = v)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty) {
                  _toast(ctx, 'Contractor Name is required.', isError: true);
                  return;
                }
                final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('contractor', {
                  if (ex != null) 'id': ex['id'],
                  if (code.text.trim().isNotEmpty) 'code': code.text.trim(),
                  'name': name.text.trim(),
                  'contact_person': person.text.trim(),
                  'phone': phone.text.trim(),
                  'email': email.text.trim(),
                  'is_active': active,
                });
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  _toast(context, err ?? 'Contractor saved.', isError: err != null);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 3. CUSTOMER MASTER
// -----------------------------------------------------------------------------
class CustomerMasterScreen extends ConsumerWidget {
  const CustomerMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Customer Master',
      templateSheetName: '05_Customers',
      excelMasterKey: 'customer',
      records: m.customers,
      addLabel: 'Add Customer',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: () => _openDialog(context, ref, m, null),
      searchPredicate: (r, q) =>
          (r['code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['name'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Code')),
        DataColumn(label: Text('Customer Name')),
        DataColumn(label: Text('Associated Parts')),
        DataColumn(label: Text('Remarks')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Actions')),
      ],
      rowBuilder: (r) {
        final partCount =
            m.parts.where((p) => p['customer_id'] == r['id']).length;
        return DataRow(cells: [
          DataCell(Text((r['code'] ?? '').toString(),
              style: const TextStyle(fontWeight: FontWeight.w700))),
          DataCell(Text((r['name'] ?? '').toString())),
          DataCell(TextButton(
            onPressed: () => context.go('/management/masters/parts'),
            child: Text('$partCount parts'),
          )),
          DataCell(Text((r['remarks'] ?? '—').toString())),
          DataCell(_activePill(r['is_active'] != false)),
          DataCell(Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Edit Customer',
                icon: const Icon(Icons.edit_outlined, size: 19),
                onPressed: () => _openDialog(context, ref, m, r),
              ),
              _deleteIcon(
                context,
                ref,
                masterKey: 'customer',
                id: (r['id'] ?? '').toString(),
                label: '${r['code']} — ${r['name']}',
              ),
            ],
          )),
        ]);
      },
    );
  }

  void _openDialog(BuildContext context, WidgetRef ref, Stage3MasterState m,
      Map<String, dynamic>? ex) {
    final code = TextEditingController(text: (ex?['code'] ?? '').toString());
    final name = TextEditingController(text: (ex?['name'] ?? '').toString());
    final remarks = TextEditingController(text: (ex?['remarks'] ?? '').toString());
    var active = ex?['is_active'] != false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final dupWarn = ex == null &&
              name.text.trim().isNotEmpty &&
              m.customers.any((c) =>
                  (c['name'] ?? '').toString().toLowerCase().trim() ==
                  name.text.trim().toLowerCase());
          return AlertDialog(
            title: Text(ex == null ? 'Add Customer' : 'Edit Customer'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: code, decoration: const InputDecoration(labelText: 'Customer Code *')),
                  const SizedBox(height: 8),
                  TextField(
                    controller: name,
                    onChanged: (_) => setD(() {}),
                    decoration: const InputDecoration(labelText: 'Customer Name *'),
                  ),
                  if (dupWarn)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: InfoNoticeBar(
                        message: 'Warning: A customer with this name already exists.',
                        color: Color(0xFFB45309),
                        backgroundColor: AppColors.orangeSoft,
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(controller: remarks, decoration: const InputDecoration(labelText: 'Remarks')),
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: active, onChanged: (v) => setD(() => active = v)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('customer', {
                    if (ex != null) 'id': ex['id'],
                    'code': code.text.trim(),
                    'name': name.text.trim(),
                    'remarks': remarks.text.trim(),
                    'is_active': active,
                  });
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    _toast(context, err ?? 'Customer saved.', isError: err != null);
                  }
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 4. SHIFT MASTER
// -----------------------------------------------------------------------------
class ShiftMasterScreen extends ConsumerWidget {
  const ShiftMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Shift Master (Asia/Kolkata)',
      templateSheetName: '15_Shifts',
      records: m.shifts,
      addLabel: 'Add Shift',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: () => _openShiftDialog(context, ref, m, null),
      searchPredicate: (r, q) =>
          (r['code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['name'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Code')),
        DataColumn(label: Text('Shift Name')),
        DataColumn(label: Text('Start (IST)')),
        DataColumn(label: Text('End (IST)')),
        DataColumn(label: Text('Break (min)')),
        DataColumn(label: Text('Crosses Midnight')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Actions')),
      ],
      rowBuilder: (r) => DataRow(cells: [
        DataCell(Text((r['code'] ?? '').toString(),
            style: const TextStyle(fontWeight: FontWeight.w700))),
        DataCell(Text((r['name'] ?? '').toString())),
        DataCell(Text((r['start_time_ist'] ?? (r['code'] == 'NIGHT' ? '20:00:00' : '08:00:00')).toString())),
        DataCell(Text((r['end_time_ist'] ?? (r['code'] == 'NIGHT' ? '08:00:00' : '20:00:00')).toString())),
        DataCell(Text('${r['break_minutes'] ?? 0}')),
        DataCell(Text(r['crosses_midnight'] == true ? 'Yes' : 'No')),
        DataCell(_activePill(r['is_active'] != false)),
        DataCell(IconButton(
          tooltip: 'Edit Shift',
          icon: const Icon(Icons.edit_outlined, size: 19),
          onPressed: () => _openShiftDialog(context, ref, m, r),
        )),
      ]),
    );
  }

  void _openShiftDialog(
    BuildContext context,
    WidgetRef ref,
    Stage3MasterState m,
    Map<String, dynamic>? existing,
  ) {
    final codeCtrl = TextEditingController(text: (existing?['code'] ?? '').toString());
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final startCtrl = TextEditingController(text: (existing?['start_time_ist'] ?? '08:00:00').toString());
    final endCtrl = TextEditingController(text: (existing?['end_time_ist'] ?? '20:00:00').toString());
    final breakCtrl = TextEditingController(text: '${existing?['break_minutes'] ?? 0}');
    var kind = (existing?['shift_kind'] ?? (existing?['code'] == 'NIGHT' ? 'night' : 'day')).toString();
    String? buId = existing?['business_unit_id'] as String?;
    var isActive = existing?['is_active'] != false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Shift' : 'Edit Shift ${existing['code']}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    decoration: const InputDecoration(labelText: 'Shift Code (e.g. DAY, NIGHT, GEN) *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Shift Name *'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: startCtrl,
                          decoration: const InputDecoration(labelText: 'Start HH:MM:SS *'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: endCtrl,
                          decoration: const InputDecoration(labelText: 'End HH:MM:SS *'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: breakCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Break (minutes)'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: kind,
                          decoration: const InputDecoration(labelText: 'Classification'),
                          items: const [
                            DropdownMenuItem(value: 'day', child: Text('Day')),
                            DropdownMenuItem(value: 'night', child: Text('Night')),
                          ],
                          onChanged: (v) => setD(() => kind = v ?? 'day'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: buId,
                    decoration: const InputDecoration(labelText: 'Business Unit Scope'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('All Plant Locations')),
                      ...m.businessUnits.map((b) => DropdownMenuItem<String?>(
                            value: b['id'] as String,
                            child: Text((b['name'] ?? '').toString()),
                          )),
                    ],
                    onChanged: (v) => setD(() => buId = v),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active Status'),
                    value: isActive,
                    onChanged: (v) => setD(() => isActive = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final err = await ref.read(stage3MasterProvider.notifier).upsertShift(
                      id: existing?['id'] as String?,
                      code: codeCtrl.text.trim(),
                      name: nameCtrl.text.trim(),
                      startTimeIst: startCtrl.text.trim(),
                      endTimeIst: endCtrl.text.trim(),
                      breakMinutes: int.tryParse(breakCtrl.text.trim()) ?? 0,
                      shiftKind: kind,
                      businessUnitId: buId,
                      isActive: isActive,
                    );
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  _toast(context, err ?? 'Shift saved.', isError: err != null);
                }
              },
              child: const Text('Save Shift'),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 5. OPERATION MASTER
// -----------------------------------------------------------------------------
class OperationMasterScreen extends ConsumerWidget {
  const OperationMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Operation Master',
      templateSheetName: '07_Operations',
      excelMasterKey: 'operation',
      records: m.operations,
      addLabel: 'Add Operation',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: () => _openDialog(context, ref, m, null),
      searchPredicate: (r, q) =>
          (r['operation_code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['operation_name'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Op Code')),
        DataColumn(label: Text('Operation Name')),
        DataColumn(label: Text('Business Unit')),
        DataColumn(label: Text('Description')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Actions')),
      ],
      rowBuilder: (r) => DataRow(cells: [
        DataCell(Text((r['operation_code'] ?? '').toString(),
            style: const TextStyle(fontWeight: FontWeight.w700))),
        DataCell(Text((r['operation_name'] ?? '').toString())),
        DataCell(Text(m.buNameById(r['business_unit_id'] as String?))),
        DataCell(Text((r['description'] ?? '—').toString())),
        DataCell(_activePill(r['is_active'] != false)),
        DataCell(Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Edit Operation',
              icon: const Icon(Icons.edit_outlined, size: 19),
              onPressed: () => _openDialog(context, ref, m, r),
            ),
            _deleteIcon(
              context,
              ref,
              masterKey: 'operation',
              id: (r['id'] ?? '').toString(),
              label: '${r['operation_code']} — ${r['operation_name']}',
            ),
          ],
        )),
      ]),
    );
  }

  void _openDialog(BuildContext context, WidgetRef ref, Stage3MasterState m,
      Map<String, dynamic>? ex) {
    final code = TextEditingController(text: (ex?['operation_code'] ?? '').toString());
    final name = TextEditingController(text: (ex?['operation_name'] ?? '').toString());
    final desc = TextEditingController(text: (ex?['description'] ?? '').toString());
    var buId = (ex?['business_unit_id'] as String?) ??
        (m.businessUnits.firstWhere((b) => b['is_active'] == true, orElse: () => m.businessUnits.first)['id'] as String);
    var active = ex?['is_active'] != false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(ex == null ? 'Add Operation' : 'Edit Operation'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: buId,
                  decoration: const InputDecoration(labelText: 'Business Unit *'),
                  items: m.businessUnits
                      .map((b) => DropdownMenuItem(value: b['id'] as String, child: Text((b['name'] ?? '').toString())))
                      .toList(),
                  onChanged: (v) => setD(() => buId = v ?? buId),
                ),
                const SizedBox(height: 8),
                TextField(controller: code, decoration: const InputDecoration(labelText: 'Operation Code *')),
                const SizedBox(height: 8),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Operation Name *')),
                const SizedBox(height: 8),
                TextField(controller: desc, decoration: const InputDecoration(labelText: 'Description')),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: active, onChanged: (v) => setD(() => active = v)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('operation', {
                  if (ex != null) 'id': ex['id'],
                  'business_unit_id': buId,
                  'operation_code': code.text.trim(),
                  'operation_name': name.text.trim(),
                  'description': desc.text.trim(),
                  'is_active': active,
                });
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  _toast(context, err ?? 'Operation saved.', isError: err != null);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 6. MACHINE MASTER
// -----------------------------------------------------------------------------
class MachineMasterScreen extends ConsumerWidget {
  const MachineMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Machine Master',
      templateSheetName: '08_Machines',
      excelMasterKey: 'machine',
      records: m.machines,
      addLabel: 'Add Machine',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: () => _openDialog(context, ref, m, null),
      searchPredicate: (r, q) =>
          (r['machine_number'] ?? '').toString().toLowerCase().contains(q) ||
          (r['machine_name'] ?? '').toString().toLowerCase().contains(q) ||
          (r['machine_type'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Machine Code')),
        DataColumn(label: Text('Machine Name')),
        DataColumn(label: Text('Type')),
        DataColumn(label: Text('Business Unit')),
        DataColumn(label: Text('Ops Mapped')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Actions')),
      ],
      rowBuilder: (r) {
        final opsCount = m.machineOperations
            .where((mo) => mo['machine_id'] == r['id'] && mo['is_active'] != false)
            .length;
        return DataRow(cells: [
          DataCell(Text((r['machine_number'] ?? '').toString(),
              style: const TextStyle(fontWeight: FontWeight.w700))),
          DataCell(Text((r['machine_name'] ?? '').toString())),
          DataCell(Text((r['machine_type'] ?? '—').toString())),
          DataCell(Text(m.buNameById(r['business_unit_id'] as String?))),
          DataCell(Text('$opsCount op(s)')),
          DataCell(
            r['is_under_maintenance'] == true
                ? const StatusPill(
                    label: 'Maintenance',
                    color: Color(0xFFB45309),
                    backgroundColor: AppColors.orangeSoft,
                    icon: Icons.build_circle_outlined,
                  )
                : _activePill(r['is_active'] != false),
          ),
          DataCell(Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: r['is_under_maintenance'] == true
                    ? 'Clear Maintenance Status'
                    : 'Mark Under Maintenance',
                icon: Icon(
                  Icons.build_circle_outlined,
                  size: 19,
                  color: r['is_under_maintenance'] == true
                      ? const Color(0xFFB45309)
                      : AppColors.textSecondary,
                ),
                onPressed: () async {
                  final next = r['is_under_maintenance'] != true;
                  final reasonCtrl = TextEditingController(
                    text: next ? 'Scheduled preventive maintenance' : 'Maintenance completed',
                  );
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(next
                          ? 'Mark ${r['machine_number']} Under Maintenance?'
                          : 'Return ${r['machine_number']} to Service?'),
                      content: TextField(
                        controller: reasonCtrl,
                        decoration: const InputDecoration(labelText: 'Audit Reason *'),
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
                      ],
                    ),
                  );
                  final reason = reasonCtrl.text.trim();
                  reasonCtrl.dispose();
                  if (ok != true || !context.mounted) return;
                  final err = await ref.read(stage3MasterProvider.notifier).setMachineMaintenance(
                        machineId: r['id'] as String,
                        underMaintenance: next,
                        reason: reason,
                      );
                  if (context.mounted) {
                    _toast(context, err ?? (next ? 'Marked under maintenance.' : 'Returned to service.'), isError: err != null);
                  }
                },
              ),
              IconButton(
                tooltip: 'Edit Machine',
                icon: const Icon(Icons.edit_outlined, size: 19),
                onPressed: () => _openDialog(context, ref, m, r),
              ),
              _deleteIcon(
                context,
                ref,
                masterKey: 'machine',
                id: (r['id'] ?? '').toString(),
                label: '${r['machine_number']} — ${r['machine_name']}',
              ),
            ],
          )),
        ]);
      },
    );
  }

  void _openDialog(BuildContext context, WidgetRef ref, Stage3MasterState m,
      Map<String, dynamic>? ex) {
    final code = TextEditingController(text: (ex?['machine_number'] ?? '').toString());
    final name = TextEditingController(text: (ex?['machine_name'] ?? '').toString());
    final type = TextEditingController(text: (ex?['machine_type'] ?? '').toString());
    var buId = (ex?['business_unit_id'] as String?) ??
        (m.businessUnits.firstWhere((b) => b['is_active'] == true, orElse: () => m.businessUnits.first)['id'] as String);
    var active = ex?['is_active'] != false;
    final selectedOps = m.machineOperations
        .where((mo) => mo['machine_id'] == ex?['id'] && mo['is_active'] != false)
        .map((mo) => mo['operation_id'] as String)
        .toSet();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(ex == null ? 'Add Machine' : 'Edit Machine'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: buId,
                    decoration: const InputDecoration(labelText: 'Business Unit *'),
                    items: m.businessUnits
                        .map((b) => DropdownMenuItem(value: b['id'] as String, child: Text((b['name'] ?? '').toString())))
                        .toList(),
                    onChanged: (v) => setD(() => buId = v ?? buId),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: code, decoration: const InputDecoration(labelText: 'Machine Code *')),
                  const SizedBox(height: 8),
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Machine Name *')),
                  const SizedBox(height: 8),
                  TextField(controller: type, decoration: const InputDecoration(labelText: 'Machine Type')),
                  const SizedBox(height: 10),
                  const Text('Eligible Operations', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: m.operations.where((o) => o['business_unit_id'] == buId).map((o) {
                      final oid = o['id'] as String;
                      return FilterChip(
                        label: Text('${o['operation_code']}'),
                        selected: selectedOps.contains(oid),
                        onSelected: (sel) => setD(() {
                          if (sel) {
                            selectedOps.add(oid);
                          } else {
                            selectedOps.remove(oid);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: active, onChanged: (v) => setD(() => active = v)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('machine', {
                  if (ex != null) 'id': ex['id'],
                  'business_unit_id': buId,
                  'machine_number': code.text.trim(),
                  'machine_name': name.text.trim(),
                  'machine_type': type.text.trim(),
                  'operation_ids': selectedOps.toList(),
                  'is_active': active,
                });
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  _toast(context, err ?? 'Machine saved.', isError: err != null);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 7. PART OPERATION MAPPING
// -----------------------------------------------------------------------------
class PartOperationMappingScreen extends ConsumerWidget {
  const PartOperationMappingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Part Operation Mapping',
      templateSheetName: '10_Part_Operations',
      records: m.partOperations,
      searchPredicate: (r, q) =>
          m.partNumberById(r['part_id'] as String?).toLowerCase().contains(q) ||
          m.operationCodeById(r['operation_id'] as String?).toLowerCase().contains(q) ||
          m.operationNameById(r['operation_id'] as String?).toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Part Number')),
        DataColumn(label: Text('Business Unit')),
        DataColumn(label: Text('Operation')),
        DataColumn(label: Text('Seq')),
        DataColumn(label: Text('Rate Status')),
        DataColumn(label: Text('FPI Required')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Delete')),
      ],
      rowBuilder: (r) {
        final rate = m.latestRateForPartOp(r['id'] as String);
        return DataRow(cells: [
          DataCell(TextButton(
            onPressed: () =>
                context.go('/management/masters/parts/${r['part_id']}'),
            child: Text(m.partNumberById(r['part_id'] as String?)),
          )),
          DataCell(Text(m.buNameById(r['business_unit_id'] as String?))),
          DataCell(Text('${m.operationCodeById(r['operation_id'] as String?)} — ${m.operationNameById(r['operation_id'] as String?)}')),
          DataCell(Text('${r['sequence_no'] ?? 10}')),
          DataCell(rate == null
              ? const Text('Rate Not Configured',
                  style: TextStyle(color: AppColors.red, fontWeight: FontWeight.w700))
              : Text('₹${rate['rate_per_piece']} / Nos',
                  style: const TextStyle(color: AppColors.green, fontWeight: FontWeight.w700))),
          DataCell(Text(r['inspection_required'] == false ? 'No' : 'Yes')),
          DataCell(_activePill(r['is_active'] != false)),
          DataCell(_deleteIcon(
            context,
            ref,
            masterKey: 'part_operation',
            id: (r['id'] ?? '').toString(),
            label: '${m.partNumberById(r['part_id'] as String?)} / ${m.operationCodeById(r['operation_id'] as String?)}',
          )),
        ]);
      },
    );
  }
}

// -----------------------------------------------------------------------------
// 8. PIECE RATE MASTER (Exact INR, Rate Not Configured, Revision History)
// -----------------------------------------------------------------------------
class PieceRateMasterScreen extends ConsumerWidget {
  const PieceRateMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    final poById = {for (final po in m.partOperations) po['id']: po};

    return _MasterListScaffold(
      title: 'Piece Rate Master (PER NOS, INR)',
      templateSheetName: '12_Piece_Rates',
      excelMasterKey: 'piece_rate',
      records: m.pieceRates,
      addLabel: 'Add Rate Revision',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: m.partOperations.isEmpty ? null : () => _openRateDialog(context, ref, m),
      extraHeader: const InfoNoticeBar(
        message:
            'Exact positive rates per Nos only. Missing rates display "Rate Not Configured" (never ₹0.00). Changing a rate creates a new revision and never recalculates historical approved earnings.',
      ),
      searchPredicate: (r, q) {
        final po = poById[r['part_operation_id']];
        final pn = m.partNumberById(po?['part_id'] as String?);
        final op = m.operationNameById(po?['operation_id'] as String?);
        return pn.toLowerCase().contains(q) ||
            op.toLowerCase().contains(q) ||
            (r['reason'] ?? '').toString().toLowerCase().contains(q);
      },
      columns: const [
        DataColumn(label: Text('Part')),
        DataColumn(label: Text('Operation')),
        DataColumn(label: Text('Rate / Nos')),
        DataColumn(label: Text('Rev')),
        DataColumn(label: Text('Effective From')),
        DataColumn(label: Text('Effective Until')),
        DataColumn(label: Text('Reason')),
        DataColumn(label: Text('Delete')),
      ],
      rowBuilder: (r) {
        final po = poById[r['part_operation_id']];
        return DataRow(cells: [
          DataCell(Text(m.partNumberById(po?['part_id'] as String?),
              style: const TextStyle(fontWeight: FontWeight.w700))),
          DataCell(Text(m.operationNameById(po?['operation_id'] as String?))),
          DataCell(Text(
            '₹${r['rate_per_piece']}',
            style: const TextStyle(
                fontWeight: FontWeight.w700, color: AppColors.green),
          )),
          DataCell(Text('R${r['revision_no'] ?? 1}')),
          DataCell(Text((r['effective_from'] ?? '').toString())),
          DataCell(Text((r['effective_until'] ?? 'Open').toString())),
          DataCell(Text((r['reason'] ?? '—').toString())),
          DataCell(_deleteIcon(
            context,
            ref,
            masterKey: 'piece_rate',
            id: (r['id'] ?? '').toString(),
            label: 'Rate ₹${r['rate_per_piece']} (R${r['revision_no'] ?? 1})',
          )),
        ]);
      },
    );
  }

  void _openRateDialog(
      BuildContext context, WidgetRef ref, Stage3MasterState m) {
    var poId = m.partOperations.first['id'] as String;
    final rateCtrl = TextEditingController();
    final effCtrl = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 10),
    );
    final reasonCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final current = m.latestRateForPartOp(poId);
          final oldVal = double.tryParse((current?['rate_per_piece'] ?? '').toString());
          final newVal = double.tryParse(rateCtrl.text.trim());
          final diff = (oldVal != null && newVal != null) ? newVal - oldVal : null;
          final pct = (diff != null && oldVal != null && oldVal > 0)
              ? diff * 100.0 / oldVal
              : null;
          return AlertDialog(
            title: const Text('Add / Revise Piece Rate'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: poId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Part — Operation *'),
                      items: m.partOperations.take(200).map((po) {
                        final label =
                            '${m.partNumberById(po['part_id'] as String?)} • ${m.operationCodeById(po['operation_id'] as String?)}';
                        return DropdownMenuItem(
                            value: po['id'] as String, child: Text(label));
                      }).toList(),
                      onChanged: (v) => setD(() => poId = v ?? poId),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      current == null
                          ? 'Existing Rate: Rate Not Configured'
                          : 'Existing Rate: ₹${current['rate_per_piece']} (Rev ${current['revision_no']})',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: current == null ? AppColors.red : AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: rateCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setD(() {}),
                      decoration: const InputDecoration(labelText: 'Proposed Rate Per Nos (INR) *'),
                    ),
                    if (diff != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Diff: ${diff >= 0 ? '+' : ''}₹${diff.toStringAsFixed(4)} (${pct?.toStringAsFixed(1)}%)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: diff >= 0 ? const Color(0xFFB45309) : AppColors.green,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: effCtrl,
                      decoration: const InputDecoration(labelText: 'Effective From (YYYY-MM-DD) *'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(labelText: 'Revision Reason *'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('piece_rate', {
                    'part_operation_id': poId,
                    'rate_per_piece': rateCtrl.text.trim(),
                    'effective_from': effCtrl.text.trim(),
                    'reason': reasonCtrl.text.trim(),
                  });
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    _toast(context, err ?? 'Piece rate revision saved.', isError: err != null);
                  }
                },
                child: const Text('Save Revision'),
              ),
            ],
          );
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 9. GROUP & DISTRIBUTION MASTER (Strict 100.00% Live Sum!)
// -----------------------------------------------------------------------------
class GroupMasterScreen extends ConsumerWidget {
  const GroupMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Production Group & Distribution Master',
      templateSheetName: '13_Production_Groups',
      records: m.productionGroups,
      addLabel: 'Add / Edit Group Split',
      onRefresh: () =>
          ref.read(stage3MasterProvider.notifier).loadAll(force: true),
      onAdd: m.employees.isEmpty ? null : () => _openGroupDialog(context, ref, m),
      searchPredicate: (r, q) =>
          (r['group_code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['group_name'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Group Code')),
        DataColumn(label: Text('Group Name')),
        DataColumn(label: Text('Business Unit')),
        DataColumn(label: Text('Distribution (Must = 100%)')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Delete')),
      ],
      rowBuilder: (r) {
        final revs = m.groupRevisions
            .where((gr) => gr['group_id'] == r['id'] && gr['is_active'] == true)
            .toList()
          ..sort((a, b) => ((b['revision_no'] as num?) ?? 0)
              .compareTo((a['revision_no'] as num?) ?? 0));
        final mems = revs.isNotEmpty
            ? ((revs.first['members'] as List?) ?? const [])
            : const [];
        final summary = mems
            .whereType<Map>()
            .map((e) =>
                '${e['employee_code']} (${((e['percentage_bps'] as num) / 100).toStringAsFixed(0)}%)')
            .join(', ');
        return DataRow(cells: [
          DataCell(Text((r['group_code'] ?? '').toString(),
              style: const TextStyle(fontWeight: FontWeight.w700))),
          DataCell(Text((r['group_name'] ?? '').toString())),
          DataCell(Text(m.buNameById(r['business_unit_id'] as String?))),
          DataCell(Text(summary.isEmpty ? 'No revision' : summary)),
          DataCell(_activePill(r['is_active'] != false)),
          DataCell(_deleteIcon(
            context,
            ref,
            masterKey: 'production_group',
            id: (r['id'] ?? '').toString(),
            label: '${r['group_code']} — ${r['group_name']}',
          )),
        ]);
      },
    );
  }

  void _openGroupDialog(
      BuildContext context, WidgetRef ref, Stage3MasterState m) {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final buId = (m.businessUnits.firstWhere((b) => b['is_active'] == true, orElse: () => m.businessUnits.first)['id'] as String);
    final activeEmps = m.employees.where((e) => e['is_active'] != false).toList();
    final rows = <({String empId, TextEditingController pct})>[
      if (activeEmps.isNotEmpty) (empId: activeEmps[0]['id'] as String, pct: TextEditingController(text: '50')),
      if (activeEmps.length > 1) (empId: activeEmps[1]['id'] as String, pct: TextEditingController(text: '30')),
      if (activeEmps.length > 2) (empId: activeEmps[2]['id'] as String, pct: TextEditingController(text: '20')),
    ];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final totalPct = rows.fold<double>(
            0,
            (s, r) => s + (double.tryParse(r.pct.text.trim()) ?? 0),
          );
          final isExact = (totalPct - 100.0).abs() < 0.001;
          return AlertDialog(
            title: const Text('Configure Production Group (100% Rule)'),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Group Code *')),
                    const SizedBox(height: 8),
                    TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Group Name *')),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isExact ? AppColors.greenSoft : AppColors.redSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(isExact ? Icons.check_circle : Icons.error_outline,
                              color: isExact ? AppColors.green : AppColors.red),
                          const SizedBox(width: 8),
                          Text(
                            'Running Total: ${totalPct.toStringAsFixed(2)}% ${isExact ? '(VALID)' : '(Must equal 100%)'}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: isExact ? AppColors.green : AppColors.red,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < rows.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                initialValue: rows[i].empId,
                                isExpanded: true,
                                items: activeEmps
                                    .map((e) => DropdownMenuItem(
                                          value: e['id'] as String,
                                          child: Text('${e['employee_code']} — ${e['full_name']}'),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setD(() => rows[i] = (empId: v, pct: rows[i].pct));
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 90,
                              child: TextField(
                                controller: rows[i].pct,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                onChanged: (_) => setD(() {}),
                                decoration: const InputDecoration(labelText: '%'),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: AppColors.red),
                              onPressed: rows.length > 1
                                  ? () => setD(() => rows.removeAt(i))
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () {
                        if (activeEmps.isNotEmpty) {
                          setD(() => rows.add((
                                empId: activeEmps.first['id'] as String,
                                pct: TextEditingController(text: '0'),
                              )));
                        }
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('Add Member'),
                    ),
                    const Divider(),
                    const Text(
                      'Financial Preview on ₹6,000 Group Earnings:',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      rows.map((r) {
                        final p = double.tryParse(r.pct.text.trim()) ?? 0;
                        return '${m.employeeCodeById(r.empId)}: ₹${(6000 * p / 100).toStringAsFixed(0)}';
                      }).join(' • '),
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: !isExact
                    ? null
                    : () async {
                        final err = await ref.read(stage3MasterProvider.notifier).upsertGroup({
                          'group_code': codeCtrl.text.trim(),
                          'group_name': nameCtrl.text.trim(),
                          'business_unit_id': buId,
                          'members': rows
                              .map((r) => {
                                    'employee_id': r.empId,
                                    'percentage_bps':
                                        ((double.tryParse(r.pct.text.trim()) ?? 0) * 100).round(),
                                  })
                              .toList(),
                        });
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          _toast(context, err ?? 'Group saved.', isError: err != null);
                        }
                      },
                child: const Text('Save Group Revision'),
              ),
            ],
          );
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 10. MEASURING INSTRUMENT MASTER
// -----------------------------------------------------------------------------
class InstrumentMasterScreen extends ConsumerWidget {
  const InstrumentMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    return _MasterListScaffold(
      title: 'Measuring Instrument Master',
      templateSheetName: '18_Measuring_Instruments',
      excelMasterKey: 'instrument',
      records: m.measuringInstruments,
      addLabel: 'Add Instrument',
      onAdd: () => _openDialog(context, ref, null),
      searchPredicate: (r, q) =>
          (r['code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['name'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Code')),
        DataColumn(label: Text('Instrument Name')),
        DataColumn(label: Text('Type')),
        DataColumn(label: Text('Range')),
        DataColumn(label: Text('Least Count')),
        DataColumn(label: Text('Cal Due')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Edit')),
      ],
      rowBuilder: (r) => DataRow(cells: [
        DataCell(Text((r['code'] ?? '').toString(),
            style: const TextStyle(fontWeight: FontWeight.w700))),
        DataCell(Text((r['name'] ?? '').toString())),
        DataCell(Text((r['instrument_type'] ?? '—').toString())),
        DataCell(Text((r['measuring_range'] ?? '—').toString())),
        DataCell(Text((r['least_count'] ?? '—').toString())),
        DataCell(Text((r['calibration_due_date'] ?? '—').toString())),
        DataCell(_activePill(r['is_active'] != false)),
        DataCell(Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 19),
              onPressed: () => _openDialog(context, ref, r),
            ),
            _deleteIcon(
              context,
              ref,
              masterKey: 'instrument',
              id: (r['id'] ?? '').toString(),
              label: '${r['code']} — ${r['name']}',
            ),
          ],
        )),
      ]),
    );
  }

  void _openDialog(
      BuildContext context, WidgetRef ref, Map<String, dynamic>? ex) {
    final code = TextEditingController(text: (ex?['code'] ?? '').toString());
    final name = TextEditingController(text: (ex?['name'] ?? '').toString());
    final range = TextEditingController(text: (ex?['measuring_range'] ?? '').toString());
    final lc = TextEditingController(text: (ex?['least_count'] ?? '').toString());
    final unit = TextEditingController(text: (ex?['unit'] ?? 'mm').toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ex == null ? 'Add Instrument' : 'Edit Instrument'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: code, decoration: const InputDecoration(labelText: 'Instrument Code *')),
              const SizedBox(height: 8),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Instrument Name *')),
              const SizedBox(height: 8),
              TextField(controller: range, decoration: const InputDecoration(labelText: 'Measuring Range')),
              const SizedBox(height: 8),
              TextField(controller: lc, decoration: const InputDecoration(labelText: 'Least Count')),
              const SizedBox(height: 8),
              TextField(controller: unit, decoration: const InputDecoration(labelText: 'Unit')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('instrument', {
                if (ex != null) 'id': ex['id'],
                'code': code.text.trim(),
                'name': name.text.trim(),
                'measuring_range': range.text.trim(),
                'least_count': lc.text.trim(),
                'unit': unit.text.trim(),
              });
              if (ctx.mounted) {
                Navigator.pop(ctx);
                _toast(context, err ?? 'Instrument saved.', isError: err != null);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 11. REJECTION & REWORK REASON MASTERS
// -----------------------------------------------------------------------------
class ReasonMasterScreen extends ConsumerWidget {
  const ReasonMasterScreen({super.key, required this.isRework});
  final bool isRework;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    final list = isRework ? m.reworkReasons : m.rejectionReasons;
    return _MasterListScaffold(
      title: isRework
          ? 'Rework Reason Master (Zero Additional Pay)'
          : 'Rejection Reason Master',
      templateSheetName:
          isRework ? '20_Rework_Reasons' : '19_Rejection_Reasons',
      excelMasterKey: isRework ? 'rework_reason' : 'rejection_reason',
      records: list,
      addLabel: isRework ? 'Add Rework Reason' : 'Add Rejection Reason',
      onAdd: () => _openDialog(context, ref, null),
      searchPredicate: (r, q) =>
          (r['code'] ?? '').toString().toLowerCase().contains(q) ||
          (r['reason_text'] ?? '').toString().toLowerCase().contains(q),
      columns: const [
        DataColumn(label: Text('Code')),
        DataColumn(label: Text('Description')),
        DataColumn(label: Text('Business Unit')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Edit')),
      ],
      rowBuilder: (r) => DataRow(cells: [
        DataCell(Text((r['code'] ?? '').toString(),
            style: const TextStyle(fontWeight: FontWeight.w700))),
        DataCell(Text((r['reason_text'] ?? '').toString())),
        DataCell(Text(r['business_unit_id'] == null
            ? 'All Units'
            : m.buNameById(r['business_unit_id'] as String?))),
        DataCell(_activePill(r['is_active'] != false)),
        DataCell(Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 19),
              onPressed: () => _openDialog(context, ref, r),
            ),
            _deleteIcon(
              context,
              ref,
              masterKey: isRework ? 'rework_reason' : 'rejection_reason',
              id: (r['id'] ?? '').toString(),
              label: '${r['code']} — ${r['reason_text']}',
            ),
          ],
        )),
      ]),
    );
  }

  void _openDialog(
      BuildContext context, WidgetRef ref, Map<String, dynamic>? ex) {
    final code = TextEditingController(text: (ex?['code'] ?? '').toString());
    final text = TextEditingController(text: (ex?['reason_text'] ?? '').toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ex == null ? 'Add Reason' : 'Edit Reason'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: code, decoration: const InputDecoration(labelText: 'Reason Code *')),
              const SizedBox(height: 8),
              TextField(controller: text, decoration: const InputDecoration(labelText: 'Reason Description *')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final err = await ref.read(stage3MasterProvider.notifier).upsertMaster(
                isRework ? 'rework_reason' : 'rejection_reason',
                {
                  if (ex != null) 'id': ex['id'],
                  'code': code.text.trim(),
                  'reason_text': text.text.trim(),
                },
              );
              if (ctx.mounted) {
                Navigator.pop(ctx);
                _toast(context, err ?? 'Reason saved.', isError: err != null);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 12. USER ROLE MASTER (incl. Staged Excel Management Accounts Review!)
// -----------------------------------------------------------------------------
class UserRoleMasterScreen extends ConsumerWidget {
  const UserRoleMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    final staged = m.proposedManagementAccounts;

    return ManagementScaffold(
      pageTitle: 'User Role Master & Staged Reviews',
      activeRoute: '/management/masters',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.go('/management/masters'),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Master Data'),
              ),
            ),
            const InfoNoticeBar(
              message:
                  'Excel imports NEVER escalate privileges or create passwords. Proposed management users and supervisor mappings land below for explicit Plant Head review.',
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Approved RBAC Role Matrix (6 Roles)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.navy)),
                    const SizedBox(height: 10),
                    for (final row in const [
                      ('Plant Head', 'All BUs (incl. inactive)', 'Full Admin & Financials (No FPI bypass)'),
                      ('Operational Head', 'All Active BUs', 'Operations + Read-Only Financials'),
                      ('Production Supervisor', 'Assigned BU only', 'Qty Approval ONLY • ZERO Financials'),
                      ('Quality Supervisor', 'Authorized BU(s)', 'FPI Approval / Hold • ZERO Financials'),
                      ('In-Process Inspection', 'Authorized BU(s)', 'In-Process Checks & Holds • ZERO Financials'),
                      ('Employee', 'Registered Kiosk + PIN', 'Personal Jobs, FPI & Own Earnings'),
                    ])
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.shield_outlined, color: AppColors.navy),
                        title: Text(row.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${row.$2} • ${row.$3}'),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Staged Proposed Accounts / Supervisor Mappings (${staged.length})',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.navy),
                    ),
                    const SizedBox(height: 8),
                    if (staged.isEmpty)
                      const Text('No staged proposals from Excel imports.')
                    else
                      for (final p in staged)
                        ListTile(
                          leading: const Icon(Icons.pending_actions_outlined, color: Color(0xFFB45309)),
                          title: Text('${p['full_name']} (${p['email']})'),
                          subtitle: Text('Role: ${p['proposed_role']} • BU: ${p['proposed_bu_name'] ?? 'All'} • Status: ${p['status']}'),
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

// -----------------------------------------------------------------------------
// 13. APPLICATION SETTINGS
// -----------------------------------------------------------------------------
class ApplicationSettingsScreen extends ConsumerWidget {
  const ApplicationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(demoAppProvider);
    final live = ref.read(liveBackendServiceProvider);
    final timeoutSec = live.employeeIdleTimeoutSeconds;
    final timeoutLabel = timeoutSec >= 60 && timeoutSec % 60 == 0
        ? '${timeoutSec ~/ 60} minute(s) ($timeoutSec seconds)'
        : '$timeoutSec seconds';
    return ManagementScaffold(
      pageTitle: 'System Configuration',
      activeRoute: '/management/settings',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.go('/management/settings'),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Settings'),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Operational Configuration',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.navy)),
                    const Divider(height: 22),
                    _kv('Company', 'Vijaya Manohar Industries Pvt. Ltd.'),
                    _kv('Timezone', 'Asia/Kolkata (IST, UTC+05:30)'),
                    _kv('Currency', 'INR (₹) — Indian number formatting'),
                    _kv('Date / Time Format', 'DD/MM/YYYY • 12-hour AM/PM'),
                    _kv('Day Shift', '08:00 AM – 08:00 PM'),
                    _kv('Night Shift', '08:00 PM – 08:00 AM (Next Day)'),
                    _kv('Employee Kiosk Inactivity Timeout', timeoutLabel),
                    _kv('PIN Lockout Policy', '5 failed attempts → 15 min lockout'),
                    _kv('Photography Capture', 'Disabled (Engineering Drawings & SOP PDFs only)'),
                    _kv('Active User', '${demo.session?.fullName ?? '—'} (${demo.session?.role.label ?? '—'})'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 240,
              child: Text(k, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            ),
            Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5))),
          ],
        ),
      );
}

// -----------------------------------------------------------------------------
// 14. REAL USER MANAGEMENT SCREEN (Management Accounts + Active Status + PIN Link)
// -----------------------------------------------------------------------------
class UserManagementScreen extends ConsumerStatefulWidget {
  const UserManagementScreen({super.key});

  @override
  ConsumerState<UserManagementScreen> createState() =>
      _UserManagementScreenState();
}

class _UserManagementScreenState extends ConsumerState<UserManagementScreen> {
  List<Map<String, dynamic>> _users = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    if (AppConfig.isDemo) {
      final accts = DemoSeed.managementAccounts();
      setState(() {
        _users = accts
            .map((a) => <String, dynamic>{
                  'id': a.userId,
                  'full_name': a.fullName,
                  'designation': a.designation,
                  'is_active': true,
                  'assignments': [
                    {
                      'is_active': true,
                      'roles': {'name': a.role.label},
                      'business_units': {'name': a.buScope.label},
                    }
                  ],
                })
            .toList();
        _loading = false;
      });
      return;
    }
    try {
      final list =
          await ref.read(liveBackendServiceProvider).fetchManagementUsers();
      if (mounted) {
        setState(() {
          _users = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Unable to load management accounts: $e';
        });
      }
    }
  }

  Future<void> _openUserDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final assigns = (existing?['assignments'] as List? ?? const []);
    final firstAssign = assigns.isNotEmpty ? assigns.first as Map : null;
    final existingRoleCode =
        ((firstAssign?['roles'] as Map?)?['code'] ?? 'production_supervisor')
            .toString();
    final existingBuId = firstAssign?['business_unit_id']?.toString();

    final nameCtrl =
        TextEditingController(text: (existing?['full_name'] ?? '').toString());
    final userCtrl =
        TextEditingController(text: (existing?['username'] ?? '').toString());
    final desigCtrl = TextEditingController(
      text: (existing?['designation'] ?? 'Supervisor').toString(),
    );
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String roleCode = const [
      'plant_head',
      'operational_head',
      'production_supervisor',
      'quality_supervisor',
      'in_process_inspection',
    ].contains(existingRoleCode)
        ? existingRoleCode
        : 'production_supervisor';
    final bus = ref.read(demoAppProvider).businessUnits;
    String? buId = existingBuId ??
        ((roleCode == 'plant_head' ||
                roleCode == 'operational_head' ||
                roleCode == 'quality_supervisor' ||
                roleCode == 'in_process_inspection')
            ? null
            : (bus.where((b) => b.isActive).firstOrNull?.id ?? bus.firstOrNull?.id));

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final needsBu = roleCode == 'production_supervisor' ||
              roleCode == 'quality_supervisor' ||
              roleCode == 'in_process_inspection';
          return AlertDialog(
            title: Text(isEdit ? 'Edit Management User' : 'Add Management User'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Full Name *',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: userCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Username (for login) *',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: desigCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Designation',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: roleCode,
                      decoration: const InputDecoration(
                        labelText: 'Role *',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'plant_head',
                          child: Text('Plant Head'),
                        ),
                        DropdownMenuItem(
                          value: 'operational_head',
                          child: Text('Operational Head'),
                        ),
                        DropdownMenuItem(
                          value: 'production_supervisor',
                          child: Text('Production Supervisor'),
                        ),
                        DropdownMenuItem(
                          value: 'quality_supervisor',
                          child: Text('Quality Supervisor'),
                        ),
                        DropdownMenuItem(
                          value: 'in_process_inspection',
                          child: Text('In-Process Inspection'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDlg(() => roleCode = v);
                      },
                    ),
                    if (needsBu && bus.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String?>(
                        initialValue: buId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Business Unit Access',
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All Plant Locations (recommended for QC / Inspector)'),
                          ),
                          ...bus.map((b) => DropdownMenuItem<String?>(
                                value: b.id,
                                child: Text(b.name),
                              )),
                        ],
                        onChanged: (v) => setDlg(() => buId = v),
                      ),
                    ],
                    if (!isEdit) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: emailCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Email (optional, for password recovery)',
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: passCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: isEdit
                            ? 'New Password (leave blank to keep current)'
                            : 'Initial Password (min 8 chars) *',
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(isEdit ? 'Save Changes' : 'Create User'),
              ),
            ],
          );
        },
      ),
    );

    final fullName = nameCtrl.text.trim();
    final username = userCtrl.text.trim();
    final desig = desigCtrl.text.trim();
    final email = emailCtrl.text.trim();
    final password = passCtrl.text;
    nameCtrl.dispose();
    userCtrl.dispose();
    desigCtrl.dispose();
    emailCtrl.dispose();
    passCtrl.dispose();

    if (saved != true || !mounted) return;
    if (fullName.isEmpty || username.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Full name and username are required.'),
          backgroundColor: AppColors.red,
        ),
      );
      return;
    }
    if (!isEdit && password.length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 8 characters.'),
          backgroundColor: AppColors.red,
        ),
      );
      return;
    }
    if (AppConfig.isDemo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('User creation/editing is live-backend only.'),
        ),
      );
      return;
    }

    final live = ref.read(liveBackendServiceProvider);
    final err = isEdit
        ? await live.updateManagementUser(
            userId: existing['id'] as String,
            fullName: fullName,
            username: username,
            designation: desig.isEmpty ? 'Manager' : desig,
            roleCode: roleCode,
            businessUnitId: (roleCode == 'plant_head' || roleCode == 'operational_head')
                ? null
                : buId,
            newPassword: password.isNotEmpty ? password : null,
          )
        : await live.createManagementUser(
            fullName: fullName,
            username: username,
            designation: desig.isEmpty ? 'Manager' : desig,
            roleCode: roleCode,
            businessUnitId: (roleCode == 'plant_head' || roleCode == 'operational_head')
                ? null
                : buId,
            email: email.isEmpty ? null : email,
            password: password,
          );
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.red),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isEdit ? 'User updated.' : 'User account created.'),
        backgroundColor: AppColors.green,
      ),
    );
    await _load();
  }

  Future<void> _toggleActive(Map<String, dynamic> user, bool nextActive) async {
    final currentUid = ref.read(demoAppProvider).session?.userId;
    if (user['id'] == currentUid && !nextActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You cannot deactivate your own active session.'),
          backgroundColor: AppColors.red,
        ),
      );
      return;
    }
    if (AppConfig.isDemo) {
      setState(() => user['is_active'] = nextActive);
      return;
    }
    final err = await ref
        .read(liveBackendServiceProvider)
        .updateManagementUser(
          userId: user['id'] as String,
          isActive: nextActive,
        );
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.red),
      );
      return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    return ManagementScaffold(
      pageTitle: 'User Management',
      activeRoute: '/management/settings',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/management/settings'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Settings'),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _openUserDialog(),
                      icon: const Icon(Icons.person_add_alt_1, size: 17),
                      label: const Text('Add User'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/management/masters/employees'),
                      icon: const Icon(Icons.pin_outlined, size: 17),
                      label: const Text('Employee PIN Resets'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/management/masters/user-roles'),
                      icon: const Icon(Icons.shield_outlined, size: 17),
                      label: const Text('Role Permissions'),
                    ),
                    IconButton.outlined(
                      tooltip: 'Refresh',
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Card(
                color: AppColors.redSoft,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, style: const TextStyle(color: AppColors.red)),
                ),
              )
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Management Accounts (${_users.length})',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final u in _users) ...[
                        Builder(builder: (context) {
                          final active = u['is_active'] != false;
                          final isSelf = u['id'] == app.session?.userId;
                          final assigns =
                              (u['assignments'] as List? ?? const []);
                          final roleText = assigns
                              .map((a) {
                                final r = (a['roles'] as Map?)?['name'] ?? '';
                                final bu = (a['business_units'] as Map?)?['name'];
                                return bu != null && bu.toString().isNotEmpty
                                    ? '$r — $bu'
                                    : '$r — All Plant Locations';
                              })
                              .where((s) => s.isNotEmpty)
                              .join(' • ');
                          return ListTile(
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 6),
                            leading: CircleAvatar(
                              backgroundColor: active
                                  ? AppColors.blueSoft
                                  : Colors.grey.shade200,
                              child: Icon(
                                Icons.person_outline,
                                color: active ? AppColors.navy : Colors.grey,
                              ),
                            ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    '${u['full_name'] ?? 'User'}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (u['username'] != null &&
                                    u['username'].toString().isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '(@${u['username']})',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                                if (isSelf) ...[
                                  const SizedBox(width: 8),
                                  const StatusPill(
                                    label: 'You',
                                    icon: Icons.person_outline,
                                    color: AppColors.blue,
                                    backgroundColor: AppColors.blueSoft,
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text(
                              '${u['designation'] ?? ''}${roleText.isNotEmpty ? ' • $roleText' : ''}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            trailing: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 4,
                              children: [
                                IconButton(
                                  tooltip: 'Edit user / role / password',
                                  icon: const Icon(Icons.edit_outlined, size: 19),
                                  onPressed: () => _openUserDialog(existing: u),
                                ),
                                if (!isSelf)
                                  IconButton(
                                    tooltip: 'Delete unused user',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 19, color: AppColors.red),
                                    onPressed: () async {
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (ctx) => AlertDialog(
                                          title: const Text('Delete User Account?'),
                                          content: Text(
                                            'Permanently delete "${u['full_name']}"? Blocked automatically if they have recorded approvals or inspections.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(ctx, false),
                                              child: const Text('Cancel'),
                                            ),
                                            FilledButton(
                                              style: FilledButton.styleFrom(
                                                  backgroundColor: AppColors.red),
                                              onPressed: () => Navigator.pop(ctx, true),
                                              child: const Text('Delete'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (ok != true || !mounted) return;
                                      final err = await ref
                                          .read(liveBackendServiceProvider)
                                          .deleteManagementUser(u['id'].toString());
                                      if (!mounted || !context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(err ?? 'User deleted.'),
                                          backgroundColor: err != null
                                              ? AppColors.red
                                              : AppColors.green,
                                        ),
                                      );
                                      if (err == null) await _load();
                                    },
                                  ),
                                Switch(
                                  value: active,
                                  onChanged: isSelf
                                      ? null
                                      : (v) => _toggleActive(u, v),
                                ),
                              ],
                            ),
                          );
                        }),
                        const Divider(height: 1),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const InfoNoticeBar(
                message:
                    'All account creations, role/Business Unit updates, activations, and password resets are audited. Employee 4-digit PIN resets are managed inside Employee Master.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
