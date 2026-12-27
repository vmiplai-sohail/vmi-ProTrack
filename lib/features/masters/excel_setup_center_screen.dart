/// Stage 3.1 — Simplified MASTER EXCEL SETUP Screen.
///
/// Five main actions:
///   1. Download Blank Excel (`VMIPL_ProTrack_Master.xlsx` — 5 visible sheets!)
///   2. Download Sample Excel (`VMIPL_ProTrack_Master_Sample.xlsx`)
///   3. Export Existing Data (complete round-trip export incl. FPI!)
///   4. Upload Excel (auto-detects 5-sheet simplified OR legacy 27-sheet workbook)
///   5. Upload Drawing ZIP (safe path/size/decompression checks)
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../management/management_shell.dart';
import 'file_download.dart';
import 'master_data_service.dart';
import 'simple_workbook_spec.dart';
import 'workbook_spec.dart';
import 'xlsx_engine.dart';

class ExcelSetupCenterScreen extends ConsumerStatefulWidget {
  const ExcelSetupCenterScreen({super.key});

  @override
  ConsumerState<ExcelSetupCenterScreen> createState() =>
      _ExcelSetupCenterScreenState();
}

class _ExcelSetupCenterScreenState
    extends ConsumerState<ExcelSetupCenterScreen> {
  String? _fileName;
  SimpleValidationResult? _simpleResult;
  bool _saving = false;
  Map<String, dynamic>? _commitResult;
  String? _error;

  List<({String name, String status, String detail, int sizeBytes, Uint8List bytes})>
      _zipItems = const [];
  bool _uploadingZip = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(stage3MasterProvider.notifier).loadAll();
    });
  }

  Future<void> _downloadBlank() async {
    final bytes = SimpleWorkbookSpec.buildBlankWorkbook();
    await downloadBytesFile(
      filename: 'VMIPL_ProTrack_Master.xlsx',
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    _toast('Downloaded VMIPL_ProTrack_Master.xlsx (5 simple sheets).');
  }

  Future<void> _downloadSample() async {
    final bytes = SimpleWorkbookSpec.buildSampleWorkbook();
    await downloadBytesFile(
      filename: 'VMIPL_ProTrack_Master_Sample.xlsx',
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    _toast('Downloaded VMIPL_ProTrack_Master_Sample.xlsx.');
  }

  Future<void> _exportExisting() async {
    final s = ref.read(stage3MasterProvider);
    final bytes = SimpleWorkbookSpec.buildExportFromState(s);
    await downloadBytesFile(
      filename: 'VMIPL_ProTrack_Current_Data.xlsx',
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    _toast(
      'Exported ${s.employees.length} employees, ${s.machines.length} machines, ${s.parts.length} parts & ${s.inspectionParameters.length} FPI dimensions.',
    );
  }

  Future<void> _exportAdvancedBackup() async {
    final s = ref.read(stage3MasterProvider);
    final bytes = MasterWorkbookSpec.buildExportFromState(s);
    await downloadBytesFile(
      filename: 'VMIPL_ProTrack_Advanced_Backup.xlsx',
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    _toast('Downloaded full 27-sheet administrative backup workbook.');
  }

  Future<void> _uploadExcel() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (picked.isEmpty) return;
    final f = picked.first;
    final bytes = await f.readAsBytes();
    try {
      final parsed = XlsxEngine.parseXlsx(bytes);
      final existing = ref.read(stage3MasterProvider);
      final res = SimpleWorkbookSpec.validate(
        workbook: parsed,
        existing: existing,
        filename: f.name,
      );
      setState(() {
        _fileName = f.name;
        _simpleResult = res;
        _commitResult = null;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = 'Could not read Excel file: $e');
    }
  }

  Future<void> _downloadErrors() async {
    final res = _simpleResult;
    if (res == null || res.issues.isEmpty) return;
    final bytes = SimpleWorkbookSpec.buildErrorExcel(res.issues);
    await downloadBytesFile(
      filename: 'VMIPL_Excel_Errors.xlsx',
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    _toast('Downloaded VMIPL_Excel_Errors.xlsx.');
  }

  Future<void> _confirmAndSave() async {
    final res = _simpleResult;
    if (res == null || !res.canCommit) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final out = await ref
        .read(stage3MasterProvider.notifier)
        .commitSimpleWorkbook(res.payload);
    setState(() {
      _saving = false;
      if (out.error != null) {
        _error = out.error;
      } else {
        _commitResult = out.result;
      }
    });
    if (out.error == null) {
      _toast('Saved permanently to database!');
    }
  }

  Future<void> _uploadZip() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (picked.isEmpty) return;
    final zipBytes = await picked.first.readAsBytes();
    if (zipBytes.length > 100 * 1024 * 1024) {
      _toast('ZIP exceeds 100 MB limit.', isError: true);
      return;
    }
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final master = ref.read(stage3MasterProvider);
    final list = <({String name, String status, String detail, int sizeBytes, Uint8List bytes})>[];
    var totalUncompressed = 0;

    for (final f in archive.files) {
      if (!f.isFile) continue;
      final clean = f.name.replaceAll('\\', '/');
      if (clean.contains('..') || clean.startsWith('/')) {
        list.add((name: f.name, status: 'BLOCKED', detail: 'Unsafe path', sizeBytes: 0, bytes: Uint8List(0)));
        continue;
      }
      final base = clean.split('/').last;
      final ext = base.split('.').last.toLowerCase();
      if (!['png', 'jpg', 'jpeg', 'webp', 'pdf'].contains(ext)) {
        list.add((name: base, status: 'UNSUPPORTED', detail: 'Allowed: PNG/JPG/JPEG/WebP/PDF', sizeBytes: 0, bytes: Uint8List(0)));
        continue;
      }
      final data = Uint8List.fromList(f.content as List<int>);
      totalUncompressed += data.length;
      if (totalUncompressed > 250 * 1024 * 1024 || data.length > 25 * 1024 * 1024) {
        list.add((name: base, status: 'BLOCKED', detail: 'File size limit exceeded', sizeBytes: data.length, bytes: Uint8List(0)));
        break;
      }
      final matchPart = master.parts
          .where((p) => base.toUpperCase().startsWith((p['part_number'] ?? '').toString().toUpperCase()))
          .firstOrNull;
      list.add((
        name: base,
        status: matchPart != null ? 'MATCHED' : 'UNMATCHED',
        detail: matchPart != null
            ? 'Linked to ${matchPart['part_number']}'
            : 'No matching part number found',
        sizeBytes: data.length,
        bytes: data,
      ));
    }
    setState(() => _zipItems = list);
  }

  Future<void> _saveMatchedZip() async {
    final matched = _zipItems.where((i) => i.status == 'MATCHED').toList();
    if (matched.isEmpty) return;
    setState(() => _uploadingZip = true);
    var saved = 0;
    final master = ref.read(stage3MasterProvider);
    for (final z in matched) {
      final ext = z.name.split('.').last.toLowerCase();
      final mime = switch (ext) {
        'pdf' => 'application/pdf',
        'jpg' || 'jpeg' => 'image/jpeg',
        'webp' => 'image/webp',
        _ => 'image/png',
      };
      final part = master.parts
          .where((p) => z.name.toUpperCase().startsWith((p['part_number'] ?? '').toString().toUpperCase()))
          .firstOrNull;
      final res = await ref.read(stage3MasterProvider.notifier).uploadEngineeringDocument(
        bucket: 'engineering-drawings',
        storagePath: 'bulk/${DateTime.now().millisecondsSinceEpoch}_${z.name}',
        bytes: z.bytes,
        mimeType: mime,
        metadata: {
          'doc_type': 'drawing',
          'title': z.name,
          'revision_code': part?['current_revision'] ?? 'R01',
          'part_id': part?['id'],
          'customer_id': part?['customer_id'],
          'drawing_number': part?['drawing_number'] ?? part?['part_number'],
          'original_filename': z.name,
          'set_as_part_primary': true,
        },
      );
      if (res.error == null) saved++;
    }
    setState(() => _uploadingZip = false);
    _toast('Uploaded $saved of ${matched.length} drawing(s).');
  }

  void _toast(String text, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? AppColors.red : AppColors.navy,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final res = _simpleResult;

    return ManagementScaffold(
      pageTitle: 'Master Excel Setup',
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
                label: const Text('Back to Master Data'),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Simple 5-Sheet Plant Configuration Workbook',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Sheets: 01_Employees • 02_Machines • 03_Parts • 04_Operations_Rates • 05_FPI (up to 5,000 rows, leading zeros preserved, zero passwords/PINs).',
                      style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        FilledButton.icon(
                          onPressed: _downloadBlank,
                          icon: const Icon(Icons.download),
                          label: const Text('Download Blank Excel'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _downloadSample,
                          icon: const Icon(Icons.description_outlined),
                          label: const Text('Download Sample Excel'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _exportExisting,
                          icon: const Icon(Icons.ios_share),
                          label: const Text('Export Existing Data'),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: AppColors.blue),
                          onPressed: _uploadExcel,
                          icon: const Icon(Icons.upload_file),
                          label: const Text('Upload Excel'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _uploadZip,
                          icon: const Icon(Icons.folder_zip_outlined),
                          label: const Text('Upload Drawing ZIP'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            if (_error != null) ...[
              const SizedBox(height: 12),
              InfoNoticeBar(
                message: _error!,
                color: AppColors.red,
                backgroundColor: AppColors.redSoft,
                icon: Icons.error_outline,
              ),
            ],

            if (_commitResult != null) ...[
              const SizedBox(height: 12),
              InfoNoticeBar(
                message:
                    'Saved Successfully! Batch ${_commitResult!['batch_code']} • Inserted: ${_commitResult!['inserted']} • Updated: ${_commitResult!['updated']} • Skipped: ${_commitResult!['skipped']}',
                color: AppColors.green,
                backgroundColor: AppColors.greenSoft,
                icon: Icons.check_circle_outline,
              ),
            ],

            if (res != null) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Validation Summary — ${_fileName ?? ''} (${res.totalRows} rows)',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.green,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 14,
                              ),
                            ),
                            onPressed: (!res.canCommit || _saving)
                                ? null
                                : _confirmAndSave,
                            icon: _saving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.check_circle_outline),
                            label: Text(_saving ? 'Saving...' : 'CONFIRM & SAVE'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          Chip(label: Text('New Employees: ${res.newEmployees}')),
                          Chip(label: Text('New Machines: ${res.newMachines}')),
                          Chip(label: Text('New Customers: ${res.newCustomers}')),
                          Chip(label: Text('New Parts: ${res.newParts}')),
                          Chip(label: Text('New Operations: ${res.newOperations}')),
                          Chip(label: Text('New Rates: ${res.newRates}')),
                          Chip(label: Text('New FPI Dimensions: ${res.newFpiParams}')),
                          Chip(label: Text('Updates: ${res.updates}')),
                          Chip(
                            backgroundColor: res.errorCount > 0 ? AppColors.redSoft : AppColors.greenSoft,
                            label: Text(
                              'Errors: ${res.errorCount}',
                              style: TextStyle(
                                color: res.errorCount > 0 ? AppColors.red : AppColors.green,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (res.issues.isNotEmpty) ...[
                        const Divider(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: Text('Found ${res.issues.length} issue(s)',
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.red)),
                            ),
                            OutlinedButton.icon(
                              onPressed: _downloadErrors,
                              icon: const Icon(Icons.download_outlined, size: 18),
                              label: const Text('Download Error Excel'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final iss in res.issues.take(25))
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.error_outline, color: AppColors.red),
                            title: Text('${iss.sheet} • Row ${iss.row} • ${iss.column} ("${iss.value}")'),
                            subtitle: Text('${iss.problem} Fix: ${iss.suggestion}'),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],

            if (_zipItems.isNotEmpty) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Drawing ZIP Preview (${_zipItems.length} file(s))',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: _uploadingZip ? null : _saveMatchedZip,
                            icon: const Icon(Icons.cloud_upload_outlined),
                            label: Text(_uploadingZip ? 'Uploading...' : 'Upload Matched'),
                          ),
                        ],
                      ),
                      for (final z in _zipItems)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            z.status == 'MATCHED' ? Icons.check_circle : Icons.error_outline,
                            color: z.status == 'MATCHED' ? AppColors.green : AppColors.red,
                          ),
                          title: Text(z.name),
                          subtitle: Text('${z.status} — ${z.detail}'),
                        ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _exportAdvancedBackup,
                icon: const Icon(Icons.archive_outlined, size: 17),
                label: const Text('Export Advanced 27-Sheet Backup'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
