/// Stage 3.1 — Simplified 5-Sheet Master Workbook Specification & Validator.
///
/// Primary workbook: `VMIPL_ProTrack_Master.xlsx`
/// EXACTLY 5 visible data-entry worksheets:
///   1. `01_Employees`
///   2. `02_Machines`
///   3. `03_Parts`
///   4. `04_Operations_Rates`
///   5. `05_FPI`
///
/// Plus 1 hidden `_Validation_Lists` sheet (`state="hidden"`).
/// Formats up to **5,000 input rows** with explicit `@` text formatting so
/// leading zeros (`001`, `002`, `70008731AA`) remain intact beyond row 70!
/// AutoFilter covers the full table range. Zero VBA macros, zero PINs/passwords.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'master_data_service.dart';
import 'workbook_spec.dart';
import 'xlsx_engine.dart';

const int kSimpleWorkbookFormattedRows = 5000;

class SimpleSheetIssue {
  const SimpleSheetIssue({
    required this.sheet,
    required this.row,
    required this.column,
    required this.value,
    required this.problem,
    required this.suggestion,
    this.isBlocking = true,
  });

  final String sheet;
  final int row;
  final String column;
  final String value;
  final String problem;
  final String suggestion;
  final bool isBlocking;
}

class SimpleValidationResult {
  const SimpleValidationResult({
    required this.totalRows,
    required this.parseTimeMs,
    required this.newEmployees,
    required this.newMachines,
    required this.newCustomers,
    required this.newParts,
    required this.newOperations,
    required this.newRates,
    required this.newFpiParams,
    required this.updates,
    required this.issues,
    required this.payload,
  });

  final int totalRows;
  final int parseTimeMs;
  final int newEmployees;
  final int newMachines;
  final int newCustomers;
  final int newParts;
  final int newOperations;
  final int newRates;
  final int newFpiParams;
  final int updates;
  final List<SimpleSheetIssue> issues;
  final Map<String, dynamic> payload;

  int get errorCount => issues.where((i) => i.isBlocking).length;
  int get warningCount => issues.where((i) => !i.isBlocking).length;
  bool get canCommit => errorCount == 0 && totalRows > 0;
}

class SimpleWorkbookSpec {
  const SimpleWorkbookSpec._();

  static const List<String> sheetNames = [
    '01_Employees',
    '02_Machines',
    '03_Parts',
    '04_Operations_Rates',
    '05_FPI',
  ];

  static const _status = ['Active', 'Inactive'];
  static const _inspTypes = ['Numerical', 'Visual OK/NG'];
  static const _units = ['mm', 'cm', 'deg', 'Ra', 'HRC', 'Visual'];

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static Uint8List buildBlankWorkbook() => _build(
        overrides: const {},
        formattedInputRows: kSimpleWorkbookFormattedRows,
      );

  static Uint8List buildSampleWorkbook() => _build(
        overrides: {
          '01_Employees': [
            ['001', 'Ramkumar', 'Direct', '', 'Machining Business Unit', 'Active'],
            ['002', 'Ravi', 'Direct', '', 'Machining Business Unit', 'Active'],
            ['003', 'Ashok', 'Direct', '', 'Machining Business Unit', 'Active'],
            ['004', 'Sunil', 'Contract', 'Sahyadri Sample Workforce', 'Machining Business Unit', 'Active'],
          ],
          '02_Machines': [
            ['Machining Business Unit', 'CNC-01', 'CNC-01', 'CNC Turning Center', 'Active'],
            ['Machining Business Unit', 'VMC-01', 'VMC-01', 'VMC Machining Center', 'Active'],
            ['Bending Business Unit', 'Brake-01', 'BRAKE-01', 'Hydraulic Press Brake', 'Inactive'],
          ],
          '03_Parts': [
            ['JCB Sample India', '70008731AA', 'Fork Carrier', 'DRG-70008731', 'R01', 'EN24', '12.5', '1.85', '70008731AA_R01.png', 'Synthetic demo component', 'Active'],
            ['Tata Sample Motors', '004512-B', 'Spindle Flange', 'DRG-004512', 'R02', 'MS', '8.0', '0.95', '004512-B_R02.png', 'Leading zeros preserved', 'Active'],
          ],
          '04_Operations_Rates': [
            ['JCB Sample India', '70008731AA', 'Machining Business Unit', '10', 'CNC Turning', 'CNC-01', '4.50', '01/12/2026', 'Active'],
            ['JCB Sample India', '70008731AA', 'Machining Business Unit', '20', 'VMC Drilling', 'VMC-01', '6.25', '01/12/2026', 'Active'],
            ['Tata Sample Motors', '004512-B', 'Machining Business Unit', '10', 'CNC Turning', 'CNC-01', '5.00', '01/12/2026', 'Active'],
          ],
          '05_FPI': [
            ['JCB Sample India', '70008731AA', 'CNC Turning', '01', 'Bore Diameter', '55.00', '55.20', 'mm', 'Numerical', '70008731AA_R01.png'],
            ['JCB Sample India', '70008731AA', 'CNC Turning', '02', 'Slot Width', '4.80', '5.20', 'mm', 'Numerical', '70008731AA_R01.png'],
            ['JCB Sample India', '70008731AA', 'CNC Turning', '03', 'Surface Finish', '', '', 'Visual', 'Visual OK/NG', '70008731AA_R01.png'],
            ['Tata Sample Motors', '004512-B', 'CNC Turning', '01', 'Thickness', '7.90', '8.10', 'mm', 'Numerical', '004512-B_R02.png'],
          ],
        },
        formattedInputRows: 200,
      );

