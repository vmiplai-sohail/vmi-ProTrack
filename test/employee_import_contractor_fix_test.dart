import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/features/masters/final_master_excel.dart';
import 'package:vmipl_protrack/features/masters/master_data_service.dart';
import 'package:vmipl_protrack/features/masters/simple_master_excel.dart';
import 'package:vmipl_protrack/features/masters/xlsx_engine.dart';

Stage3MasterState _masterState() => const Stage3MasterState(
      businessUnits: [
        {'id': 'bu-mach', 'code': 'MAC', 'name': 'Machining Business Unit', 'is_active': true},
        {'id': 'bu-cut', 'code': 'CUT', 'name': 'Cutting Business Unit', 'is_active': false},
      ],
      contractors: [
        {'id': 'c-1', 'code': 'CONT-001', 'name': 'Sample Workforce LLP', 'is_active': true},
      ],
    );

List<List<String>> _synthetic77Rows() => List.generate(77, (i) {
      final code = '${100 + i}';
      final bu = i < 2 ? 'Machining Business Unit' : '';
      return [code, 'Synthetic Operator ${i + 1}', 'Contract', '', bu, 'Operator', 'Active'];
    });

void main() {
  group('Employee import — optional contractor & optional BU (77-row synthetic fixture)', () {
    test('SimpleMasterExcel accepts 77 Contract rows (2 BU assigned, 75 BU pending, 77 contractor pending)', () {
      final xlsx = XlsxEngine.buildWorkbook([
        ExcelSheetData(
          name: 'Employees',
          columns: const [
            ExcelColumnSpec(header: 'Employee Code *', key: 'employee_code'),
            ExcelColumnSpec(header: 'Full Name *', key: 'full_name'),
            ExcelColumnSpec(header: 'Employment Type (Direct/Contract) *', key: 'employment_type'),
            ExcelColumnSpec(header: 'Contractor Code', key: 'contractor_code'),
            ExcelColumnSpec(header: 'Business Unit *', key: 'business_unit'),
            ExcelColumnSpec(header: 'Designation', key: 'designation'),
            ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status'),
          ],
          rows: _synthetic77Rows(),
          blankInputRows: 0,
        ),
      ]);
      final parsed = XlsxEngine.parseXlsx(xlsx);
      final res = SimpleMasterExcel.parseAndValidate(
        masterKey: 'employee',
        workbook: parsed,
        master: _masterState(),
      );
      expect(res.errors, isEmpty);
      expect(res.payloads.length, 77);
      final contrPending = res.payloads.where((p) => p['contractor_id'] == null).length;
      final buAssigned = res.payloads.where((p) => p['default_bu_id'] != null).length;
      final buPending = res.payloads.where((p) => p['default_bu_id'] == null).length;
      expect(contrPending, 77);
      expect(buAssigned, 2);
      expect(buPending, 75);
    });

    test('FinalSevenSheetExcel accepts Employee List.xlsx format directly with 0 errors', () {
      final xlsx = XlsxEngine.buildWorkbook([
        ExcelSheetData(
          name: 'Employees',
          columns: const [
            ExcelColumnSpec(header: 'Employee Code *', key: 'employee_code'),
            ExcelColumnSpec(header: 'Full Name *', key: 'full_name'),
            ExcelColumnSpec(header: 'Employment Type (Direct/Contract) *', key: 'employment_type'),
            ExcelColumnSpec(header: 'Contractor Code', key: 'contractor_code'),
            ExcelColumnSpec(header: 'Business Unit *', key: 'business_unit'),
            ExcelColumnSpec(header: 'Designation', key: 'designation'),
            ExcelColumnSpec(header: 'Status (Active/Inactive)', key: 'status'),
          ],
          rows: _synthetic77Rows(),
          blankInputRows: 0,
        ),
      ]);
      final res = FinalSevenSheetExcel.validate(
        workbook: XlsxEngine.parseXlsx(xlsx),
        existing: _masterState(),
        filename: 'Employee List.xlsx',
      );
      expect(res.issues, isEmpty);
      expect(res.canImport, isTrue);
      expect(res.newCount, 77);
      expect(res.duplicateCount, 0);
      final emps = (res.payload['employees'] as List).cast<Map<String, dynamic>>();
      expect(emps.where((e) => (e['business_unit'] as String).isNotEmpty).length, 2);
      expect(emps.where((e) => (e['business_unit'] as String).isEmpty).length, 75);
      expect(emps.where((e) => (e['contractor_code'] as String).isEmpty).length, 77);
    });

    test('populated unknown contractor IS still rejected cleanly', () {
      final xlsx = XlsxEngine.buildWorkbook([
        const ExcelSheetData(
          name: 'Employees',
          columns: [
            ExcelColumnSpec(header: 'Employee Code', key: 'employee_code'),
            ExcelColumnSpec(header: 'Full Name', key: 'full_name'),
            ExcelColumnSpec(header: 'Employment Type', key: 'employment_type'),
            ExcelColumnSpec(header: 'Contractor Code', key: 'contractor_code'),
            ExcelColumnSpec(header: 'Business Unit', key: 'business_unit'),
            ExcelColumnSpec(header: 'Designation', key: 'designation'),
            ExcelColumnSpec(header: 'Status', key: 'status'),
          ],
          rows: [
            ['004', 'Test Emp', 'Contract', 'MISSING-CONT', '', 'Operator', 'Active'],
          ],
          blankInputRows: 0,
        ),
      ]);
      final res = SimpleMasterExcel.parseAndValidate(
        masterKey: 'employee',
        workbook: XlsxEngine.parseXlsx(xlsx),
        master: _masterState(),
      );
      expect(res.errors.length, 1);
      expect(res.errors.first, contains('MISSING-CONT'));
    });

    test('duplicate employee code is rejected and leading zeros are preserved', () {
      final xlsx = XlsxEngine.buildWorkbook([
        const ExcelSheetData(
          name: 'Employees',
          columns: [
            ExcelColumnSpec(header: 'Employee Code', key: 'employee_code'),
            ExcelColumnSpec(header: 'Full Name', key: 'full_name'),
            ExcelColumnSpec(header: 'Employment Type', key: 'employment_type'),
            ExcelColumnSpec(header: 'Contractor Code', key: 'contractor_code'),
            ExcelColumnSpec(header: 'Business Unit', key: 'business_unit'),
            ExcelColumnSpec(header: 'Designation', key: 'designation'),
            ExcelColumnSpec(header: 'Status', key: 'status'),
          ],
          rows: [
            ['004', 'Op A', 'Contract', '', '', 'Operator', 'Active'],
            ['004', 'Op B', 'Contract', '', '', 'Operator', 'Active'],
          ],
          blankInputRows: 0,
        ),
      ]);
      final res = SimpleMasterExcel.parseAndValidate(
        masterKey: 'employee',
        workbook: XlsxEngine.parseXlsx(xlsx),
        master: _masterState(),
      );
      expect(res.payloads.length, 1);
      expect(res.payloads.first['employee_code'], '004');
      expect(res.errors.first, contains('Duplicate'));
    });
  });
}
