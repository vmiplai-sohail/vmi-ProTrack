/// Stage 3.1 — Simplified 3-Tab Part Master (central component setup screen!).
///   Tab 1: Part Details (searchable customer + inline add, material, weight, thickness, drawing upload)
///   Tab 2: Processes & Piece Rates (editable table: Seq, BU, Operation, Machine, Rate/Nos, Status)
///   Tab 3: First Piece Inspection (simple table: Sr No, Dimension, Min, Max, Unit, Type)
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../core/widgets/searchable_dropdown.dart';
import '../management/management_shell.dart';
import 'file_validator.dart';
import 'inline_pdf_viewer.dart';
import 'master_data_service.dart';
import 'simple_master_excel.dart';

class PartMasterListScreen extends ConsumerStatefulWidget {
  const PartMasterListScreen({super.key});

  @override
  ConsumerState<PartMasterListScreen> createState() =>
      _PartMasterListScreenState();
}

class _PartMasterListScreenState extends ConsumerState<PartMasterListScreen> {
  String _search = '';
  String _statusFilter = 'active'; // active | inactive | all
  int _page = 0;
  static const _perPage = 15;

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
    final activeCount =
        m.parts.where((p) => p['is_active'] != false).length;
    final q = _search.toLowerCase().trim();
    final filtered = m.parts.where((p) {
      final isAct = p['is_active'] != false;
      if (_statusFilter == 'active' && !isAct) return false;
      if (_statusFilter == 'inactive' && isAct) return false;
      if (q.isEmpty) return true;
      final cust = m.customerNameById(p['customer_id'] as String?).toLowerCase();
      return (p['part_number'] ?? '').toString().toLowerCase().contains(q) ||
          (p['part_name'] ?? '').toString().toLowerCase().contains(q) ||
          (p['drawing_number'] ?? '').toString().toLowerCase().contains(q) ||
          cust.contains(q);
    }).toList();

    final pages = (filtered.length / _perPage).ceil().clamp(1, 999);
    final safePage = _page.clamp(0, pages - 1);
    final slice = filtered.skip(safePage * _perPage).take(_perPage).toList();