  /// Export CURRENT database records cleanly in the exact 5-sheet format (including FPI Templates & Parameters!).
  static Uint8List buildExportFromState(Stage3MasterState s) {
    String fmtDate(dynamic raw) {
      if (raw == null) return '';
      final str = raw.toString();
      if (str.length >= 10 && str[4] == '-' && str[7] == '-') {
        return '${str.substring(8, 10)}/${str.substring(5, 7)}/${str.substring(0, 4)}';
      }
      return str;
    }

    String statusOf(dynamic active) => active == false ? 'Inactive' : 'Active';

    final empRows = s.employees
        .map((e) => [
              (e['employee_code'] ?? '').toString(),
              (e['full_name'] ?? '').toString(),
              (e['employment_type'] ?? 'direct').toString().toLowerCase() == 'contract'
                  ? 'Contract'
                  : 'Direct',
              s.contractorNameById(e['contractor_id'] as String?) == '—'
                  ? ''
                  : s.contractorNameById(e['contractor_id'] as String?),
              s.buNameById(e['default_bu_id'] as String?),
              statusOf(e['is_active']),
            ])
        .toList();

    final machRows = s.machines
        .map((m) => [
              s.buNameById(m['business_unit_id'] as String?),
              (m['machine_name'] ?? '').toString(),
              (m['machine_number'] ?? '').toString(),
              (m['machine_type'] ?? '').toString(),
              statusOf(m['is_active']),
            ])
        .toList();

    final docByPartId = <String, String>{};
    for (final d in s.engineeringDocuments) {
      final pid = d['part_id'] as String?;
      if (pid != null && d['doc_type'] == 'drawing') {
        docByPartId[pid] = (d['original_filename'] ?? '').toString();
      }
    }

    final partRows = s.parts
        .map((p) => [
              s.customerNameById(p['customer_id'] as String?),
              (p['part_number'] ?? '').toString(),
              (p['part_name'] ?? '').toString(),
              (p['drawing_number'] ?? '').toString(),
              (p['current_revision'] ?? 'R01').toString(),
              (p['material_grade'] ?? '').toString(),
              (p['thickness_mm'] ?? '').toString(),
              (p['part_weight_kg'] ?? '').toString(),
              docByPartId[p['id']] ?? '',
              (p['remarks'] ?? '').toString(),
              statusOf(p['is_active']),
            ])
        .toList();

    final partById = {for (final p in s.parts) p['id']: p};
    final poById = {for (final po in s.partOperations) po['id']: po};

    final opRateRows = <List<String>>[];
    for (final po in s.partOperations) {
      final p = partById[po['part_id']];
      final rate = s.latestRateForPartOp(po['id'] as String);
      final machLinks = s.partOperationMachines
          .where((pm) => pm['part_operation_id'] == po['id'] && pm['is_active'] != false)
          .toList();
      if (machLinks.isEmpty) {
        opRateRows.add([
          s.customerNameById(p?['customer_id'] as String?),
          (p?['part_number'] ?? '').toString(),
          s.buNameById(po['business_unit_id'] as String?),
          (po['sequence_no'] ?? 10).toString(),
          s.operationNameById(po['operation_id'] as String?),
          '',
          (rate?['rate_per_piece'] ?? '').toString(),
          fmtDate(rate?['effective_from']),
          statusOf(po['is_active']),
        ]);
      } else {
        for (final ml in machLinks) {
          opRateRows.add([
            s.customerNameById(p?['customer_id'] as String?),
            (p?['part_number'] ?? '').toString(),
            s.buNameById(po['business_unit_id'] as String?),
            (po['sequence_no'] ?? 10).toString(),
            s.operationNameById(po['operation_id'] as String?),
            s.machineNumberById(ml['machine_id'] as String?),
            (rate?['rate_per_piece'] ?? '').toString(),
            fmtDate(rate?['effective_from']),
            statusOf(po['is_active']),
          ]);
        }
      }
    }

    // Export ALL FPI templates & parameters (fixes Stage 3 export bug!)
    final revById = {for (final r in s.inspectionTemplateRevisions) r['id']: r};
    final tmplById = {for (final t in s.inspectionTemplates) t['id']: t};
    final fpiRows = <List<String>>[];
    for (final param in s.inspectionParameters) {
      final rev = revById[param['template_revision_id']];
      final tmpl = rev != null ? tmplById[rev['template_id']] : null;
      final po = tmpl != null ? poById[tmpl['part_operation_id']] : null;
      final p = po != null ? partById[po['part_id']] : null;
      final isVisual = (param['observation_type'] ?? 'numeric') != 'numeric';
      fpiRows.add([
        s.customerNameById(p?['customer_id'] as String?),
        (p?['part_number'] ?? '').toString(),
        po != null ? s.operationNameById(po['operation_id'] as String?) : '',
        (param['param_no'] ?? '').toString(),
        (param['param_name'] ?? '').toString(),
        (param['min_limit'] ?? '').toString(),
        (param['max_limit'] ?? '').toString(),
        (param['unit'] ?? (isVisual ? 'Visual' : 'mm')).toString(),
        isVisual ? 'Visual OK/NG' : 'Numerical',
        (param['drawing_filename'] ?? docByPartId[p?['id']] ?? '').toString(),
      ]);
    }

    return _build(
      overrides: {
        '01_Employees': empRows,
        '02_Machines': machRows,
        '03_Parts': partRows,
        '04_Operations_Rates': opRateRows,
        '05_FPI': fpiRows,
      },
      formattedInputRows: 200,
    );
  }

