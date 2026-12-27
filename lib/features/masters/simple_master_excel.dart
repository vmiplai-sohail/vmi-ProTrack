/// Self-contained Per-Master Sample Excel Download & Import Helper.
///
/// Replaces the confusing combined 5-sheet/27-sheet import flow on every
/// master screen with exactly two simple, reliable actions alongside "+ Add":
///   1. Download Sample Excel (1 clean sheet, headers at Row 1 + 2 sample rows)
///   2. Import Excel (picks .xlsx or .csv, validates, previews, commits directly)
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import 'file_download.dart';
import 'master_data_service.dart';
import 'xlsx_engine.dart';

class SimpleMasterExcelSpec {
  const SimpleMasterExcelSpec({
    required this.masterKey,
    required this.sheetName,
    required this.filename,
    required this.columns,
    required this.sampleRows,
  });

  final String masterKey;
  final String sheetName;
  final String filename;
  final List<ExcelColumnSpec> columns;
  final List<List<String>> sampleRows;
}

class SimpleMasterExcel {
  const SimpleMasterExcel._();

  static SimpleMasterExcelSpec? specFor(String masterKey) => _specs[masterKey];

  static final Map<String, SimpleMasterExcelSpec> _specs = {
    'employee': const SimpleMasterExcelSpec(
      masterKey: 'employee',
      sheetName: 'Employees',
      filename: 'Sample_Employees.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Employee Code', key: 'employee_code', kind: ExcelColKind.mandatory, width: 16),
        ExcelColumnSpec(header: 'Full Name', key: 'full_name', kind: ExcelColKind.mandatory, width: 24),
        ExcelColumnSpec(header: 'Employment Type (Direct/Contract)', key: 'employment_type', kind: ExcelColKind.mandatory, width: 26, dropdownValues: ['Direct', 'Contract']),
        ExcelColumnSpec(header: 'Contractor Code', key: 'contractor_code', width: 18),
        ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26),
        ExcelColumnSpec(header: 'Designation', key: 'designation', width: 18),
        ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status', width: 20, dropdownValues: ['Active', 'Inactive']),
      ],
      sampleRows: [
        ['901', 'Sample Operator One', 'Direct', '', 'Machining Business Unit', 'Operator', 'Active'],
        ['902', 'Sample Operator Two', 'Direct', '', 'Machining Business Unit', 'Operator', 'Active'],
      ],
    ),
    'contractor': const SimpleMasterExcelSpec(
      masterKey: 'contractor',
      sheetName: 'Contractors',
      filename: 'Sample_Contractors.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Contractor Code', key: 'code', kind: ExcelColKind.mandatory, width: 18),
        ExcelColumnSpec(header: 'Contractor Name', key: 'name', kind: ExcelColKind.mandatory, width: 28),
        ExcelColumnSpec(header: 'Contact Person', key: 'contact_person', width: 22),
        ExcelColumnSpec(header: 'Phone', key: 'phone', width: 16),
        ExcelColumnSpec(header: 'Email', key: 'email', width: 26),
        ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status', width: 20, dropdownValues: ['Active', 'Inactive']),
      ],
      sampleRows: [
        ['CONT-S01', 'Sample Workforce Services', 'Ramesh Patil', '9800000001', '', 'Active'],
        ['CONT-S02', 'Precision Manpower LLP', 'Suresh Kulkarni', '9800000002', '', 'Active'],
      ],
    ),
    'customer': const SimpleMasterExcelSpec(
      masterKey: 'customer',
      sheetName: 'Customers',
      filename: 'Sample_Customers.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Customer Code', key: 'code', kind: ExcelColKind.mandatory, width: 18),
        ExcelColumnSpec(header: 'Customer Name', key: 'name', kind: ExcelColKind.mandatory, width: 30),
        ExcelColumnSpec(header: 'Remarks', key: 'remarks', width: 26),
        ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status', width: 20, dropdownValues: ['Active', 'Inactive']),
      ],
      sampleRows: [
        ['CUST-S01', 'Sample Automotive Pvt. Ltd.', 'OEM Customer', 'Active'],
        ['CUST-S02', 'Sample Hydraulics India', 'Tier-1 Supplier', 'Active'],
      ],
    ),
    'operation': const SimpleMasterExcelSpec(
      masterKey: 'operation',
      sheetName: 'Operations',
      filename: 'Sample_Operations.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26),
        ExcelColumnSpec(header: 'Operation Code', key: 'operation_code', kind: ExcelColKind.mandatory, width: 18),
        ExcelColumnSpec(header: 'Operation Name', key: 'operation_name', kind: ExcelColKind.mandatory, width: 28),
        ExcelColumnSpec(header: 'Description', key: 'description', width: 28),
        ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status', width: 20, dropdownValues: ['Active', 'Inactive']),
      ],
      sampleRows: [
        ['Machining Business Unit', 'OP-S01', 'Sample Facing', 'End facing operation', 'Active'],
        ['Machining Business Unit', 'OP-S02', 'Sample Boring', 'Internal bore machining', 'Active'],
      ],
    ),
    'machine': const SimpleMasterExcelSpec(
      masterKey: 'machine',
      sheetName: 'Machines',
      filename: 'Sample_Machines.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26),
        ExcelColumnSpec(header: 'Machine Code', key: 'machine_number', kind: ExcelColKind.mandatory, width: 18),
        ExcelColumnSpec(header: 'Machine Name', key: 'machine_name', kind: ExcelColKind.mandatory, width: 26),
        ExcelColumnSpec(header: 'Machine Type', key: 'machine_type', width: 22),
        ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status', width: 20, dropdownValues: ['Active', 'Inactive']),
      ],
      sampleRows: [
        ['Machining Business Unit', 'CNC-S01', 'CNC Turning S01', 'CNC Turning Center', 'Active'],
        ['Machining Business Unit', 'VMC-S01', 'VMC Center S01', 'Vertical Machining Center', 'Active'],
      ],
    ),
    'part': const SimpleMasterExcelSpec(
      masterKey: 'part',
      sheetName: 'Parts',
      filename: 'Sample_Parts.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Customer Code or Name', key: 'customer', kind: ExcelColKind.mandatory, width: 26),
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
        ExcelColumnSpec(header: 'Part Name', key: 'part_name', kind: ExcelColKind.mandatory, width: 28),
        ExcelColumnSpec(header: 'Drawing Number', key: 'drawing_number', width: 20),
        ExcelColumnSpec(header: 'Revision', key: 'current_revision', width: 12),
        ExcelColumnSpec(header: 'Remarks', key: 'remarks', width: 24),
        ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status', width: 20, dropdownValues: ['Active', 'Inactive']),
      ],
      sampleRows: [
        ['CUST-S01', 'VM-SAMPLE-01', 'Sample Flange Housing', 'DRG-S01', 'R01', 'Sample part', 'Active'],
        ['CUST-S01', 'VM-SAMPLE-02', 'Sample Bush Sleeve', 'DRG-S02', 'R01', 'Sample part', 'Active'],
      ],
    ),
    'piece_rate': const SimpleMasterExcelSpec(
      masterKey: 'piece_rate',
      sheetName: 'PieceRates',
      filename: 'Sample_Piece_Rates.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
        ExcelColumnSpec(header: 'Operation Code or Name', key: 'operation', kind: ExcelColKind.mandatory, width: 24),
        ExcelColumnSpec(header: 'Rate Per Nos (INR)', key: 'rate_per_piece', kind: ExcelColKind.mandatory, width: 20, isNumeric: true),
        ExcelColumnSpec(header: 'Effective From (YYYY-MM-DD)', key: 'effective_from', width: 24),
        ExcelColumnSpec(header: 'Reason', key: 'reason', width: 24),
      ],
      sampleRows: [
        ['VM-4021-A', 'OP-010', '12.50', '2026-12-26', 'Excel import sample'],
        ['VM-4142-B', 'OP-020', '18.00', '2026-12-26', 'Excel import sample'],
      ],
    ),
    'instrument': const SimpleMasterExcelSpec(
      masterKey: 'instrument',
      sheetName: 'Instruments',
      filename: 'Sample_Instruments.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Instrument Code', key: 'code', kind: ExcelColKind.mandatory, width: 18),
        ExcelColumnSpec(header: 'Instrument Name', key: 'name', kind: ExcelColKind.mandatory, width: 28),
        ExcelColumnSpec(header: 'Measuring Range', key: 'measuring_range', width: 20),
        ExcelColumnSpec(header: 'Least Count', key: 'least_count', width: 16),
        ExcelColumnSpec(header: 'Unit', key: 'unit', width: 12),
      ],
      sampleRows: [
        ['INST-S01', 'Digital Vernier 0-200', '0-200 mm', '0.01 mm', 'mm'],
        ['INST-S02', 'Depth Gauge 0-150', '0-150 mm', '0.01 mm', 'mm'],
      ],
    ),
    'rejection_reason': const SimpleMasterExcelSpec(
      masterKey: 'rejection_reason',
      sheetName: 'RejectionReasons',
      filename: 'Sample_Rejection_Reasons.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Reason Code', key: 'code', kind: ExcelColKind.mandatory, width: 16),
        ExcelColumnSpec(header: 'Reason Description', key: 'reason_text', kind: ExcelColKind.mandatory, width: 34),
      ],
      sampleRows: [
        ['REJ-S01', 'Thread Damage'],
        ['REJ-S02', 'Out of Flatness'],
      ],
    ),
    'rework_reason': const SimpleMasterExcelSpec(
      masterKey: 'rework_reason',
      sheetName: 'ReworkReasons',
      filename: 'Sample_Rework_Reasons.xlsx',
      columns: [
        ExcelColumnSpec(header: 'Reason Code', key: 'code', kind: ExcelColKind.mandatory, width: 16),
        ExcelColumnSpec(header: 'Reason Description', key: 'reason_text', kind: ExcelColKind.mandatory, width: 34),
      ],
      sampleRows: [
        ['RW-S01', 'Minor Chamfer Touch-up'],
        ['RW-S02', 'Deburring Rework'],
      ],
    ),
  };

  /// Build clean 1-sheet `.xlsx` sample template (header at Row 1 + 2 example rows).
  static Uint8List buildSampleXlsx(String masterKey) {
    final spec = _specs[masterKey];
    if (spec == null) {
      throw ArgumentError('No Excel template configured for $masterKey');
    }
    return XlsxEngine.buildWorkbook([
      ExcelSheetData(
        name: spec.sheetName,
        columns: spec.columns,
        rows: spec.sampleRows,
        freezeTopRow: true,
        blankInputRows: 30,
      ),
    ]);
  }

  /// Download the clean sample Excel template for a single master.
  static Future<void> downloadSample(
    BuildContext context,
    String masterKey,
  ) async {
    final spec = _specs[masterKey];
    if (spec == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sample Excel not available for this screen.')),
      );
      return;
    }
    final bytes = buildSampleXlsx(masterKey);
    await downloadBytesFile(
      filename: spec.filename,
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Downloaded ${spec.filename}'),
          backgroundColor: AppColors.navy,
        ),
      );
    }
  }

  /// Open file picker, parse `.xlsx` or `.csv`, preview, and import directly into DB!
  static Future<void> pickPreviewAndImport(
    BuildContext context,
    WidgetRef ref,
    String masterKey, {
    String? displayName,
  }) async {
    final spec = _specs[masterKey];
    if (spec == null) return;

    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
    );
    if (picked.isEmpty) return;
    final f = picked.first;
    final bytes = await f.readAsBytes();

    ParsedWorkbook wb;
    try {
      if (f.name.toLowerCase().endsWith('.csv')) {
        wb = XlsxEngine.parseCsv(bytes, sheetName: spec.sheetName);
      } else {
        wb = XlsxEngine.parseXlsx(bytes);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not read file: $e'),
            backgroundColor: AppColors.red,
          ),
        );
      }
      return;
    }

    if (wb.sheets.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The uploaded Excel file has no sheets.'),
            backgroundColor: AppColors.red,
          ),
        );
      }
      return;
    }

    // Use matching sheet if present, otherwise first sheet (so single-sheet user files always work!).
    final sheet = wb.sheetByName(spec.sheetName) ?? wb.sheets.first;
    if (sheet.rows.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The uploaded Excel file is empty.'),
            backgroundColor: AppColors.red,
          ),
        );
      }
      return;
    }

    // Auto-detect header row (Row 1 for simple template, Row 3 for old banner templates).
    int headerRowIdx = 0;
    for (var i = 0; i < sheet.rows.length && i < 5; i++) {
      final joined = sheet.rows[i].join(' ').toLowerCase();
      if (joined.contains(spec.columns.first.header.split(' ').first.toLowerCase()) ||
          sheet.rows[i].any((c) => c.contains('*'))) {
        headerRowIdx = i;
        break;
      }
    }

    final dataRows = <({int rowNo, List<String> vals})>[];
    for (var i = headerRowIdx + 1; i < sheet.rows.length; i++) {
      if (sheet.rows[i].any((c) => c.trim().isNotEmpty)) {
        dataRows.add((rowNo: i + 1, vals: sheet.rows[i]));
      }
    }

    if (dataRows.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No data rows found below the header row.'),
            backgroundColor: AppColors.red,
          ),
        );
      }
      return;
    }

    final master = ref.read(stage3MasterProvider);
    final payloads = <Map<String, dynamic>>[];
    final errors = <String>[];

    String cell(List<String> r, int idx) => idx < r.length ? r[idx].trim() : '';
    bool parseActive(String raw) {
      final s = raw.trim().toLowerCase();
      if (s.isEmpty) return true;
      return !(s == 'inactive' || s == 'no' || s == 'false' || s == '0');
    }

    String? findBuId(String raw) {
      final q = raw.trim().toLowerCase();
      if (q.isEmpty) {
        return master.businessUnits
            .where((b) => b['is_active'] == true)
            .firstOrNull?['id'] as String?;
      }
      for (final b in master.businessUnits) {
        final name = (b['name'] ?? '').toString().toLowerCase();
        final code = (b['code'] ?? '').toString().toLowerCase();
        if (name == q || code == q || name.contains(q)) {
          return b['id'] as String?;
        }
      }
      return null;
    }

    for (final dr in dataRows) {
      final r = dr.vals;
      switch (masterKey) {
        case 'employee':
          final code = cell(r, 0);
          final name = cell(r, 1);
          final type = cell(r, 2).toLowerCase() == 'contract' ? 'contract' : 'direct';
          final contrRaw = cell(r, 3);
          final buId = findBuId(cell(r, 4));
          final desig = cell(r, 5);
          if (code.isEmpty || name.isEmpty) {
            errors.add('Row ${dr.rowNo}: Employee Code and Full Name are required.');
            continue;
          }
          if (buId == null) {
            errors.add('Row ${dr.rowNo}: Unknown Business Unit "${cell(r, 4)}".');
            continue;
          }
          String? contrId;
          if (type == 'contract') {
            final q = contrRaw.toLowerCase();
            contrId = master.contractors
                .where((c) =>
                    (c['code'] ?? '').toString().toLowerCase() == q ||
                    (c['name'] ?? '').toString().toLowerCase() == q)
                .firstOrNull?['id'] as String?;
            if (contrId == null) {
              errors.add('Row ${dr.rowNo}: Contractor "$contrRaw" not found.');
              continue;
            }
          }
          payloads.add({
            'employee_code': code,
            'full_name': name,
            'employment_type': type,
            'contractor_id': contrId,
            'default_bu_id': buId,
            'designation': desig.isEmpty ? 'Operator' : desig,
            'is_active': parseActive(cell(r, 6)),
          });

        case 'contractor':
          final code = cell(r, 0);
          final name = cell(r, 1);
          if (code.isEmpty || name.isEmpty) {
            errors.add('Row ${dr.rowNo}: Contractor Code and Name are required.');
            continue;
          }
          payloads.add({
            'code': code,
            'name': name,
            'contact_person': cell(r, 2),
            'phone': cell(r, 3),
            'email': cell(r, 4),
            'is_active': parseActive(cell(r, 5)),
          });

        case 'customer':
          final code = cell(r, 0);
          final name = cell(r, 1);
          if (code.isEmpty || name.isEmpty) {
            errors.add('Row ${dr.rowNo}: Customer Code and Name are required.');
            continue;
          }
          payloads.add({
            'code': code,
            'name': name,
            'remarks': cell(r, 2),
            'is_active': parseActive(cell(r, 3)),
          });

        case 'operation':
          final buId = findBuId(cell(r, 0));
          final code = cell(r, 1);
          final name = cell(r, 2);
          if (buId == null || code.isEmpty || name.isEmpty) {
            errors.add('Row ${dr.rowNo}: Business Unit, Operation Code, and Name are required.');
            continue;
          }
          payloads.add({
            'business_unit_id': buId,
            'operation_code': code,
            'operation_name': name,
            'description': cell(r, 3),
            'is_active': parseActive(cell(r, 4)),
          });

        case 'machine':
          final buId = findBuId(cell(r, 0));
          final code = cell(r, 1);
          final name = cell(r, 2);
          if (buId == null || code.isEmpty || name.isEmpty) {
            errors.add('Row ${dr.rowNo}: Business Unit, Machine Code, and Name are required.');
            continue;
          }
          payloads.add({
            'business_unit_id': buId,
            'machine_number': code,
            'machine_name': name,
            'machine_type': cell(r, 3),
            'is_active': parseActive(cell(r, 4)),
          });

        case 'part':
          final custRaw = cell(r, 0).toLowerCase();
          final pn = cell(r, 1);
          final pname = cell(r, 2);
          if (custRaw.isEmpty || pn.isEmpty || pname.isEmpty) {
            errors.add('Row ${dr.rowNo}: Customer, Part Number, and Part Name are required.');
            continue;
          }
          final custId = master.customers
              .where((c) =>
                  (c['code'] ?? '').toString().toLowerCase() == custRaw ||
                  (c['name'] ?? '').toString().toLowerCase() == custRaw ||
                  (c['name'] ?? '').toString().toLowerCase().contains(custRaw))
              .firstOrNull?['id'] as String?;
          if (custId == null) {
            errors.add('Row ${dr.rowNo}: Customer "${cell(r, 0)}" not found. Add the customer first.');
            continue;
          }
          payloads.add({
            'customer_id': custId,
            'part_number': pn,
            'part_name': pname,
            'drawing_number': cell(r, 3),
            'current_revision': cell(r, 4).isEmpty ? 'R01' : cell(r, 4),
            'remarks': cell(r, 5),
            'is_active': parseActive(cell(r, 6)),
          });

        case 'piece_rate':
          final pn = cell(r, 0).toLowerCase();
          final opRaw = cell(r, 1).toLowerCase();
          final rateVal = double.tryParse(cell(r, 2).replaceAll(',', ''));
          if (pn.isEmpty || opRaw.isEmpty || rateVal == null || rateVal <= 0) {
            errors.add('Row ${dr.rowNo}: Valid Part Number, Operation, and positive Rate are required.');
            continue;
          }
          final po = master.partOperations.where((po) {
            final partNo = master.partNumberById(po['part_id'] as String?).toLowerCase();
            final opCode = master.operationCodeById(po['operation_id'] as String?).toLowerCase();
            final opName = master.operationNameById(po['operation_id'] as String?).toLowerCase();
            return partNo == pn && (opCode == opRaw || opName == opRaw);
          }).firstOrNull;
          if (po == null) {
            errors.add('Row ${dr.rowNo}: Part-Operation "${cell(r, 0)} / ${cell(r, 1)}" not mapped yet.');
            continue;
          }
          payloads.add({
            'part_operation_id': po['id'],
            'rate_per_piece': rateVal.toStringAsFixed(4),
            'effective_from': cell(r, 3).isEmpty
                ? DateTime.now().toIso8601String().substring(0, 10)
                : cell(r, 3),
            'reason': cell(r, 4).isEmpty ? 'Excel Import' : cell(r, 4),
          });

        case 'instrument':
          final code = cell(r, 0);
          final name = cell(r, 1);
          if (code.isEmpty || name.isEmpty) {
            errors.add('Row ${dr.rowNo}: Instrument Code and Name are required.');
            continue;
          }
          payloads.add({
            'code': code,
            'name': name,
            'measuring_range': cell(r, 2),
            'least_count': cell(r, 3),
            'unit': cell(r, 4).isEmpty ? 'mm' : cell(r, 4),
          });

        case 'rejection_reason':
        case 'rework_reason':
          final code = cell(r, 0);
          final text = cell(r, 1);
          if (code.isEmpty || text.isEmpty) {
            errors.add('Row ${dr.rowNo}: Reason Code and Description are required.');
            continue;
          }
          payloads.add({'code': code, 'reason_text': text});
      }
    }

    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Import ${displayName ?? spec.sheetName}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('File: ${f.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Chip(
                      backgroundColor: AppColors.greenSoft,
                      label: Text('Ready to import: ${payloads.length}',
                          style: const TextStyle(color: AppColors.green, fontWeight: FontWeight.w700)),
                    ),
                    if (errors.isNotEmpty)
                      Chip(
                        backgroundColor: AppColors.redSoft,
                        label: Text('Errors: ${errors.length}',
                            style: const TextStyle(color: AppColors.red, fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
                if (errors.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  InfoNoticeBar(
                    message: errors.take(8).join('\n'),
                    color: AppColors.red,
                    backgroundColor: AppColors.redSoft,
                    icon: Icons.error_outline,
                  ),
                ],
                if (payloads.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('No valid rows can be imported. Fix errors above and try again.'),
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
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.green),
            onPressed: payloads.isEmpty ? null : () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.upload, size: 17),
            label: Text('Import ${payloads.length} Row(s)'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final notifier = ref.read(stage3MasterProvider.notifier);
    var saved = 0;
    final saveErrors = <String>[];
    for (final p in payloads) {
      final err = await notifier.upsertMaster(masterKey, p);
      if (err == null) {
        saved++;
      } else {
        saveErrors.add(err);
      }
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saveErrors.isEmpty
              ? 'Imported $saved row(s) successfully!'
              : 'Imported $saved of ${payloads.length} row(s). Error: ${saveErrors.first}',
        ),
        backgroundColor: saveErrors.isEmpty ? AppColors.green : AppColors.red,
        duration: const Duration(seconds: 5),
      ),
    );
  }
}
