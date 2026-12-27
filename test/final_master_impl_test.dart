import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/features/masters/employee_photo_helper.dart';
import 'package:vmipl_protrack/features/masters/final_master_excel.dart';
import 'package:vmipl_protrack/features/masters/master_data_service.dart';
import 'package:vmipl_protrack/features/masters/xlsx_engine.dart';

void main() {
  group('Final 7-sheet Excel — optional BU, multi-machine, All Plant Locations', () {
    test('blank template accepts 0 demo rows and preserves 7 exact visible sheets', () {
      final bytes = FinalSevenSheetExcel.buildBlankTemplate();
      final parsed = XlsxEngine.parseXlsx(bytes);
      expect(parsed.sheetNames, [
        'Employees',
        'Machines',
        'Parts',
        'Operations_Rates',
        'FPI',
        'Management_Users',
        'Rejection_Reasons',
      ]);
      for (final sh in parsed.sheets) {
        final nonEmpty = sh.rows.skip(1).where((r) => r.any((c) => c.trim().isNotEmpty));
        expect(nonEmpty, isEmpty);
      }
    });

    test('sample workbook with unassigned employee & multi-machine CNC-S01,CNC-S02 validates cleanly', () {
      final bytes = FinalSevenSheetExcel.buildSampleWorkbook();
      final parsed = XlsxEngine.parseXlsx(bytes);
      final res = FinalSevenSheetExcel.validate(
        workbook: parsed,
        existing: const Stage3MasterState(),
        filename: 'VMI_ProTrack_Master_Sample.xlsx',
      );
      expect(res.issues, isEmpty);
      expect(res.canImport, isTrue);
      final ops = res.payload['operations_rates'] as List;
      expect(ops.first['machine_name'], 'CNC-S01,CNC-S02');
      final emps = res.payload['employees'] as List;
      expect(emps.any((e) => (e['business_unit'] as String).isEmpty), isTrue);
      expect((res.payload['rejection_reasons'] as List).length, 2);
    });

    test('invalid machine code inside comma-separated list is rejected', () {
      final bad = XlsxEngine.buildWorkbook([
        const ExcelSheetData(
          name: 'Machines',
          columns: [
            ExcelColumnSpec(header: 'Machine Code', key: 'code'),
            ExcelColumnSpec(header: 'Machine Name', key: 'name'),
            ExcelColumnSpec(header: 'Business Unit', key: 'bu'),
            ExcelColumnSpec(header: 'Status', key: 'st'),
          ],
          rows: [
            ['CNC-01', 'CNC 01', 'Machining Business Unit', 'Active'],
          ],
          blankInputRows: 0,
        ),
        const ExcelSheetData(
          name: 'Parts',
          columns: [
            ExcelColumnSpec(header: 'Customer Name', key: 'c'),
            ExcelColumnSpec(header: 'Part Number', key: 'p'),
            ExcelColumnSpec(header: 'Part Name', key: 'n'),
            ExcelColumnSpec(header: 'Business Unit', key: 'b'),
          ],
          rows: [
            ['OEM', 'P-001', 'Part One', 'Machining Business Unit'],
          ],
          blankInputRows: 0,
        ),
        const ExcelSheetData(
          name: 'Operations_Rates',
          columns: [
            ExcelColumnSpec(header: 'Part Number', key: 'p'),
            ExcelColumnSpec(header: 'Business Unit', key: 'b'),
            ExcelColumnSpec(header: 'Operation Name', key: 'o'),
            ExcelColumnSpec(header: 'Seq', key: 's'),
            ExcelColumnSpec(header: 'Eligible Machine Codes', key: 'm'),
            ExcelColumnSpec(header: 'Piece Rate', key: 'r'),
            ExcelColumnSpec(header: 'Effective From', key: 'e'),
            ExcelColumnSpec(header: 'Status', key: 'st'),
          ],
          rows: [
            ['P-001', 'Machining Business Unit', 'CNC Turning', '10', 'CNC-01,MISSING-99', '4.50', '2026-12-27', 'Active'],
          ],
          blankInputRows: 0,
        ),
      ]);
      final res = FinalSevenSheetExcel.validate(
        workbook: XlsxEngine.parseXlsx(bad),
        existing: const Stage3MasterState(),
        filename: 'bad.xlsx',
      );
      expect(res.canImport, isFalse);
      expect(res.issues.any((i) => i.value.contains('MISSING-99')), isTrue);
    });

    test('contract employee without contractor name is allowed and remains unassigned', () {
      final ok = XlsxEngine.buildWorkbook([
        const ExcelSheetData(
          name: 'Employees',
          columns: [
            ExcelColumnSpec(header: 'Code', key: 'c'),
            ExcelColumnSpec(header: 'Name', key: 'n'),
            ExcelColumnSpec(header: 'BU', key: 'b'),
            ExcelColumnSpec(header: 'Type', key: 't'),
            ExcelColumnSpec(header: 'Contractor', key: 'co'),
            ExcelColumnSpec(header: 'Status', key: 's'),
          ],
          rows: [
            ['005', 'Contract Emp', '', 'Contract', '', 'Active'],
          ],
          blankInputRows: 0,
        ),
      ]);
      final res = FinalSevenSheetExcel.validate(
        workbook: XlsxEngine.parseXlsx(ok),
        existing: const Stage3MasterState(),
        filename: 'unassigned_contract_emp.xlsx',
      );
      expect(res.canImport, isTrue);
      expect(res.issues, isEmpty);
      final emps = (res.payload['employees'] as List).cast<Map<String, dynamic>>();
      expect(emps.single['contractor_name'], '');
      expect(emps.single['business_unit'], '');
    });
  });

  group('Employee profile photo validation (<= 150 KB, WebP/JPEG magic)', () {
    test('rejects spoofed text bytes, PNG header, and oversized images', () {
      expect(isValidEmployeePhotoBytes(Uint8List.fromList('fake jpeg data'.codeUnits)), isFalse);
      // PNG magic header should be rejected (only WebP/JPEG allowed)
      expect(isValidEmployeePhotoBytes(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0])), isFalse);
      // Oversized JPEG (> 150 KB)
      final big = Uint8List(153601);
      big[0] = 0xFF;
      big[1] = 0xD8;
      big[2] = 0xFF;
      expect(isValidEmployeePhotoBytes(big), isFalse);
    });

    test('accepts valid compact JPEG and WebP headers', () {
      final jpg = Uint8List(1024);
      jpg[0] = 0xFF;
      jpg[1] = 0xD8;
      jpg[2] = 0xFF;
      expect(isValidEmployeePhotoBytes(jpg), isTrue);

      final webp = Uint8List(1024);
      webp.setRange(0, 4, 'RIFF'.codeUnits);
      webp.setRange(8, 12, 'WEBP'.codeUnits);
      expect(isValidEmployeePhotoBytes(webp), isTrue);
    });
  });
}