  /// Build annotated Error Report Excel.
  static Uint8List buildErrorExcel(List<SimpleSheetIssue> issues) {
    return XlsxEngine.buildWorkbook([
      ExcelSheetData(
        name: 'Import_Errors',
        bannerTitle: 'VMI ProTrack — Excel Validation Error Report',
        bannerSubtitle: '${issues.length} issue(s) found. Fix cells and re-upload.',
        blankInputRows: 0,
        columns: const [
          ExcelColumnSpec(header: 'Worksheet', key: 'sheet', width: 22),
          ExcelColumnSpec(header: 'Row', key: 'row', width: 10, isNumeric: true),
          ExcelColumnSpec(header: 'Column', key: 'col', width: 22),
          ExcelColumnSpec(header: 'Value', key: 'val', width: 24),
          ExcelColumnSpec(header: 'Problem', key: 'prob', width: 42),
          ExcelColumnSpec(header: 'Suggested Fix', key: 'fix', width: 40),
        ],
        rows: issues
            .map((i) => [i.sheet, '${i.row}', i.column, i.value, i.problem, i.suggestion])
            .toList(),
      ),
    ]);
  }

  static Uint8List _build({
    required Map<String, List<List<String>>> overrides,
    required int formattedInputRows,
  }) {
    final sheetDefs = [
      (
        name: '01_Employees',
        title: 'Vijaya Manohar Industries Pvt. Ltd. — 01 Employees (ZERO PINs)',
        subtitle: 'Employee Code formatted as TEXT across 5,000 rows (leading zeros like 001 preserved!).',
        cols: const [
          ExcelColumnSpec(header: 'Employee Code', key: 'employee_code', kind: ExcelColKind.mandatory, width: 18),
          ExcelColumnSpec(header: 'Employee Name', key: 'employee_name', kind: ExcelColKind.mandatory, width: 28),
          ExcelColumnSpec(header: 'Employment Category', key: 'category', width: 20, dropdownValues: ['Direct', 'Contract']),
          ExcelColumnSpec(header: 'Contractor Name', key: 'contractor_name', width: 26),
          ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', width: 28, dropdownValues: kApprovedBusinessUnits),
          ExcelColumnSpec(header: 'Status', key: 'status', width: 14, dropdownValues: _status),
        ],
      ),
      (
        name: '02_Machines',
        title: 'VMI ProTrack — 02 Machines',
        subtitle: 'Select Business Unit and enter Machine Name. Code is optional (auto-generated if blank).',
        cols: const [
          ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.mandatory, width: 28, dropdownValues: kApprovedBusinessUnits),
          ExcelColumnSpec(header: 'Machine Name', key: 'machine_name', kind: ExcelColKind.mandatory, width: 28),
          ExcelColumnSpec(header: 'Machine Code', key: 'machine_code', width: 18),
          ExcelColumnSpec(header: 'Machine Type', key: 'machine_type', width: 24),
          ExcelColumnSpec(header: 'Status', key: 'status', width: 14, dropdownValues: _status),
        ],
      ),
      (
        name: '03_Parts',
        title: 'VMI ProTrack — 03 Parts / Components',
        subtitle: 'Yellow columns mandatory. Customers are resolved/created automatically from Customer Name.',
        cols: const [
          ExcelColumnSpec(header: 'Customer Name', key: 'customer_name', kind: ExcelColKind.mandatory, width: 26),
          ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
          ExcelColumnSpec(header: 'Part Name', key: 'part_name', kind: ExcelColKind.mandatory, width: 28),
          ExcelColumnSpec(header: 'Drawing Number', key: 'drawing_number', width: 20),
          ExcelColumnSpec(header: 'Drawing Revision', key: 'drawing_revision', width: 16),
          ExcelColumnSpec(header: 'Material Grade', key: 'material_grade', width: 16),
          ExcelColumnSpec(header: 'Thickness mm', key: 'thickness_mm', width: 14, isNumeric: true),
          ExcelColumnSpec(header: 'Part Weight kg', key: 'part_weight_kg', width: 15, isNumeric: true),
          ExcelColumnSpec(header: 'Drawing Filename', key: 'drawing_filename', width: 26),
          ExcelColumnSpec(header: 'Remarks', key: 'remarks', width: 26),
          ExcelColumnSpec(header: 'Status', key: 'status', width: 14, dropdownValues: _status),
        ],
      ),
      (
        name: '04_Operations_Rates',
        title: 'VMI ProTrack — 04 Operations & Piece Rates (PER NOS, INR)',
        subtitle: 'Multiple machine rows allowed without duplicating rates. Internal operation codes auto-generated.',
        cols: const [
          ExcelColumnSpec(header: 'Customer Name', key: 'customer_name', kind: ExcelColKind.mandatory, width: 24),
          ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
          ExcelColumnSpec(header: 'Business Unit', key: 'business_unit', kind: ExcelColKind.mandatory, width: 26, dropdownValues: kApprovedBusinessUnits),
          ExcelColumnSpec(header: 'Operation Sequence', key: 'sequence_no', kind: ExcelColKind.mandatory, width: 18, isNumeric: true),
          ExcelColumnSpec(header: 'Operation Name', key: 'operation_name', kind: ExcelColKind.mandatory, width: 26),
          ExcelColumnSpec(header: 'Machine Name', key: 'machine_name', width: 22),
          ExcelColumnSpec(header: 'Rate Per Nos', key: 'rate_per_piece', kind: ExcelColKind.mandatory, width: 15, isNumeric: true),
          ExcelColumnSpec(header: 'Effective From', key: 'effective_from', width: 16),
          ExcelColumnSpec(header: 'Status', key: 'status', width: 14, dropdownValues: _status),
        ],
      ),
      (
        name: '05_FPI',
        title: 'VMI ProTrack — 05 First Piece Inspection Dimensions',
        subtitle: 'Simple dimensions only. No instrument code, calibration, CTQ or balloon placement required.',
        cols: const [
          ExcelColumnSpec(header: 'Customer Name', key: 'customer_name', kind: ExcelColKind.mandatory, width: 24),
          ExcelColumnSpec(header: 'Part Number', key: 'part_number', kind: ExcelColKind.mandatory, width: 20),
          ExcelColumnSpec(header: 'Operation Name', key: 'operation_name', kind: ExcelColKind.mandatory, width: 24),
          ExcelColumnSpec(header: 'Sr No.', key: 'sr_no', kind: ExcelColKind.mandatory, width: 10, isNumeric: true),
          ExcelColumnSpec(header: 'Dimension Name', key: 'dimension_name', kind: ExcelColKind.mandatory, width: 26),
          ExcelColumnSpec(header: 'Minimum', key: 'min_limit', width: 14, isNumeric: true),
          ExcelColumnSpec(header: 'Maximum', key: 'max_limit', width: 14, isNumeric: true),
          ExcelColumnSpec(header: 'Unit', key: 'unit', width: 12, dropdownValues: _units),
          ExcelColumnSpec(header: 'Inspection Type', key: 'inspection_type', width: 18, dropdownValues: _inspTypes),
          ExcelColumnSpec(header: 'Drawing Filename', key: 'drawing_filename', width: 26),
        ],
      ),
    ];

