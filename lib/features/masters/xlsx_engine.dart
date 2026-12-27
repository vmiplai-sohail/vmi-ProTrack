/// Pure-Dart OOXML (.xlsx) styled generator and fast parser (+ CSV support).
///
/// Zero paid licenses, zero VBA macros, zero formula execution.
/// Preserves leading zeros (`0001`, `70008731AA`) as explicit text cells,
/// applies Navy headers, Yellow mandatory input cells, White optional cells,
/// Grey reference cells, frozen panes, auto-filters, clickable sheet links,
/// dropdown validations, and formula-injection sanitization on export.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

enum ExcelColKind { mandatory, optional, conditional, systemRef }

class ExcelColumnSpec {
  const ExcelColumnSpec({
    required this.header,
    required this.key,
    this.kind = ExcelColKind.optional,
    this.width = 18,
    this.format = 'Text',
    this.description = '',
    this.example = '',
    this.refSheet = '',
    this.validation = '',
    this.dropdownValues,
    this.isNumeric = false,
  });

  final String header;
  final String key;
  final ExcelColKind kind;
  final double width;
  final String format;
  final String description;
  final String example;
  final String refSheet;
  final String validation;
  final List<String>? dropdownValues;
  final bool isNumeric;
}

class ExcelSheetData {
  const ExcelSheetData({
    required this.name,
    required this.columns,
    this.rows = const [],
    this.hyperlinksByCell = const {},
    this.freezeTopRow = true,
    this.blankInputRows = 25,
    this.validationRows = 500,
    this.bannerTitle,
    this.bannerSubtitle,
  });

  final String name;
  final List<ExcelColumnSpec> columns;
  final List<List<String>> rows;
  /// Map of e.g. `B5` -> target sheet name (e.g. `01_Business_Units`)
  final Map<String, String> hyperlinksByCell;
  final bool freezeTopRow;
  final int blankInputRows;
  /// Number of data rows below header covered by dropdown DataValidations.
  final int validationRows;
  final String? bannerTitle;
  final String? bannerSubtitle;
}

class ParsedCell {
  const ParsedCell(this.value, {this.isFormula = false});
  final String value;
  final bool isFormula;
}

class ParsedSheet {
  const ParsedSheet({
    required this.name,
    required this.rows,
    this.formulaCells = const [],
  });

  final String name;
  final List<List<String>> rows;
  /// `(row1Based, col1Based)` coordinates containing Excel formulas.
  final List<({int row, int col, String formula})> formulaCells;
}

class ParsedWorkbook {
  const ParsedWorkbook({
    required this.sheets,
    this.detectedVersion,
    this.parseTimeMs = 0,
  });

  final List<ParsedSheet> sheets;
  final String? detectedVersion;
  final int parseTimeMs;

  ParsedSheet? sheetByName(String name) {
    final target = name.toLowerCase().trim();
    for (final s in sheets) {
      if (s.name.toLowerCase().trim() == target) return s;
    }
    return null;
  }

  List<String> get sheetNames => sheets.map((s) => s.name).toList();
}

class XlsxEngine {
  const XlsxEngine._();

  /// Defend against spreadsheet formula injection on export (OWASP CSV/XLSX).
  static String sanitizeForExport(String raw) {
    if (raw.isEmpty) return raw;
    final first = raw[0];
    if (first == '=' ||
        first == '+' ||
        first == '-' ||
        first == '@' ||
        first == '\t' ||
        first == '\r') {
      // Allow legitimate negative numbers like "-0.10" for tolerances!
      if (first == '-' && double.tryParse(raw) != null) return raw;
      return "'$raw";
    }
    return raw;
  }

  static String _xmlEsc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String colLetters(int col1Based) {
    var n = col1Based;
    final buf = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      buf.writeCharCode(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return buf.toString().split('').reversed.join();
  }

  static int colIndexFromRef(String cellRef) {
    var col = 0;
    for (var i = 0; i < cellRef.length; i++) {
      final code = cellRef.codeUnitAt(i);
      if (code >= 65 && code <= 90) {
        col = col * 26 + (code - 64);
      } else if (code >= 97 && code <= 122) {
        col = col * 26 + (code - 96);
      } else {
        break;
      }
    }
    return col;
  }

  static int rowIndexFromRef(String cellRef) {
    final digits = cellRef.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digits) ?? 1;
  }