    return ManagementScaffold(
      pageTitle: 'Part Master ($activeCount active / ${m.parts.length} total)',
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
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Master Data'),
                ),
                FilledButton.icon(
                  onPressed: () => _openAddPartDialog(context, m),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Part'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      SimpleMasterExcel.downloadSample(context, 'part'),
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('Download Sample Excel'),
                ),
                OutlinedButton.icon(
                  onPressed: () => SimpleMasterExcel.pickPreviewAndImport(
                    context,
                    ref,
                    'part',
                    displayName: 'Part Master',
                  ),
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('Import Excel'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Active ($activeCount)'),
                  selected: _statusFilter == 'active',
                  onSelected: (_) => setState(() {
                    _statusFilter = 'active';
                    _page = 0;
                  }),
                ),
                ChoiceChip(
                  label: Text('Inactive (${m.parts.length - activeCount})'),
                  selected: _statusFilter == 'inactive',
                  onSelected: (_) => setState(() {
                    _statusFilter = 'inactive';
                    _page = 0;
                  }),
                ),
                ChoiceChip(
                  label: Text('All (${m.parts.length})'),
                  selected: _statusFilter == 'all',
                  onSelected: (_) => setState(() {
                    _statusFilter = 'all';
                    _page = 0;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search part number, part name, or customer...',
                isDense: true,
              ),
              onChanged: (v) => setState(() {
                _search = v;
                _page = 0;
              }),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, c) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minWidth: c.maxWidth),
                          child: DataTable(
                            columnSpacing: 14,
                            horizontalMargin: 10,
                            columns: const [
                              DataColumn(label: Text('Customer')),
                              DataColumn(label: Text('Part Number')),
                              DataColumn(label: Text('Part Name')),
                              DataColumn(label: Text('Rev')),
                              DataColumn(label: Text('Operations')),
                              DataColumn(label: Text('Drawing')),
                              DataColumn(label: Text('FPI')),
                              DataColumn(label: Text('Status')),
                              DataColumn(label: Text('Actions')),
                            ],
                            rows: slice.map((p) {
                              final pid = p['id'] as String;
                              final ops = m.partOperations
                                  .where((po) => po['part_id'] == pid && po['is_active'] != false)
                                  .toList();
                              final hasDrg = p['drawing_doc_id'] != null ||
                                  m.engineeringDocuments.any((d) => d['part_id'] == pid && d['doc_type'] == 'drawing');
                              final hasFpi = ops.any((po) =>
                                  m.inspectionTemplates.any((t) => t['part_operation_id'] == po['id']));
                              return DataRow(cells: [
                                DataCell(Text(m.customerNameById(p['customer_id'] as String?))),
                                DataCell(TextButton(
                                  onPressed: () => context.go('/management/masters/parts/$pid'),
                                  child: Text(
                                    (p['part_number'] ?? '').toString(),
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                )),
                                DataCell(ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 200),
                                  child: Text((p['part_name'] ?? '').toString(),
                                      overflow: TextOverflow.ellipsis),
                                )),
                                DataCell(Text((p['current_revision'] ?? 'R01').toString())),
                                DataCell(Text('${ops.length}')),
                                DataCell(Icon(
                                  hasDrg ? Icons.check_circle : Icons.remove_circle_outline,
                                  size: 18,
                                  color: hasDrg ? AppColors.green : const Color(0xFFB45309),
                                )),
                                DataCell(Icon(
                                  hasFpi ? Icons.check_circle : Icons.remove_circle_outline,
                                  size: 18,
                                  color: hasFpi ? AppColors.green : const Color(0xFFB45309),
                                )),
                                DataCell(StatusPill(
                                  label: p['is_active'] != false ? 'Active' : 'Inactive',
                                  color: p['is_active'] != false ? AppColors.green : AppColors.textSecondary,
                                  backgroundColor: p['is_active'] != false ? AppColors.greenSoft : AppColors.background,
                                  icon: p['is_active'] != false ? Icons.check_circle_outline : Icons.block_outlined,
                                )),
                                DataCell(Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Open Part',
                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                      onPressed: () => context.go('/management/masters/parts/$pid'),
                                    ),
                                    IconButton(
                                      tooltip: 'Copy Similar Part',
                                      icon: const Icon(Icons.copy_outlined, size: 18),
                                      onPressed: () => _copyPart(context, p),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete Part',
                                      icon: const Icon(Icons.delete_outline,
                                          size: 18, color: AppColors.red),
                                      onPressed: () async {
                                        final ok = await showDialog<bool>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text('Delete Part?'),
                                            content: Text(
                                              'Permanently delete "${p['part_number']} — ${p['part_name']}"? Blocked automatically if production history exists.',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx, false),
                                                child: const Text('Cancel'),
                                              ),
                                              FilledButton(
                                                style: FilledButton.styleFrom(
                                                    backgroundColor:
                                                        AppColors.red),
                                                onPressed: () =>
                                                    Navigator.pop(ctx, true),
                                                child: const Text('Delete'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (ok != true || !context.mounted) {
                                          return;
                                        }
                                        final err = await ref
                                            .read(stage3MasterProvider.notifier)
                                            .deleteMaster('part', pid);
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              err ?? 'Deleted ${p['part_number']}.',
                                            ),
                                            backgroundColor: err != null
                                                ? AppColors.red
                                                : AppColors.green,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                )),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text('Showing ${slice.length} of ${filtered.length} (Page ${safePage + 1}/$pages)',
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                        IconButton(
                          onPressed: safePage > 0 ? () => setState(() => _page = safePage - 1) : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        IconButton(
                          onPressed: safePage + 1 < pages ? () => setState(() => _page = safePage + 1) : null,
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

  Future<void> _openAddPartDialog(
    BuildContext context,
    Stage3MasterState m,
  ) async {
    final pn = TextEditingController();
    final name = TextEditingController();
    final drg = TextEditingController();
    final rev = TextEditingController(text: 'R01');
    String? custId = m.customers.firstOrNull?['id'] as String?;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final latest = ref.read(stage3MasterProvider);
          return AlertDialog(
            title: const Text('Add New Part'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SearchableDropdownField<String>(
                    label: 'Customer Name *',
                    value: custId,
                    items: latest.customers
                        .map((c) => SearchableDropdownItem<String>(
                              value: c['id'] as String,
                              label: (c['name'] ?? '').toString(),
                              subtitle: (c['code'] ?? '').toString(),
                            ))
                        .toList(),
                    onChanged: (v) => setD(() => custId = v),
                    addNewLabel: '+ Add Customer',
                    onAddNew: () => _quickAddCustomer(ctx, ref),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: pn, decoration: const InputDecoration(labelText: 'Part Number *')),
                  const SizedBox(height: 10),
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Part Name *')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: drg, decoration: const InputDecoration(labelText: 'Drawing No'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: rev, decoration: const InputDecoration(labelText: 'Revision'))),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: custId == null
                    ? null
                    : () async {
                        final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('part', {
                          'customer_id': custId,
                          'part_number': pn.text.trim(),
                          'part_name': name.text.trim(),
                          'drawing_number': drg.text.trim(),
                          'current_revision': rev.text.trim().isEmpty ? 'R01' : rev.text.trim(),
                          'is_active': true,
                        });
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(err ?? 'Part added.')),
                          );
                        }
                      },
                child: const Text('Save Part'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _copyPart(BuildContext context, Map<String, dynamic> src) {
    final newPn = TextEditingController(text: '${src['part_number']}-COPY');
    final newName = TextEditingController(text: '${src['part_name']} (Copy)');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Copy Similar Part'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const InfoNoticeBar(
              message: 'Creates an inactive draft copy. Review drawing, rates & FPI before activating.',
              color: Color(0xFFB45309),
              backgroundColor: AppColors.orangeSoft,
            ),
            const SizedBox(height: 10),
            TextField(controller: newPn, decoration: const InputDecoration(labelText: 'New Part Number *')),
            const SizedBox(height: 8),
            TextField(controller: newName, decoration: const InputDecoration(labelText: 'New Part Name *')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('part', {
                'customer_id': src['customer_id'],
                'part_number': newPn.text.trim(),
                'part_name': newName.text.trim(),
                'current_revision': 'R01',
                'is_active': false,
              });
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(err ?? 'Draft copy created.')),
                );
              }
            },
            child: const Text('Create Copy'),
          ),
        ],
      ),
    );
  }
}

Future<void> _quickAddCustomer(BuildContext context, WidgetRef ref) async {
  final nameCtrl = TextEditingController();
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Add New Customer'),
      content: TextField(
        controller: nameCtrl,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Customer Name *'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) return;
            final code =
                'CUST-${name.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '').padRight(4, 'X').substring(0, 4)}-${DateTime.now().millisecondsSinceEpoch % 1000}';
            await ref.read(stage3MasterProvider.notifier).upsertMaster('customer', {
              'code': code,
              'name': name,
              'is_active': true,
            });
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('Add'),
        ),
      ],
    ),
  );
}