    final archive = Archive();
    void addXml(String path, String xml) {
      final bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    // [Content_Types].xml (5 visible sheets + 1 hidden validation sheet!)
    final totalSheets = sheetDefs.length + 1;
    final ct = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
      ..writeln('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
      ..writeln('<Default Extension="xml" ContentType="application/xml"/>')
      ..writeln('<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>')
      ..writeln('<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
    for (var i = 1; i <= totalSheets; i++) {
      ct.writeln('<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    }
    ct.writeln('</Types>');
    addXml('[Content_Types].xml', ct.toString());

    addXml(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>',
    );

    // workbook.xml — EXACTLY 5 visible sheets + 1 HIDDEN `_Validation_Lists` sheet!
    final wb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
      ..writeln('<sheets>');
    for (var i = 0; i < sheetDefs.length; i++) {
      wb.writeln('<sheet name="${_esc(sheetDefs[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    }
    wb.writeln('<sheet name="_Validation_Lists" sheetId="$totalSheets" state="hidden" r:id="rId$totalSheets"/>');
    wb.writeln('</sheets></workbook>');
    addXml('xl/workbook.xml', wb.toString());

    final wbr = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (var i = 1; i <= totalSheets; i++) {
      wbr.writeln('<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>');
    }
    wbr.writeln('<Relationship Id="rId${totalSheets + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
    wbr.writeln('</Relationships>');
    addXml('xl/_rels/workbook.xml.rels', wbr.toString());

    // Re-use clean Navy / Yellow / White / Text(@) styles
    addXml('xl/styles.xml', '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <numFmts count="2">
    <numFmt numFmtId="164" formatCode="@"/>
    <numFmt numFmtId="165" formatCode="#,##0.00"/>
  </numFmts>
  <fonts count="4">
    <font><sz val="10"/><name val="Calibri"/><color rgb="FF0F172A"/></font>
    <font><b/><sz val="10"/><name val="Calibri"/><color rgb="FFFFFFFF"/></font>
    <font><b/><sz val="13"/><name val="Calibri"/><color rgb="FFFFFFFF"/></font>
    <font><b/><sz val="10"/><name val="Calibri"/><color rgb="FF0F2942"/></font>
  </fonts>
  <fills count="5">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF0F2942"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFFF9C4"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFDBEAFE"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FFCBD5E1"/></left>
      <right style="thin"><color rgb="FFCBD5E1"/></right>
      <top style="thin"><color rgb="FFCBD5E1"/></top>
      <bottom style="thin"><color rgb="FFCBD5E1"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="8">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="164" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>
    <xf numFmtId="164" fontId="0" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>
    <xf numFmtId="165" fontId="0" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
  </cellXfs>
</styleSheet>
''');

    // Generate each of the 5 visible sheets with FULL 5,000-row column styles & autoFilter!
    for (var i = 0; i < sheetDefs.length; i++) {
      final def = sheetDefs[i];
      final dataRows = overrides[def.name] ?? const [];
      final lastRow = 3 + (dataRows.length > formattedInputRows ? dataRows.length : formattedInputRows);
      final lastCol = XlsxEngine.colLetters(def.cols.length);

      final buf = StringBuffer()
        ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
        ..writeln('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
        ..writeln('<sheetViews><sheetView workbookViewId="0"><pane ySplit="3" topLeftCell="A4" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>')
        ..writeln('<cols>');

      for (var c = 0; c < def.cols.length; c++) {
        final col = def.cols[c];
        // Column-level style guarantees `@` TEXT format (leading zeros!) past row 70 & up to 5,000+!
        final colStyle = col.kind == ExcelColKind.mandatory
            ? (col.isNumeric ? 6 : 2)
            : (col.isNumeric ? 7 : 3);
        buf.writeln('<col min="${c + 1}" max="${c + 1}" width="${col.width}" style="$colStyle" customWidth="1"/>');
      }
      buf.writeln('</cols><sheetData>');

      // Banner Row 1
      buf.writeln('<row r="1" ht="26" customHeight="1">');
      for (var c = 0; c < def.cols.length; c++) {
        final ref = '${XlsxEngine.colLetters(c + 1)}1';
        buf.writeln(c == 0
            ? '<c r="$ref" s="4" t="inlineStr"><is><t>${_esc(def.title)}</t></is></c>'
            : '<c r="$ref" s="4"/>');
      }
      buf.writeln('</row>');

      // Subtitle Row 2
      buf.writeln('<row r="2" ht="20" customHeight="1">');
      for (var c = 0; c < def.cols.length; c++) {
        final ref = '${XlsxEngine.colLetters(c + 1)}2';
        buf.writeln(c == 0
            ? '<c r="$ref" s="5" t="inlineStr"><is><t>${_esc(def.subtitle)}</t></is></c>'
            : '<c r="$ref" s="5"/>');
      }
      buf.writeln('</row>');

      // Header Row 3
      buf.writeln('<row r="3" ht="26" customHeight="1">');
      for (var c = 0; c < def.cols.length; c++) {
        final col = def.cols[c];
        final mark = col.kind == ExcelColKind.mandatory ? ' *' : '';
        final ref = '${XlsxEngine.colLetters(c + 1)}3';
        buf.writeln('<c r="$ref" s="1" t="inlineStr"><is><t>${_esc('${col.header}$mark')}</t></is></c>');
      }
      buf.writeln('</row>');

      // Data rows (formatted up to formattedInputRows ONLY for Excel cell style preview? No, write data rows + compact sample blank rows; col-level style covers ALL 1,048,576 rows in Excel!)
      final writeBlank = dataRows.isEmpty ? 30 : 10;
      final totalRowsToEmit = dataRows.length + writeBlank;
      for (var rIdx = 0; rIdx < totalRowsToEmit; rIdx++) {
        final xlRow = 4 + rIdx;
        final vals = rIdx < dataRows.length ? dataRows[rIdx] : const <String>[];
        buf.writeln('<row r="$xlRow">');
        for (var c = 0; c < def.cols.length; c++) {
          final col = def.cols[c];
          final ref = '${XlsxEngine.colLetters(c + 1)}$xlRow';
          final raw = c < vals.length ? vals[c] : '';
          final st = col.kind == ExcelColKind.mandatory
              ? (col.isNumeric ? 6 : 2)
              : (col.isNumeric ? 7 : 3);
          if (raw.isEmpty) {
            buf.writeln('<c r="$ref" s="$st"/>');
          } else if (col.isNumeric && double.tryParse(raw) != null) {
            buf.writeln('<c r="$ref" s="$st"><v>$raw</v></c>');
          } else {
            buf.writeln('<c r="$ref" s="$st" t="inlineStr"><is><t xml:space="preserve">${_esc(XlsxEngine.sanitizeForExport(raw))}</t></is></c>');
          }
        }
        buf.writeln('</row>');
      }

      buf.writeln('</sheetData>');
      // AutoFilter covers ENTIRE 5,000-row table range!
      buf.writeln('<autoFilter ref="A3:$lastCol$lastRow"/>');

      // Dropdown validations across ALL 5,000 rows!
      final dvCols = <int>[];
      for (var c = 0; c < def.cols.length; c++) {
        if (def.cols[c].dropdownValues != null && def.cols[c].dropdownValues!.isNotEmpty) {
          dvCols.add(c);
        }
      }
      if (dvCols.isNotEmpty) {
        buf.writeln('<dataValidations count="${dvCols.length}">');
        for (final c in dvCols) {
          final letter = XlsxEngine.colLetters(c + 1);
          final vals = def.cols[c].dropdownValues!;
          final listStr = '"${vals.join(',').replaceAll('"', '')}"';
          buf.writeln(
            '<dataValidation type="list" allowBlank="1" showInputMessage="1" showErrorMessage="1" sqref="${letter}4:${letter}$lastRow">'
            '<formula1>${_esc(listStr)}</formula1>'
            '</dataValidation>',
          );
        }
        buf.writeln('</dataValidations>');
      }
      buf.writeln('</worksheet>');
      addXml('xl/worksheets/sheet${i + 1}.xml', buf.toString());
    }

    // Hidden `_Validation_Lists` sheet
    addXml(
      'xl/worksheets/sheet$totalSheets.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
      '<row r="1"><c r="A1" t="inlineStr"><is><t>Cutting Business Unit</t></is></c></row>'
      '<row r="2"><c r="A2" t="inlineStr"><is><t>Fabrication Business Unit</t></is></c></row>'
      '<row r="3"><c r="A3" t="inlineStr"><is><t>Bending Business Unit</t></is></c></row>'
      '<row r="4"><c r="A4" t="inlineStr"><is><t>Powder Business Unit</t></is></c></row>'
      '<row r="5"><c r="A5" t="inlineStr"><is><t>Machining Business Unit</t></is></c></row>'
      '</sheetData></worksheet>',
    );

    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _normDateIso(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(s);
    if (m != null) {
      return '${m.group(3)!}-${m.group(2)!.padLeft(2, '0')}-${m.group(1)!.padLeft(2, '0')}';
    }
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ? s : '';
  }

  /// Validate a parsed 5-sheet workbook & build atomic RPC payload for `fn_commit_simple_workbook`.
  static SimpleValidationResult validate({
    required ParsedWorkbook workbook,
    required Stage3MasterState existing,
    required String filename,
  }) {
    final issues = <SimpleSheetIssue>[];
    final knownBUs = {for (final b in kApprovedBusinessUnits) b.toLowerCase()};
    final existingEmps = {for (final e in existing.employees) (e['employee_code'] ?? '').toString()};
    final existingMachs = {for (final m in existing.machines) (m['machine_name'] ?? '').toString().toLowerCase(), for (final m in existing.machines) (m['machine_number'] ?? '').toString().toLowerCase()};
    final existingCusts = {for (final c in existing.customers) (c['name'] ?? '').toString().toLowerCase().trim()};
    final existingParts = {for (final p in existing.parts) (p['part_number'] ?? '').toString().trim()};

    final validParts = {...existingParts};
    final validMachs = {...existingMachs};
    final validPartOps = <String>{
      for (final po in existing.partOperations)
        '${existing.partNumberById(po['part_id'] as String?)}|${existing.operationNameById(po['operation_id'] as String?).toLowerCase()}',
    };

    List<({int rowNo, List<String> vals})> rowsOf(String name) {
      final sh = workbook.sheetByName(name);
      if (sh == null) return const [];
      final out = <({int rowNo, List<String> vals})>[];
      // Header sits at Row 3 (or Row 1 if custom)
      final start = sh.rows.length > 2 && sh.rows[2].any((c) => c.contains('*') || c.toLowerCase().contains('name')) ? 3 : 1;
      for (var i = start; i < sh.rows.length; i++) {
        if (sh.rows[i].any((c) => c.trim().isNotEmpty)) {
          out.add((rowNo: i + 1, vals: sh.rows[i]));
        }
      }
      return out;
    }

    String col(List<String> r, int i) => i < r.length ? r[i].trim() : '';

    var newEmp = 0, newMach = 0, newCust = 0, newPart = 0, newOp = 0, newRate = 0, newFpi = 0, upd = 0;
    final outEmp = <Map<String, dynamic>>[];
    final outMach = <Map<String, dynamic>>[];
    final outPart = <Map<String, dynamic>>[];
    final outOps = <Map<String, dynamic>>[];
    final outFpi = <Map<String, dynamic>>[];
    final seenCust = <String>{};

    // 1. Employees
    final seenEmp = <String>{};
    for (final r in rowsOf('01_Employees')) {
      final code = col(r.vals, 0);
      final name = col(r.vals, 1);
      final bu = col(r.vals, 4);
      if (code.isEmpty || name.isEmpty) {
        issues.add(SimpleSheetIssue(sheet: '01_Employees', row: r.rowNo, column: code.isEmpty ? 'Employee Code' : 'Employee Name', value: '', problem: 'Mandatory field is blank.', suggestion: 'Enter both Employee Code and Name.'));
        continue;
      }
      if (!seenEmp.add(code)) {
        issues.add(SimpleSheetIssue(sheet: '01_Employees', row: r.rowNo, column: 'Employee Code', value: code, problem: 'Duplicate Employee Code in Excel.', suggestion: 'Keep only one row per Employee Code.'));
        continue;
      }
      if (bu.isNotEmpty && !knownBUs.contains(bu.toLowerCase())) {
        issues.add(SimpleSheetIssue(sheet: '01_Employees', row: r.rowNo, column: 'Business Unit', value: bu, problem: 'Unknown Business Unit.', suggestion: 'Choose one of the 5 approved Business Units.'));
        continue;
      }
      if (!existingEmps.contains(code)) {
        newEmp++;
      } else {
        upd++;
      }
      outEmp.add({
        'employee_code': code,
        'employee_name': name,
        'category': col(r.vals, 2),
        'contractor_name': col(r.vals, 3),
        'business_unit': bu,
        'status': col(r.vals, 5).isEmpty ? 'Active' : col(r.vals, 5),
      });
    }

    // 2. Machines
    for (final r in rowsOf('02_Machines')) {
      final bu = col(r.vals, 0);
      final mName = col(r.vals, 1);
      final mCode = col(r.vals, 2);
      if (!knownBUs.contains(bu.toLowerCase())) {
        issues.add(SimpleSheetIssue(sheet: '02_Machines', row: r.rowNo, column: 'Business Unit', value: bu, problem: 'Unknown Business Unit.', suggestion: 'Select one of the 5 approved Business Units.'));
        continue;
      }
      if (mName.isEmpty) {
        issues.add(SimpleSheetIssue(sheet: '02_Machines', row: r.rowNo, column: 'Machine Name', value: '', problem: 'Machine Name is mandatory.', suggestion: 'Enter a machine name (e.g. CNC-01).'));
        continue;
      }
      if (!existingMachs.contains(mName.toLowerCase()) && (mCode.isEmpty || !existingMachs.contains(mCode.toLowerCase()))) {
        newMach++;
      }
      validMachs.add(mName.toLowerCase());
      if (mCode.isNotEmpty) validMachs.add(mCode.toLowerCase());
      outMach.add({
        'business_unit': bu,
        'machine_name': mName,
        'machine_code': mCode,
        'machine_type': col(r.vals, 3),
        'status': col(r.vals, 4).isEmpty ? 'Active' : col(r.vals, 4),
      });
    }

    // 3. Parts
    final seenPart = <String>{};
    for (final r in rowsOf('03_Parts')) {
      final cust = col(r.vals, 0);
      final pn = col(r.vals, 1);
      final pname = col(r.vals, 2);
      if (cust.isEmpty || pn.isEmpty || pname.isEmpty) {
        issues.add(SimpleSheetIssue(sheet: '03_Parts', row: r.rowNo, column: cust.isEmpty ? 'Customer Name' : (pn.isEmpty ? 'Part Number' : 'Part Name'), value: '', problem: 'Mandatory part field is blank.', suggestion: 'Enter Customer Name, Part Number, and Part Name.'));
        continue;
      }
      if (!seenPart.add(pn)) {
        issues.add(SimpleSheetIssue(sheet: '03_Parts', row: r.rowNo, column: 'Part Number', value: pn, problem: 'Duplicate Part Number in workbook.', suggestion: 'Keep one row per Part Number.'));
        continue;
      }
      if (!existingCusts.contains(cust.toLowerCase()) && seenCust.add(cust.toLowerCase())) {
        newCust++;
      }
      if (!existingParts.contains(pn)) {
        newPart++;
      }
      validParts.add(pn);
      outPart.add({
        'customer_name': cust,
        'part_number': pn,
        'part_name': pname,
        'drawing_number': col(r.vals, 3),
        'drawing_revision': col(r.vals, 4),
        'material_grade': col(r.vals, 5),
        'thickness_mm': col(r.vals, 6),
        'part_weight_kg': col(r.vals, 7),
        'drawing_filename': col(r.vals, 8),
        'remarks': col(r.vals, 9),
        'status': col(r.vals, 10).isEmpty ? 'Active' : col(r.vals, 10),
      });
    }

    // 4. Operations & Piece Rates
    for (final r in rowsOf('04_Operations_Rates')) {
      final pn = col(r.vals, 1);
      final bu = col(r.vals, 2);
      final opName = col(r.vals, 4);
      final mach = col(r.vals, 5);
      final rateStr = col(r.vals, 6);
      final rate = double.tryParse(rateStr.replaceAll(',', ''));

      if (!validParts.contains(pn)) {
        issues.add(SimpleSheetIssue(sheet: '04_Operations_Rates', row: r.rowNo, column: 'Part Number', value: pn, problem: 'Unknown Part Number.', suggestion: 'Add this part in 03_Parts first.'));
        continue;
      }
      if (!knownBUs.contains(bu.toLowerCase())) {
        issues.add(SimpleSheetIssue(sheet: '04_Operations_Rates', row: r.rowNo, column: 'Business Unit', value: bu, problem: 'Unknown Business Unit.', suggestion: 'Select one of the 5 approved Business Units.'));
        continue;
      }
      if (opName.isEmpty) {
        issues.add(SimpleSheetIssue(sheet: '04_Operations_Rates', row: r.rowNo, column: 'Operation Name', value: '', problem: 'Operation Name is required.', suggestion: 'Enter process/operation name (e.g. CNC Turning).'));
        continue;
      }
      if (mach.isNotEmpty && !validMachs.contains(mach.toLowerCase())) {
        issues.add(SimpleSheetIssue(sheet: '04_Operations_Rates', row: r.rowNo, column: 'Machine Name', value: mach, problem: 'Unknown Machine Name.', suggestion: 'Add machine in 02_Machines or leave blank for all eligible.'));
        continue;
      }
      if (rateStr.isNotEmpty && (rate == null || rate <= 0)) {
        issues.add(SimpleSheetIssue(sheet: '04_Operations_Rates', row: r.rowNo, column: 'Rate Per Nos', value: rateStr, problem: 'Piece rate must be greater than zero.', suggestion: 'Enter a positive INR decimal rate (e.g. 4.50).'));
        continue;
      }
      final key = '$pn|${opName.toLowerCase()}';
      if (validPartOps.add(key)) newOp++;
      if (rate != null && rate > 0) newRate++;
      outOps.add({
        'customer_name': col(r.vals, 0),
        'part_number': pn,
        'business_unit': bu,
        'sequence_no': col(r.vals, 3).isEmpty ? '10' : col(r.vals, 3),
        'operation_name': opName,
        'machine_name': mach,
        'rate_per_piece': rate != null ? rate.toStringAsFixed(4) : '',
        'effective_from': _normDateIso(col(r.vals, 7)),
        'status': col(r.vals, 8).isEmpty ? 'Active' : col(r.vals, 8),
      });
    }

    // 5. Simple FPI Dimensions
    for (final r in rowsOf('05_FPI')) {
      final pn = col(r.vals, 1);
      final opName = col(r.vals, 2);
      final dim = col(r.vals, 4);
      final minStr = col(r.vals, 5);
      final maxStr = col(r.vals, 6);
      final type = col(r.vals, 8).isEmpty ? 'Numerical' : col(r.vals, 8);
      if (!validPartOps.contains('$pn|${opName.toLowerCase()}')) {
        issues.add(SimpleSheetIssue(sheet: '05_FPI', row: r.rowNo, column: 'Part / Operation', value: '$pn / $opName', problem: 'Part-Operation not found.', suggestion: 'Add matching row in 04_Operations_Rates first.'));
        continue;
      }
      if (dim.isEmpty) {
        issues.add(SimpleSheetIssue(sheet: '05_FPI', row: r.rowNo, column: 'Dimension Name', value: '', problem: 'Dimension Name is required.', suggestion: 'Enter dimension name (e.g. Bore Diameter).'));
        continue;
      }
      final mn = double.tryParse(minStr);
      final mx = double.tryParse(maxStr);
      if (type.toLowerCase().startsWith('num') && mn != null && mx != null && mn > mx) {
        issues.add(SimpleSheetIssue(sheet: '05_FPI', row: r.rowNo, column: 'Minimum / Maximum', value: '$mn > $mx', problem: 'Minimum exceeds Maximum.', suggestion: 'Ensure Minimum <= Maximum.'));
        continue;
      }
      newFpi++;
      outFpi.add({
        'customer_name': col(r.vals, 0),
        'part_number': pn,
        'operation_name': opName,
        'sr_no': col(r.vals, 3).isEmpty ? '$newFpi' : col(r.vals, 3),
        'dimension_name': dim,
        'min_limit': minStr,
        'max_limit': maxStr,
        'unit': col(r.vals, 7),
        'inspection_type': type,
        'drawing_filename': col(r.vals, 9),
      });
    }

    final totalRows = outEmp.length + outMach.length + outPart.length + outOps.length + outFpi.length;
    return SimpleValidationResult(
      totalRows: totalRows,
      parseTimeMs: workbook.parseTimeMs,
      newEmployees: newEmp,
      newMachines: newMach,
      newCustomers: newCust,
      newParts: newPart,
      newOperations: newOp,
      newRates: newRate,
      newFpiParams: newFpi,
      updates: upd,
      issues: issues,
      payload: {
        'filename': filename,
        'workbook_version': '2.0-simple',
        'worksheets_processed': sheetNames,
        'total_rows': totalRows,
        'employees': outEmp,
        'machines': outMach,
        'parts': outPart,
        'operations_rates': outOps,
        'fpi_rows': outFpi,
      },
    );
  }
}