  /// Build a complete styled `.xlsx` workbook in memory.
  static Uint8List buildWorkbook(List<ExcelSheetData> sheets) {
    final archive = Archive();

    void addXml(String path, String xml) {
      final bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    // 1. [Content_Types].xml
    final ct = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln(
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
      ..writeln(
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
      ..writeln('<Default Extension="xml" ContentType="application/xml"/>')
      ..writeln(
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>')
      ..writeln(
          '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
    for (var i = 0; i < sheets.length; i++) {
      ct.writeln(
          '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    }
    ct.writeln('</Types>');
    addXml('[Content_Types].xml', ct.toString());

    // 2. _rels/.rels
    addXml(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>',
    );

    // 3. xl/workbook.xml
    final wb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln(
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
      ..writeln('<sheets>');
    for (var i = 0; i < sheets.length; i++) {
      final safeName = _xmlEsc(
        sheets[i].name.length > 31
            ? sheets[i].name.substring(0, 31)
            : sheets[i].name,
      );
      wb.writeln(
          '<sheet name="$safeName" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    }
    wb.writeln('</sheets></workbook>');
    addXml('xl/workbook.xml', wb.toString());

    // 4. xl/_rels/workbook.xml.rels
    final wbr = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln(
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (var i = 0; i < sheets.length; i++) {
      wbr.writeln(
          '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>');
    }
    wbr.writeln(
        '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
    wbr.writeln('</Relationships>');
    addXml('xl/_rels/workbook.xml.rels', wbr.toString());

    // 5. xl/styles.xml
    // Style indexes:
    //  0 = default
    //  1 = Navy header bold white text (wrap, centered-left)
    //  2 = Light yellow mandatory input cell (TEXT @ format, thin border)
    //  3 = White optional input cell (TEXT @ format, thin border)
    //  4 = Soft grey system/ref cell (thin border)
    //  5 = Title banner (large Navy bold)
    //  6 = Subtitle banner (light blue bg)
    //  7 = Hyperlink blue underlined text
    //  8 = Yellow mandatory numeric cell
    //  9 = White optional numeric cell
    addXml('xl/styles.xml', _stylesXml());

    // 6. Worksheets
    for (var i = 0; i < sheets.length; i++) {
      addXml('xl/worksheets/sheet${i + 1}.xml', _sheetXml(sheets[i]));
    }

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static String _stylesXml() => '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <numFmts count="2">
    <numFmt numFmtId="164" formatCode="@"/>
    <numFmt numFmtId="165" formatCode="#,##0.0000"/>
  </numFmts>
  <fonts count="5">
    <font><sz val="10"/><name val="Calibri"/><color rgb="FF0F172A"/></font>
    <font><b/><sz val="10"/><name val="Calibri"/><color rgb="FFFFFFFF"/></font>
    <font><b/><sz val="14"/><name val="Calibri"/><color rgb="FFFFFFFF"/></font>
    <font><b/><sz val="10"/><name val="Calibri"/><color rgb="FF0F2942"/></font>
    <font><u/><sz val="10"/><name val="Calibri"/><color rgb="FF1D4ED8"/></font>
  </fonts>
  <fills count="6">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF0F2942"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFFF9C4"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFEEF2F6"/></patternFill></fill>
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
  <cellXfs count="10">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="164" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>
    <xf numFmtId="164" fontId="0" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="164" fontId="0" fillId="4" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="4" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="165" fontId="0" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
  </cellXfs>
</styleSheet>
''';

  static String _sheetXml(ExcelSheetData s) {
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln(
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');

    final headerRowIdx = (s.bannerTitle != null ? 2 : 0) + 1;
    if (s.freezeTopRow && s.columns.isNotEmpty) {
      buf.writeln(
          '<sheetViews><sheetView workbookViewId="0">'
          '<pane ySplit="$headerRowIdx" topLeftCell="A${headerRowIdx + 1}" activePane="bottomLeft" state="frozen"/>'
          '</sheetView></sheetViews>');
    }

    if (s.columns.isNotEmpty) {
      buf.writeln('<cols>');
      for (var c = 0; c < s.columns.length; c++) {
        final w = s.columns[c].width;
        buf.writeln(
            '<col min="${c + 1}" max="${c + 1}" width="$w" customWidth="1"/>');
      }
      buf.writeln('</cols>');
    }

    buf.writeln('<sheetData>');
    var r = 1;

    if (s.bannerTitle != null) {
      buf.writeln('<row r="$r" ht="26" customHeight="1">');
      for (var c = 0; c < s.columns.length; c++) {
        final ref = '${colLetters(c + 1)}$r';
        if (c == 0) {
          buf.writeln(
              '<c r="$ref" s="5" t="inlineStr"><is><t>${_xmlEsc(s.bannerTitle!)}</t></is></c>');
        } else {
          buf.writeln('<c r="$ref" s="5"/>');
        }
      }
      buf.writeln('</row>');
      r++;

      buf.writeln('<row r="$r" ht="20" customHeight="1">');
      for (var c = 0; c < s.columns.length; c++) {
        final ref = '${colLetters(c + 1)}$r';
        if (c == 0) {
          buf.writeln(
              '<c r="$ref" s="6" t="inlineStr"><is><t>${_xmlEsc(s.bannerSubtitle ?? '')}</t></is></c>');
        } else {
          buf.writeln('<c r="$ref" s="6"/>');
        }
      }
      buf.writeln('</row>');
      r++;
    }

    // Header row
    final hdrRow = r;
    buf.writeln('<row r="$r" ht="26" customHeight="1">');
    for (var c = 0; c < s.columns.length; c++) {
      final col = s.columns[c];
      final mark = col.kind == ExcelColKind.mandatory ? ' *' : '';
      final ref = '${colLetters(c + 1)}$r';
      buf.writeln(
          '<c r="$ref" s="1" t="inlineStr"><is><t>${_xmlEsc('${col.header}$mark')}</t></is></c>');
    }
    buf.writeln('</row>');
    r++;

    // Data rows + optional formatted blank input rows
    final totalDataRows =
        s.rows.length > s.blankInputRows ? s.rows.length : s.rows.length + s.blankInputRows;
    for (var i = 0; i < totalDataRows; i++) {
      final vals = i < s.rows.length ? s.rows[i] : const <String>[];
      buf.writeln('<row r="$r">');
      for (var c = 0; c < s.columns.length; c++) {
        final col = s.columns[c];
        final ref = '${colLetters(c + 1)}$r';
        final raw = c < vals.length ? vals[c] : '';
        final isLink = s.hyperlinksByCell.containsKey(ref);
        final style = isLink
            ? 7
            : switch (col.kind) {
                ExcelColKind.mandatory => col.isNumeric ? 8 : 2,
                ExcelColKind.conditional => col.isNumeric ? 8 : 2,
                ExcelColKind.systemRef => 4,
                ExcelColKind.optional => col.isNumeric ? 9 : 3,
              };
        if (raw.isEmpty) {
          buf.writeln('<c r="$ref" s="$style"/>');
        } else if (col.isNumeric && double.tryParse(raw) != null) {
          buf.writeln('<c r="$ref" s="$style"><v>$raw</v></c>');
        } else {
          final safe = sanitizeForExport(raw);
          buf.writeln(
              '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_xmlEsc(safe)}</t></is></c>');
        }
      }
      buf.writeln('</row>');
      r++;
    }

    buf.writeln('</sheetData>');

    if (s.columns.isNotEmpty) {
      final lastCol = colLetters(s.columns.length);
      final lastRow = hdrRow + (s.rows.isEmpty ? 1 : s.rows.length);
      buf.writeln('<autoFilter ref="A$hdrRow:$lastCol$lastRow"/>');
    }

    // Inline dropdown DataValidations
    final dvCols = <int>[];
    for (var c = 0; c < s.columns.length; c++) {
      final list = s.columns[c].dropdownValues;
      if (list != null && list.isNotEmpty) dvCols.add(c);
    }
    if (dvCols.isNotEmpty) {
      buf.writeln('<dataValidations count="${dvCols.length}">');
      for (final c in dvCols) {
        final col = s.columns[c];
        final letter = colLetters(c + 1);
        final formula = '"${col.dropdownValues!.join(',').replaceAll('"', '')}"';
        if (formula.length <= 250) {
          buf.writeln(
              '<dataValidation type="list" allowBlank="1" showInputMessage="1" showErrorMessage="1" sqref="${letter}${hdrRow + 1}:${letter}${hdrRow + s.validationRows}">'
              '<formula1>${_xmlEsc(formula)}</formula1>'
              '</dataValidation>');
        }
      }
      buf.writeln('</dataValidations>');
    }

    if (s.hyperlinksByCell.isNotEmpty) {
      buf.writeln('<hyperlinks>');
      for (final e in s.hyperlinksByCell.entries) {
        final target = _xmlEsc("'${e.value}'!A1");
        buf.writeln('<hyperlink ref="${e.key}" location="$target"/>');
      }
      buf.writeln('</hyperlinks>');
    }

    buf.writeln('</worksheet>');
    return buf.toString();
  }

  /// Parse `.xlsx` bytes safely without executing macros or formulas.
  static ParsedWorkbook parseXlsx(Uint8List bytes) {
    final sw = Stopwatch()..start();
    final archive = ZipDecoder().decodeBytes(bytes);

    String? readText(String path) {
      for (final f in archive.files) {
        if (f.name == path || f.name.replaceAll('\\', '/') == path) {
          return utf8.decode(f.content as List<int>, allowMalformed: true);
        }
      }
      return null;
    }

    // Shared strings table (optional)
    final shared = <String>[];
    final sstXml = readText('xl/sharedStrings.xml');
    if (sstXml != null) {
      final doc = XmlDocument.parse(sstXml);
      for (final si in doc.findAllElements('si')) {
        final sb = StringBuffer();
        for (final t in si.findAllElements('t')) {
          sb.write(t.innerText);
        }
        shared.add(sb.toString());
      }
    }

    // Workbook sheet names & relationship targets
    final relsMap = <String, String>{};
    final wbrXml = readText('xl/_rels/workbook.xml.rels');
    if (wbrXml != null) {
      final doc = XmlDocument.parse(wbrXml);
      for (final rel in doc.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        var target = rel.getAttribute('Target') ?? '';
        if (id != null && target.isNotEmpty) {
          target = target.replaceFirst(RegExp(r'^/'), '');
          if (!target.startsWith('xl/')) target = 'xl/$target';
          relsMap[id] = target;
        }
      }
    }

    final sheets = <ParsedSheet>[];
    String? detectedVersion;
    final wbXml = readText('xl/workbook.xml');
    if (wbXml != null) {
      final doc = XmlDocument.parse(wbXml);
      for (final sh in doc.findAllElements('sheet')) {
        final name = sh.getAttribute('name') ?? 'Sheet';
        final rId = sh.getAttribute('r:id') ?? '';
        final target = relsMap[rId];
        if (target == null) continue;
        final sheetXml = readText(target);
        if (sheetXml == null) continue;

        final sDoc = XmlDocument.parse(sheetXml);
        final rows = <List<String>>[];
        final formulas = <({int row, int col, String formula})>[];

        for (final rowEl in sDoc.findAllElements('row')) {
          final rowNo = int.tryParse(rowEl.getAttribute('r') ?? '') ?? (rows.length + 1);
          final cellsMap = <int, String>{};
          var maxCol = 0;

          for (final c in rowEl.findElements('c')) {
            final ref = c.getAttribute('r') ?? '';
            final colNo = ref.isNotEmpty ? colIndexFromRef(ref) : (maxCol + 1);
            if (colNo > maxCol) maxCol = colNo;

            final fEl = c.getElement('f');
            final vEl = c.getElement('v');
            final tAttr = c.getAttribute('t') ?? '';

            if (fEl != null && fEl.innerText.trim().isNotEmpty) {
              formulas.add((row: rowNo, col: colNo, formula: fEl.innerText.trim()));
            }

            String val = '';
            if (tAttr == 's' && vEl != null) {
              final idx = int.tryParse(vEl.innerText.trim()) ?? -1;
              if (idx >= 0 && idx < shared.length) val = shared[idx];
            } else if (tAttr == 'inlineStr') {
              final sb = StringBuffer();
              for (final t in c.findAllElements('t')) {
                sb.write(t.innerText);
              }
              val = sb.toString();
            } else if (tAttr == 'b' && vEl != null) {
              val = vEl.innerText.trim() == '1' ? 'TRUE' : 'FALSE';
            } else if (vEl != null) {
              val = vEl.innerText;
            }
            cellsMap[colNo] = val;
          }

          if (maxCol == 0) {
            rows.add(const []);
          } else {
            while (rows.length < rowNo - 1) {
              rows.add(const []);
            }
            final rowList = List<String>.generate(
              maxCol,
              (i) => cellsMap[i + 1] ?? '',
            );
            rows.add(rowList);
          }
        }

        if (name == '00_Instructions') {
          for (final r in rows) {
            final joined = r.join(' ');
            if (joined.contains('Version 1.0')) {
              detectedVersion = '1.0';
              break;
            }
          }
        }

        sheets.add(ParsedSheet(name: name, rows: rows, formulaCells: formulas));
      }
    }

    sw.stop();
    return ParsedWorkbook(
      sheets: sheets,
      detectedVersion: detectedVersion,
      parseTimeMs: sw.elapsedMilliseconds,
    );
  }

  /// Parse simple UTF-8 CSV bytes into a single-sheet [ParsedWorkbook].
  static ParsedWorkbook parseCsv(Uint8List bytes, {String sheetName = 'CSV'}) {
    final sw = Stopwatch()..start();
    final text = utf8.decode(bytes, allowMalformed: true);
    final rows = <List<String>>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.trim().isEmpty) continue;
      final cells = <String>[];
      final sb = StringBuffer();
      var inQuotes = false;
      for (var i = 0; i < line.length; i++) {
        final ch = line[i];
        if (ch == '"') {
          if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
            sb.write('"');
            i++;
          } else {
            inQuotes = !inQuotes;
          }
        } else if (ch == ',' && !inQuotes) {
          cells.add(sb.toString());
          sb.clear();
        } else {
          sb.write(ch);
        }
      }
      cells.add(sb.toString());
      rows.add(cells);
    }
    sw.stop();
    return ParsedWorkbook(
      sheets: [ParsedSheet(name: sheetName, rows: rows)],
      parseTimeMs: sw.elapsedMilliseconds,
    );
  }
}