/// Simplified 3-Tab Part Detail Screen
class PartDetailScreen extends ConsumerStatefulWidget {
  const PartDetailScreen({super.key, required this.partId});
  final String partId;

  @override
  ConsumerState<PartDetailScreen> createState() => _PartDetailScreenState();
}

class _PartDetailScreenState extends ConsumerState<PartDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  late TextEditingController _nameCtrl;
  late TextEditingController _drgCtrl;
  late TextEditingController _revCtrl;
  late TextEditingController _matCtrl;
  late TextEditingController _thkCtrl;
  late TextEditingController _wtCtrl;
  late TextEditingController _remCtrl;
  String? _loadedId;
  String? _custId;
  bool _isActive = true;
  String? _selectedPoId;
  String? _previewDocId;
  String? _previewSignedUrl;
  String? _previewError;
  bool _previewLoading = false;

  Future<void> _ensureInlinePreview(Map<String, dynamic> doc) async {
    final docId = doc['id']?.toString();
    if (docId == null || docId == _previewDocId) return;
    _previewDocId = docId;
    if (AppConfig.isDemo) {
      if (mounted) {
        setState(() {
          _previewSignedUrl = null;
          _previewError = null;
          _previewLoading = false;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _previewLoading = true;
        _previewError = null;
        _previewSignedUrl = null;
      });
    }
    final res = await ref
        .read(stage3MasterProvider.notifier)
        .createSignedDocumentUrlDetailed(
          bucket: (doc['storage_bucket'] ?? 'engineering-drawings').toString(),
          storagePath: (doc['storage_path'] ?? '').toString(),
        );
    if (!mounted || _previewDocId != docId) return;
    setState(() {
      _previewSignedUrl = res.url;
      _previewError = res.error;
      _previewLoading = false;
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    if (_loadedId != null) {
      _nameCtrl.dispose();
      _drgCtrl.dispose();
      _revCtrl.dispose();
      _matCtrl.dispose();
      _thkCtrl.dispose();
      _wtCtrl.dispose();
      _remCtrl.dispose();
    }
    super.dispose();
  }

  void _sync(Map<String, dynamic> p) {
    if (_loadedId == p['id']) return;
    _loadedId = p['id'] as String;
    _custId = p['customer_id'] as String?;
    _nameCtrl = TextEditingController(text: (p['part_name'] ?? '').toString());
    _drgCtrl = TextEditingController(text: (p['drawing_number'] ?? '').toString());
    _revCtrl = TextEditingController(text: (p['current_revision'] ?? 'R01').toString());
    _matCtrl = TextEditingController(text: (p['material_grade'] ?? '').toString());
    _thkCtrl = TextEditingController(text: (p['thickness_mm'] ?? '').toString());
    _wtCtrl = TextEditingController(text: (p['part_weight_kg'] ?? '').toString());
    _remCtrl = TextEditingController(text: (p['remarks'] ?? '').toString());
    _isActive = p['is_active'] != false;
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(stage3MasterProvider);
    final part = m.parts.where((p) => p['id'] == widget.partId).firstOrNull;
    if (part == null) {
      return ManagementScaffold(
        pageTitle: 'Part Not Found',
        activeRoute: '/management/masters',
        body: Center(
          child: FilledButton(
            onPressed: () => context.go('/management/masters/parts'),
            child: const Text('Back to Part Master'),
          ),
        ),
      );
    }
    _sync(part);

    final partOps = m.partOperations
        .where((po) => po['part_id'] == widget.partId)
        .toList()
      ..sort((a, b) =>
          ((a['sequence_no'] as num?) ?? 0).compareTo((b['sequence_no'] as num?) ?? 0));
    if (_selectedPoId == null && partOps.isNotEmpty) {
      _selectedPoId = partOps.first['id'] as String;
    }
    final partDocs = m.engineeringDocuments
        .where((d) => d['part_id'] == widget.partId || d['id'] == part['drawing_doc_id'])
        .toList();

    return ManagementScaffold(
      pageTitle: '${part['part_number']} — ${part['part_name']}',
      activeRoute: '/management/masters',
      body: Column(
        children: [
          Container(
            color: AppColors.card,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/management/masters/parts'),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('Back to Part Master'),
                ),
                TabBar(
                  controller: _tabs,
                  labelColor: AppColors.navy,
                  indicatorColor: AppColors.navy,
                  tabs: const [
                    Tab(text: '1. Part Details'),
                    Tab(text: '2. Processes & Piece Rates'),
                    Tab(text: '3. First Piece Inspection'),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                // TAB 1: Part Details
                SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SearchableDropdownField<String>(
                            label: 'Customer Name *',
                            value: _custId,
                            items: m.customers
                                .map((c) => SearchableDropdownItem<String>(
                                      value: c['id'] as String,
                                      label: (c['name'] ?? '').toString(),
                                      subtitle: (c['code'] ?? '').toString(),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(() => _custId = v),
                            addNewLabel: '+ Add Customer',
                            onAddNew: () => _quickAddCustomer(context, ref),
                          ),
                          const SizedBox(height: 12),
                          TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Part Name *')),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: _drgCtrl, decoration: const InputDecoration(labelText: 'Drawing Number'))),
                              const SizedBox(width: 12),
                              Expanded(child: TextField(controller: _revCtrl, decoration: const InputDecoration(labelText: 'Drawing Revision'))),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: _matCtrl, decoration: const InputDecoration(labelText: 'Material Grade'))),
                              const SizedBox(width: 12),
                              Expanded(child: TextField(controller: _thkCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Thickness (mm)'))),
                              const SizedBox(width: 12),
                              Expanded(child: TextField(controller: _wtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Part Weight (kg)'))),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(controller: _remCtrl, decoration: const InputDecoration(labelText: 'Remarks')),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Active Status'),
                            value: _isActive,
                            onChanged: (v) => setState(() => _isActive = v),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('Save Part Details'),
                                onPressed: () async {
                                  final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('part', {
                                    'id': part['id'],
                                    'customer_id': _custId,
                                    'part_number': part['part_number'],
                                    'part_name': _nameCtrl.text.trim(),
                                    'drawing_number': _drgCtrl.text.trim(),
                                    'current_revision': _revCtrl.text.trim(),
                                    'remarks': _remCtrl.text.trim(),
                                    'is_active': _isActive,
                                  });
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(err ?? 'Saved.')),
                                    );
                                  }
                                },
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.upload_outlined),
                                label: const Text('Upload Engineering Drawing (PNG/JPG/WebP/PDF)'),
                                onPressed: () => _uploadDrawing(context, part),
                              ),
                            ],
                          ),
                          if (partDocs.isNotEmpty) ...[
                            const Divider(height: 24),
                            Builder(builder: (context) {
                              final primaryDoc = partDocs.firstWhere(
                                (d) => d['id'] == part['drawing_doc_id'],
                                orElse: () => partDocs.first,
                              );
                              final isPdf = (primaryDoc['mime_type'] ?? '')
                                      .toString()
                                      .toLowerCase()
                                      .contains('pdf') ||
                                  (primaryDoc['original_filename'] ?? '')
                                      .toString()
                                      .toLowerCase()
                                      .endsWith('.pdf');
                              if (!AppConfig.isDemo &&
                                  _previewDocId != primaryDoc['id']?.toString()) {
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => _ensureInlinePreview(primaryDoc),
                                );
                              }
                              return Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppColors.border),
                                  color: const Color(0xFFF8FAFC),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 8),
                                      color: AppColors.navy,
                                      child: Row(
                                        children: [
                                          Icon(
                                            isPdf
                                                ? Icons.picture_as_pdf_outlined
                                                : Icons.image_outlined,
                                            color: Colors.white,
                                            size: 16,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Drawing Preview — ${primaryDoc['drawing_number'] ?? primaryDoc['title']} (${primaryDoc['revision_code'] ?? 'R01'})',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 12.5,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (_previewSignedUrl != null)
                                            TextButton.icon(
                                              style: TextButton.styleFrom(
                                                  foregroundColor: Colors.white),
                                              onPressed: () => openExternalUrl(
                                                  _previewSignedUrl!),
                                              icon: const Icon(
                                                  Icons.open_in_new,
                                                  size: 14),
                                              label: const Text('New Tab',
                                                  style: TextStyle(
                                                      fontSize: 11.5)),
                                            ),
                                          TextButton.icon(
                                            style: TextButton.styleFrom(
                                                foregroundColor: Colors.white),
                                            onPressed: () => context.go(
                                                '/management/masters/drawings/view/${primaryDoc['id']}'),
                                            icon: const Icon(Icons.fullscreen,
                                                size: 16),
                                            label: const Text('Full Screen',
                                                style:
                                                    TextStyle(fontSize: 11.5)),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(
                                      height: 300,
                                      child: _previewLoading
                                          ? const Center(
                                              child:
                                                  CircularProgressIndicator())
                                          : _previewError != null
                                              ? Center(
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.all(
                                                            16),
                                                    child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        const Icon(
                                                          Icons
                                                              .broken_image_outlined,
                                                          color: AppColors.red,
                                                          size: 32,
                                                        ),
                                                        const SizedBox(
                                                            height: 8),
                                                        Text(
                                                          _previewError!,
                                                          textAlign:
                                                              TextAlign.center,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 12.5,
                                                            color:
                                                                AppColors.red,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                            height: 8),
                                                        OutlinedButton.icon(
                                                          onPressed: () {
                                                            _previewDocId =
                                                                null;
                                                            _ensureInlinePreview(
                                                                primaryDoc);
                                                          },
                                                          icon: const Icon(
                                                              Icons.refresh,
                                                              size: 16),
                                                          label: const Text(
                                                              'Retry'),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                )
                                              : _previewSignedUrl == null
                                                  ? const Center(
                                                      child: Text(
                                                        'Preview available in live mode after uploading a real drawing file.',
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          color: AppColors
                                                              .textSecondary,
                                                        ),
                                                      ),
                                                    )
                                                  : isPdf
                                                      ? InlinePdfViewer(
                                                          key: ValueKey(
                                                              _previewSignedUrl),
                                                          url:
                                                              _previewSignedUrl!,
                                                          title: (primaryDoc[
                                                                      'title'] ??
                                                                  'Drawing')
                                                              .toString(),
                                                        )
                                                      : Container(
                                                          color: Colors.white,
                                                          child: InteractiveViewer(
                                                            minScale: 0.8,
                                                            maxScale: 4.0,
                                                            child: Center(
                                                              child:
                                                                  Image.network(
                                                                _previewSignedUrl!,
                                                                fit: BoxFit
                                                                    .contain,
                                                                errorBuilder: (_,
                                                                        _, _) =>
                                                                    const Center(
                                                                  child: Text(
                                                                    'Unable to display drawing image.',
                                                                    style: TextStyle(
                                                                        color: AppColors
                                                                            .red),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                            for (final d in partDocs)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  (d['mime_type'] ?? '')
                                          .toString()
                                          .toLowerCase()
                                          .contains('pdf')
                                      ? Icons.picture_as_pdf_outlined
                                      : Icons.architecture,
                                  color: AppColors.navy,
                                ),
                                title: Text('${d['drawing_number'] ?? d['title']} (${d['revision_code']})'),
                                subtitle: Text((d['original_filename'] ?? d['storage_path']).toString()),
                                trailing: OutlinedButton(
                                  onPressed: () => context.go('/management/masters/drawings/view/${d['id']}'),
                                  child: const Text('Open Drawing'),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                // TAB 2: Processes & Piece Rates
                SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: () => _openAddProcessDialog(context, m, part),
                          icon: const Icon(Icons.add),
                          label: const Text('ADD OPERATION'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('Seq')),
                              DataColumn(label: Text('Business Unit')),
                              DataColumn(label: Text('Operation / Process')),
                              DataColumn(label: Text('Eligible Machines')),
                              DataColumn(label: Text('Piece Rate / Nos')),
                              DataColumn(label: Text('Status')),
                            ],
                            rows: partOps.map((po) {
                              final rate = m.latestRateForPartOp(po['id'] as String);
                              final machIds = m.partOperationMachines
                                  .where((pm) => pm['part_operation_id'] == po['id'])
                                  .map((pm) => m.machineNumberById(pm['machine_id'] as String?))
                                  .toList();
                              return DataRow(cells: [
                                DataCell(Text('${po['sequence_no']}')),
                                DataCell(Text(m.buNameById(po['business_unit_id'] as String?))),
                                DataCell(Text(m.operationNameById(po['operation_id'] as String?))),
                                DataCell(Text(machIds.isEmpty ? 'All eligible' : machIds.join(', '))),
                                DataCell(Text(
                                  rate == null ? 'Not Set' : '₹${rate['rate_per_piece']}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: rate == null ? AppColors.red : AppColors.green,
                                  ),
                                )),
                                DataCell(Text(po['is_active'] != false ? 'Active' : 'Inactive')),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // TAB 3: Simple First Piece Inspection Table
                SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (partOps.isEmpty)
                        const InfoNoticeBar(
                          message: 'Add an operation in Tab 2 first to configure FPI dimensions.',
                          color: Color(0xFFB45309),
                          backgroundColor: AppColors.orangeSoft,
                        )
                      else ...[
                        Row(
                          children: [
                            Expanded(
                              child: SearchableDropdownField<String>(
                                label: 'Operation',
                                allowClear: false,
                                value: _selectedPoId,
                                items: partOps
                                    .map((po) => SearchableDropdownItem<String>(
                                          value: po['id'] as String,
                                          label: m.operationNameById(po['operation_id'] as String?),
                                          subtitle: m.buNameById(po['business_unit_id'] as String?),
                                        ))
                                    .toList(),
                                onChanged: (v) => setState(() => _selectedPoId = v),
                              ),
                            ),
                            const SizedBox(width: 12),
                            FilledButton.icon(
                              onPressed: _selectedPoId == null
                                  ? null
                                  : () => _openAddSimpleDimensionDialog(context, m, part, _selectedPoId!),
                              icon: const Icon(Icons.add),
                              label: const Text('Add Dimension'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Builder(builder: (context) {
                          final tmpl = m.inspectionTemplates
                              .where((t) => t['part_operation_id'] == _selectedPoId)
                              .firstOrNull;
                          final rev = tmpl != null
                              ? m.inspectionTemplateRevisions
                                  .where((r) => r['template_id'] == tmpl['id'])
                                  .firstOrNull
                              : null;
                          final params = rev != null
                              ? m.inspectionParameters
                                  .where((pm) => pm['template_revision_id'] == rev['id'])
                                  .toList()
                              : const <Map<String, dynamic>>[];
                          return Card(
                            child: params.isEmpty
                                ? const Padding(
                                    padding: EdgeInsets.all(20),
                                    child: Text('No dimensions added yet. Click "Add Dimension" above.'),
                                  )
                                : SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: DataTable(
                                      columns: const [
                                        DataColumn(label: Text('Sr No.')),
                                        DataColumn(label: Text('Dimension Name')),
                                        DataColumn(label: Text('Minimum')),
                                        DataColumn(label: Text('Maximum')),
                                        DataColumn(label: Text('Unit')),
                                        DataColumn(label: Text('Type')),
                                      ],
                                      rows: params.map((pm) {
                                        final isVis = (pm['observation_type'] ?? 'numeric') != 'numeric';
                                        return DataRow(cells: [
                                          DataCell(Text((pm['param_no'] ?? '').toString())),
                                          DataCell(Text((pm['param_name'] ?? '').toString(),
                                              style: const TextStyle(fontWeight: FontWeight.w600))),
                                          DataCell(Text(isVis ? '—' : '${pm['min_limit'] ?? '—'}')),
                                          DataCell(Text(isVis ? '—' : '${pm['max_limit'] ?? '—'}')),
                                          DataCell(Text((pm['unit'] ?? 'mm').toString())),
                                          DataCell(Text(isVis ? 'Visual OK/NG' : 'Numerical')),
                                        ]);
                                      }).toList(),
                                    ),
                                  ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openAddProcessDialog(
    BuildContext context,
    Stage3MasterState m,
    Map<String, dynamic> part,
  ) {
    if (m.operations.isEmpty) return;
    String? opId = m.operations.first['id'] as String;
    final seqCtrl = TextEditingController(text: '10');
    final rateCtrl = TextEditingController();
    final selMach = <String>{};
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final op = m.operations.firstWhere((o) => o['id'] == opId);
          return AlertDialog(
            title: const Text('Add Operation & Piece Rate'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SearchableDropdownField<String>(
                      label: 'Operation / Process *',
                      allowClear: false,
                      value: opId,
                      items: m.operations
                          .map((o) => SearchableDropdownItem<String>(
                                value: o['id'] as String,
                                label: (o['operation_name'] ?? '').toString(),
                                subtitle: m.buNameById(o['business_unit_id'] as String?),
                              ))
                          .toList(),
                      onChanged: (v) => setD(() => opId = v ?? opId),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: seqCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Sequence'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: rateCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Piece Rate / Nos (INR)'))),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text('Eligible Machines (leave empty for all eligible):', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    Wrap(
                      spacing: 6,
                      children: m.machines.where((mc) => mc['business_unit_id'] == op['business_unit_id']).map((mc) {
                        final id = mc['id'] as String;
                        return FilterChip(
                          label: Text((mc['machine_number'] ?? '').toString()),
                          selected: selMach.contains(id),
                          onSelected: (sel) => setD(() {
                            if (sel) {
                              selMach.add(id);
                            } else {
                              selMach.remove(id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final err = await ref.read(stage3MasterProvider.notifier).upsertMaster('part_operation', {
                    'part_id': part['id'],
                    'business_unit_id': op['business_unit_id'],
                    'operation_id': opId,
                    'sequence_no': int.tryParse(seqCtrl.text.trim()) ?? 10,
                    'machine_ids': selMach.toList(),
                  });
                  if (err == null && rateCtrl.text.trim().isNotEmpty) {
                    final fresh = ref.read(stage3MasterProvider);
                    final po = fresh.partOperations
                        .where((p) => p['part_id'] == part['id'] && p['operation_id'] == opId)
                        .firstOrNull;
                    if (po != null) {
                      await ref.read(stage3MasterProvider.notifier).upsertMaster('piece_rate', {
                        'part_operation_id': po['id'],
                        'rate_per_piece': rateCtrl.text.trim(),
                        'reason': 'Configured in Part Master',
                      });
                    }
                  }
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(err ?? 'Operation & rate saved.')),
                    );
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

  void _openAddSimpleDimensionDialog(
    BuildContext context,
    Stage3MasterState m,
    Map<String, dynamic> part,
    String poId,
  ) {
    final dimCtrl = TextEditingController();
    final minCtrl = TextEditingController();
    final maxCtrl = TextEditingController();
    var unit = 'mm';
    var obsType = 'numeric';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Add Inspection Dimension'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: dimCtrl, autofocus: true, decoration: const InputDecoration(labelText: 'Dimension Name * (e.g. Bore Diameter)')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: obsType,
                  decoration: const InputDecoration(labelText: 'Inspection Type'),
                  items: const [
                    DropdownMenuItem(value: 'numeric', child: Text('Numerical')),
                    DropdownMenuItem(value: 'ok_ng', child: Text('Visual OK/NG')),
                  ],
                  onChanged: (v) => setD(() {
                    obsType = v ?? 'numeric';
                    unit = obsType == 'numeric' ? 'mm' : 'Visual';
                  }),
                ),
                if (obsType == 'numeric') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: minCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Minimum'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: maxCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Maximum'))),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 80,
                        child: DropdownButtonFormField<String>(
                          initialValue: unit,
                          items: const ['mm', 'cm', 'deg', 'Ra', 'HRC']
                              .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                              .toList(),
                          onChanged: (v) => setD(() => unit = v ?? 'mm'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final existingTmpl = m.inspectionTemplates
                    .where((t) => t['part_operation_id'] == poId)
                    .firstOrNull;
                final existingRev = existingTmpl != null
                    ? m.inspectionTemplateRevisions
                        .where((r) => r['template_id'] == existingTmpl['id'])
                        .firstOrNull
                    : null;
                final existingParams = existingRev != null
                    ? m.inspectionParameters
                        .where((p) => p['template_revision_id'] == existingRev['id'])
                        .map((p) => Map<String, dynamic>.from(p))
                        .toList()
                    : <Map<String, dynamic>>[];

                final mn = double.tryParse(minCtrl.text.trim());
                final mx = double.tryParse(maxCtrl.text.trim());
                final nom = (mn != null && mx != null) ? (mn + mx) / 2.0 : null;
                final nextSr = existingParams.length + 1;

                final nextParams = [
                  ...existingParams.map((p) => {
                        'sequence_no': p['sequence_no'] ?? 10,
                        'param_no': p['param_no'],
                        'param_name': p['param_name'],
                        'observation_type': p['observation_type'] ?? 'numeric',
                        'tolerance_mode': p['tolerance_mode'] ?? 'direct_limits',
                        'nominal_value': p['nominal_value']?.toString(),
                        'lower_tolerance': p['lower_tolerance']?.toString(),
                        'upper_tolerance': p['upper_tolerance']?.toString(),
                        'min_limit': p['min_limit']?.toString(),
                        'max_limit': p['max_limit']?.toString(),
                        'unit': p['unit'] ?? 'mm',
                        'decimal_precision': p['decimal_precision'] ?? 2,
                        'is_ctq': false,
                        'is_mandatory': true,
                      }),
                  {
                    'sequence_no': nextSr * 10,
                    'param_no': nextSr.toString().padLeft(2, '0'),
                    'param_name': dimCtrl.text.trim(),
                    'observation_type': obsType,
                    'tolerance_mode': obsType == 'numeric' ? 'direct_limits' : 'attribute',
                    'nominal_value': nom?.toStringAsFixed(4),
                    'lower_tolerance': (nom != null && mn != null) ? (mn - nom).toStringAsFixed(4) : null,
                    'upper_tolerance': (nom != null && mx != null) ? (mx - nom).toStringAsFixed(4) : null,
                    'min_limit': mn?.toStringAsFixed(4),
                    'max_limit': mx?.toStringAsFixed(4),
                    'unit': unit,
                    'decimal_precision': 2,
                    'is_ctq': false,
                    'is_mandatory': true,
                  },
                ];

                final err = await ref.read(stage3MasterProvider.notifier).upsertFpiTemplate({
                  'template_code': existingTmpl?['template_code'] ?? 'FPI-${part['part_number']}-${poId.substring(0, 4)}',
                  'part_operation_id': poId,
                  'title': existingTmpl?['title'] ?? '${part['part_number']} FPI',
                  'drawing_revision': part['current_revision'] ?? 'R01',
                  'status': 'published',
                  'parameters': nextParams,
                });
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(err ?? 'Dimension added.')),
                  );
                }
              },
              child: const Text('Save Dimension'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadDrawing(
    BuildContext context,
    Map<String, dynamic> part,
  ) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'pdf'],
    );
    if (files.isEmpty) return;
    final f = files.first;
    final bytes = await f.readAsBytes();
    final check = DrawingFileValidator.validate(bytes, f.name);
    if (check.error != null || check.file == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(check.error ?? 'Unsupported file format.'),
            backgroundColor: AppColors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      }
      return;
    }
    final mime = check.file!.mimeType;
    final out = await ref.read(stage3MasterProvider.notifier).uploadEngineeringDocument(
      bucket: 'engineering-drawings',
      storagePath: '${part['part_number']}/${DateTime.now().millisecondsSinceEpoch}_${f.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')}',
      bytes: bytes,
      mimeType: mime,
      metadata: {
        'doc_type': 'drawing',
        'title': '${part['part_number']} ${part['current_revision'] ?? 'R01'}',
        'revision_code': part['current_revision'] ?? 'R01',
        'customer_id': part['customer_id'],
        'part_id': part['id'],
        'drawing_number': part['drawing_number'] ?? part['part_number'],
        'original_filename': f.name,
        'set_as_part_primary': true,
      },
    );
    if (out.error == null && out.doc != null && mounted) {
      _previewDocId = null;
      await _ensureInlinePreview(out.doc!);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(out.error ?? 'Drawing uploaded successfully.'),
          backgroundColor: out.error != null ? AppColors.red : AppColors.green,
        ),
      );
    }
  }
}
