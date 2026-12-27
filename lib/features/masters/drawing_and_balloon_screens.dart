/// Stage 3E & 3F — Engineering Drawing Management, Private Viewer,
/// Interactive Normalized Balloon Editor, and FPI Template Master.
///
/// NOTE: Engineering drawing images (PNG/JPG/JPEG/WebP) and PDFs are permitted.
/// General photography / camera capture remains strictly disabled in Phase 1.
library;

import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../management/management_shell.dart';
import 'file_validator.dart';
import 'inline_pdf_viewer.dart';
import 'master_data_service.dart';

// -----------------------------------------------------------------------------
// Reusable Interactive Engineering Drawing Canvas (Normalized 0..1 Balloons)
// -----------------------------------------------------------------------------
class EngineeringDrawingCanvas extends StatefulWidget {
  const EngineeringDrawingCanvas({
    super.key,
    required this.title,
    required this.revision,
    this.signedImageUrl,
    this.isPdf = false,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
    this.pageNo = 1,
    this.totalPages = 1,
    this.balloons = const [],
    this.selectedBalloonNo,
    this.showBalloons = true,
    this.editMode = false,
    this.addBalloonMode = false,
    this.onBalloonTap,
    this.onCanvasTapNormalized,
    this.onBalloonMoved,
  });

  final String title;
  final String revision;
  final String? signedImageUrl;
  final bool isPdf;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final int pageNo;
  final int totalPages;
  final List<Map<String, dynamic>> balloons;
  final String? selectedBalloonNo;
  final bool showBalloons;
  final bool editMode;
  final bool addBalloonMode;
  final ValueChanged<String>? onBalloonTap;
  final ValueChanged<Offset>? onCanvasTapNormalized;
  final void Function(int index, Offset newBalloonPos)? onBalloonMoved;

  @override
  State<EngineeringDrawingCanvas> createState() =>
      _EngineeringDrawingCanvasState();
}

class _EngineeringDrawingCanvasState extends State<EngineeringDrawingCanvas> {
  final TransformationController _tx = TransformationController();
  int _quarterTurns = 0;
  bool _showBalloons = true;

  @override
  void initState() {
    super.initState();
    _showBalloons = widget.showBalloons;
  }

  @override
  void dispose() {
    _tx.dispose();
    super.dispose();
  }

  void _zoomBy(double factor) {
    final cur = _tx.value.getMaxScaleOnAxis();
    final next = (cur * factor).clamp(0.6, 5.0);
    final ratio = next / cur;
    setState(() {
      _tx.value = _tx.value.clone()..scaleByDouble(ratio, ratio, 1.0, 1.0);
    });
  }

  void _reset() => setState(() {
        _tx.value = Matrix4.identity();
        _quarterTurns = 0;
      });

  @override
  Widget build(BuildContext context) {
    const canvasSize = Size(900, 620);

    return Column(
      children: [
        // Compact Drawing Toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: const BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
          ),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${widget.title} (${widget.revision})',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(width: 8),
              if (widget.signedImageUrl != null && widget.isPdf) ...[
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () => openExternalUrl(widget.signedImageUrl!),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Open PDF', style: TextStyle(fontSize: 12)),
                ),
                FilterChip(
                  label: Text(
                    _showBalloons ? 'Balloons ON' : 'Balloons OFF',
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: _showBalloons,
                  onSelected: (v) => setState(() => _showBalloons = v),
                ),
              ] else ...[
                IconButton(
                  tooltip: 'Zoom In',
                  color: Colors.white,
                  iconSize: 19,
                  onPressed: () => _zoomBy(1.25),
                  icon: const Icon(Icons.zoom_in),
                ),
                IconButton(
                  tooltip: 'Zoom Out',
                  color: Colors.white,
                  iconSize: 19,
                  onPressed: () => _zoomBy(0.8),
                  icon: const Icon(Icons.zoom_out),
                ),
                IconButton(
                  tooltip: 'Rotate 90°',
                  color: Colors.white,
                  iconSize: 19,
                  onPressed: () =>
                      setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
                  icon: const Icon(Icons.rotate_right),
                ),
                IconButton(
                  tooltip: 'Fit / Reset View',
                  color: Colors.white,
                  iconSize: 19,
                  onPressed: _reset,
                  icon: const Icon(Icons.fit_screen),
                ),
                FilterChip(
                  label: Text(
                    _showBalloons ? 'Balloons ON' : 'Balloons OFF',
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: _showBalloons,
                  onSelected: (v) => setState(() => _showBalloons = v),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: widget.isPdf && widget.signedImageUrl != null
                  ? Colors.white
                  : const Color(0xFF0B192C),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
              border: Border.all(color: AppColors.border),
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
              child: widget.isLoading
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: Colors.white),
                          SizedBox(height: 12),
                          Text(
                            'Loading drawing preview...',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),
                    )
                  : widget.errorMessage != null && widget.signedImageUrl == null
                      ? _DrawingErrorPanel(
                          message: widget.errorMessage!,
                          onRetry: widget.onRetry,
                        )
                      // PDF rendered directly outside InteractiveViewer/FittedBox/RotatedBox
                      // with an optional interactive balloon overlay layer right on top!
                      : widget.signedImageUrl != null && widget.isPdf
                          ? LayoutBuilder(
                              builder: (context, pdfBox) {
                                final w = pdfBox.maxWidth > 0 ? pdfBox.maxWidth : 900.0;
                                final h = pdfBox.maxHeight > 0 ? pdfBox.maxHeight : 620.0;
                                return Stack(
                                  children: [
                                    Positioned.fill(
                                      child: InlinePdfViewer(
                                        key: ValueKey(widget.signedImageUrl),
                                        url: widget.signedImageUrl!,
                                        title: widget.title,
                                      ),
                                    ),
                                    // Transparent tap-catcher only when user activates Add Balloon mode
                                    // so scrolling/zooming the PDF works naturally otherwise!
                                    if (widget.editMode &&
                                        widget.addBalloonMode &&
                                        widget.onCanvasTapNormalized != null)
                                      Positioned.fill(
                                        child: MouseRegion(
                                          cursor: SystemMouseCursors.precise,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTapUp: (details) {
                                              final nx = (details.localPosition.dx / w)
                                                  .clamp(0.03, 0.97);
                                              final ny = (details.localPosition.dy / h)
                                                  .clamp(0.03, 0.97);
                                              widget.onCanvasTapNormalized!(
                                                  Offset(nx, ny));
                                            },
                                            child: Container(
                                              color: const Color(0x181D4ED8),
                                              alignment: Alignment.topCenter,
                                              padding: const EdgeInsets.all(10),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 12, vertical: 6),
                                                decoration: BoxDecoration(
                                                  color: AppColors.navy,
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                ),
                                                child: const Text(
                                                  'Click anywhere on the PDF to place balloon',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (_showBalloons)
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: CustomPaint(
                                            painter: _LeaderLinePainter(
                                              balloons: widget.balloons,
                                              selectedNo: widget.selectedBalloonNo,
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (_showBalloons)
                                      for (var i = 0; i < widget.balloons.length; i++)
                                        Builder(builder: (context) {
                                          final b = widget.balloons[i];
                                          final bx = ((b['balloon_x'] as num?) ?? 0.5).toDouble();
                                          final by = ((b['balloon_y'] as num?) ?? 0.5).toDouble();
                                          const r = 18.0;
                                          final bNo = (b['balloon_no'] ?? '${i + 1}').toString();
                                          final isSel = bNo == widget.selectedBalloonNo;
                                          final isCtq = b['is_ctq'] == true;
                                          return Positioned(
                                            left: (bx * w - r).clamp(0.0, (w - r * 2).clamp(0.0, 99999.0)),
                                            top: (by * h - r).clamp(0.0, (h - r * 2).clamp(0.0, 99999.0)),
                                            child: GestureDetector(
                                              onTap: () => widget.onBalloonTap?.call(bNo),
                                              onPanUpdate: widget.editMode && widget.onBalloonMoved != null
                                                  ? (d) {
                                                      final nx = (bx + d.delta.dx / w).clamp(0.03, 0.97);
                                                      final ny = (by + d.delta.dy / h).clamp(0.03, 0.97);
                                                      widget.onBalloonMoved!(i, Offset(nx, ny));
                                                    }
                                                  : null,
                                              child: Container(
                                                width: r * 2,
                                                height: r * 2,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: isSel
                                                      ? AppColors.orange
                                                      : (isCtq ? AppColors.red : AppColors.blue),
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: isSel ? 3.2 : 2.2,
                                                  ),
                                                  boxShadow: const [
                                                    BoxShadow(
                                                      color: Colors.black38,
                                                      blurRadius: 4,
                                                    ),
                                                  ],
                                                ),
                                                alignment: Alignment.center,
                                                child: Text(
                                                  bNo,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                  ],
                                );
                              },
                            )
                          : widget.signedImageUrl == null && !AppConfig.isDemo
                              ? _DrawingErrorPanel(
                                  message:
                                      'Drawing preview is not available for this document.',
                                  onRetry: widget.onRetry,
                                )
                              : GestureDetector(
                                  onDoubleTap: () => _zoomBy(1.4),
                                  child: InteractiveViewer(
                                    transformationController: _tx,
                                    panEnabled: !widget.addBalloonMode,
                                    minScale: 0.6,
                                    maxScale: 5.0,
                                    boundaryMargin: const EdgeInsets.all(200),
                                    child: Center(
                                      child: RotatedBox(
                                        quarterTurns: _quarterTurns,
                                        child: FittedBox(
                                          fit: BoxFit.contain,
                                          child: GestureDetector(
                                            onTapUp: (details) {
                                              if (widget.onCanvasTapNormalized != null) {
                                                final nx = (details.localPosition.dx /
                                                        canvasSize.width)
                                                    .clamp(0.02, 0.98);
                                                final ny = (details.localPosition.dy /
                                                        canvasSize.height)
                                                    .clamp(0.02, 0.98);
                                                widget.onCanvasTapNormalized!(
                                                    Offset(nx, ny));
                                              }
                                            },
                                            child: SizedBox(
                                              width: canvasSize.width,
                                              height: canvasSize.height,
                                              child: Stack(
                                                children: [
                                                  if (widget.signedImageUrl != null &&
                                                      !widget.isPdf)
                                                    Positioned.fill(
                                                      child: Container(
                                                        color: Colors.white,
                                                        child: Image.network(
                                                          widget.signedImageUrl!,
                                                          fit: BoxFit.contain,
                                                          loadingBuilder: (
                                                            _,
                                                            child,
                                                            progress,
                                                          ) {
                                                            if (progress == null) {
                                                              return child;
                                                            }
                                                            return const Center(
                                                              child:
                                                                  CircularProgressIndicator(),
                                                            );
                                                          },
                                                          errorBuilder: (_, err, _) =>
                                                              _DrawingErrorPanel(
                                                            light: true,
                                                            message:
                                                                'Unable to render drawing image. The temporary link may have expired or the file format is unsupported.',
                                                            onRetry: widget.onRetry,
                                                          ),
                                                        ),
                                                      ),
                                                    )
                                                  else
                                                    Positioned.fill(
                                                      child: _BlueprintSheetPainterWidget(
                                                        title: widget.title,
                                                        revision: widget.revision,
                                                        pageNo: widget.pageNo,
                                                        note:
                                                            'Demo Preview Sheet • Upload a real file in DEVELOPMENT mode',
                                                      ),
                                                    ),

                                // Leader lines painter (normalized 0..1 coords!)
                                if (_showBalloons)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _LeaderLinePainter(
                                          balloons: widget.balloons,
                                          selectedNo: widget.selectedBalloonNo,
                                        ),
                                      ),
                                    ),
                                  ),

                                // Interactive Draggable/Clickable Balloons
                                if (_showBalloons)
                                  for (var i = 0; i < widget.balloons.length; i++) ...[
                                    Builder(builder: (context) {
                                      final b = widget.balloons[i];
                                      final bx = ((b['balloon_x'] as num?) ?? 0.5).toDouble();
                                      final by = ((b['balloon_y'] as num?) ?? 0.5).toDouble();
                                      final r = (((b['radius_norm'] as num?) ?? 0.024).toDouble() * canvasSize.width)
                                          .clamp(16.0, 28.0);
                                      final bNo = (b['balloon_no'] ?? '${i + 1}').toString();
                                      final isSel = bNo == widget.selectedBalloonNo;
                                      final isCtq = b['is_ctq'] == true;
                                      return Positioned(
                                        left: bx * canvasSize.width - r,
                                        top: by * canvasSize.height - r,
                                        child: GestureDetector(
                                          onTap: () => widget.onBalloonTap?.call(bNo),
                                          onPanUpdate: widget.editMode && widget.onBalloonMoved != null
                                              ? (d) {
                                                  final nx = (bx + d.delta.dx / canvasSize.width)
                                                      .clamp(0.03, 0.97);
                                                  final ny = (by + d.delta.dy / canvasSize.height)
                                                      .clamp(0.03, 0.97);
                                                  widget.onBalloonMoved!(i, Offset(nx, ny));
                                                }
                                              : null,
                                          child: Container(
                                            width: r * 2,
                                            height: r * 2,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: isSel
                                                  ? AppColors.orange
                                                  : (isCtq ? AppColors.red : AppColors.blue),
                                              border: Border.all(
                                                color: Colors.white,
                                                width: isSel ? 3.2 : 2.2,
                                              ),
                                              boxShadow: const [
                                                BoxShadow(
                                                  color: Colors.black38,
                                                  blurRadius: 4,
                                                ),
                                              ],
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              bNo,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w900,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DrawingErrorPanel extends StatelessWidget {
  const _DrawingErrorPanel({
    required this.message,
    this.onRetry,
    this.light = false,
  });

  final String message;
  final VoidCallback? onRetry;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final fg = light ? AppColors.textPrimary : Colors.white;
    final sub = light ? AppColors.textSecondary : Colors.white70;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_outlined,
              size: 42,
              color: light ? AppColors.red : const Color(0xFFFCA5A5),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Check file upload status, storage permissions, or network connection.',
              textAlign: TextAlign.center,
              style: TextStyle(color: sub, fontSize: 12),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Retry Preview'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LeaderLinePainter extends CustomPainter {
  const _LeaderLinePainter({required this.balloons, this.selectedNo});
  final List<Map<String, dynamic>> balloons;
  final String? selectedNo;

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in balloons) {
      final bx = ((b['balloon_x'] as num?) ?? 0.5).toDouble() * size.width;
      final by = ((b['balloon_y'] as num?) ?? 0.5).toDouble() * size.height;
      final ax = ((b['anchor_x'] as num?) ?? bx / size.width).toDouble() * size.width;
      final ay = ((b['anchor_y'] as num?) ?? by / size.height).toDouble() * size.height;
      final isSel = (b['balloon_no'] ?? '').toString() == selectedNo;
      final isCtq = b['is_ctq'] == true;

      final paint = Paint()
        ..color = isSel
            ? AppColors.orange
            : (isCtq ? AppColors.red : AppColors.blue)
        ..strokeWidth = isSel ? 3.0 : 2.0
        ..style = PaintingStyle.stroke;

      canvas.drawLine(Offset(bx, by), Offset(ax, ay), paint);
      canvas.drawCircle(
        Offset(ax, ay),
        isSel ? 5.5 : 4.0,
        Paint()..color = paint.color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LeaderLinePainter old) => true;
}

class _BlueprintSheetPainterWidget extends StatelessWidget {
  const _BlueprintSheetPainterWidget({
    required this.title,
    required this.revision,
    required this.pageNo,
    required this.note,
  });

  final String title;
  final String revision;
  final int pageNo;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _CadSheetPainter())),
          Positioned(
            right: 26,
            bottom: 24,
            child: Container(
              width: 310,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppColors.navy, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'VIJAYA MANOHAR INDUSTRIES PVT. LTD.',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.navy),
                  ),
                  const Divider(height: 8),
                  Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  Text('Rev: $revision • Sheet: $pageNo • Unit: mm',
                      style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
                  Text(note, style: const TextStyle(fontSize: 9.5, color: AppColors.textMuted)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CadSheetPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final border = Paint()
      ..color = AppColors.navy
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final thin = Paint()
      ..color = const Color(0xFF94A3B8)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    final part = Paint()
      ..color = const Color(0xFF0F172A)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;
    final dash = Paint()
      ..color = const Color(0xFF2563EB)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    // Frame & subtle engineering grid
    canvas.drawRect(Rect.fromLTWH(16, 16, size.width - 32, size.height - 32), border);
    for (double x = 56; x < size.width - 20; x += 40) {
      canvas.drawLine(Offset(x, 16), Offset(x, size.height - 16), thin..color = const Color(0xFFE2E8F0));
    }
    for (double y = 56; y < size.height - 20; y += 40) {
      canvas.drawLine(Offset(16, y), Offset(size.width - 16, y), thin);
    }

    // Front orthographic flange view (left-center)
    final cx = size.width * 0.36;
    final cy = size.height * 0.46;
    canvas.drawCircle(Offset(cx, cy), 145, part);
    canvas.drawCircle(Offset(cx, cy), 78, part);
    canvas.drawCircle(Offset(cx, cy), 112, dash); // PCD circle
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      canvas.drawCircle(Offset(cx + 112 * math.cos(a), cy + 112 * math.sin(a)), 13, part);
    }
    // Centerlines
    canvas.drawLine(Offset(cx - 170, cy), Offset(cx + 170, cy), dash);
    canvas.drawLine(Offset(cx, cy - 170), Offset(cx, cy + 170), dash);

    // Side cross-section view (right-center)
    final sx = size.width * 0.68;
    canvas.drawRect(Rect.fromLTWH(sx, cy - 145, 42, 290), part);
    canvas.drawRect(Rect.fromLTWH(sx + 42, cy - 95, 78, 190), part);
    canvas.drawLine(Offset(sx - 20, cy), Offset(sx + 140, cy), dash);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// -----------------------------------------------------------------------------
// Category E: Engineering Drawing & Document Master Screen (Zero Photography!)
// -----------------------------------------------------------------------------
class EngineeringDocumentMasterScreen extends ConsumerStatefulWidget {
  const EngineeringDocumentMasterScreen({
    super.key,
    this.readOnlyQc = false,
  });

  final bool readOnlyQc;

  @override
  ConsumerState<EngineeringDocumentMasterScreen> createState() =>
      _EngineeringDocumentMasterScreenState();
}

class _EngineeringDocumentMasterScreenState
    extends ConsumerState<EngineeringDocumentMasterScreen> {
  String _search = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(stage3MasterProvider.notifier).loadAll();
    });
  }

  Future<void> _uploadNewDoc() async {
    final m = ref.read(stage3MasterProvider);
    final activeParts = m.parts.where((p) => p['is_active'] != false).toList();
    String? selectedPartId = activeParts.firstOrNull?['id']?.toString();
    String docType = 'drawing';
    final drgNoCtrl = TextEditingController(
      text: (activeParts.firstOrNull?['drawing_number'] ?? '').toString(),
    );
    final revCtrl = TextEditingController(
      text: (activeParts.firstOrNull?['current_revision'] ?? 'R01').toString(),
    );
    bool setPrimary = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Upload Engineering Document'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: docType,
                    decoration: const InputDecoration(
                      labelText: 'Document Type',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'drawing',
                        child: Text('Engineering Drawing'),
                      ),
                      DropdownMenuItem(
                        value: 'sop',
                        child: Text('Standard Operating Procedure (SOP)'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDlg(() => docType = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedPartId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Select Part',
                      isDense: true,
                    ),
                    items: activeParts
                        .map((p) => DropdownMenuItem<String>(
                              value: p['id'] as String,
                              child: Text(
                                '${p['part_number']} — ${p['part_name']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) {
                      final p = activeParts.where((e) => e['id'] == v).firstOrNull;
                      setDlg(() {
                        selectedPartId = v;
                        drgNoCtrl.text =
                            (p?['drawing_number'] ?? p?['part_number'] ?? '')
                                .toString();
                        revCtrl.text =
                            (p?['current_revision'] ?? 'R01').toString();
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: drgNoCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Drawing / Doc No',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: revCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Revision',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: setPrimary,
                    onChanged: (v) => setDlg(() => setPrimary = v ?? true),
                    title: const Text('Set as primary document for this part'),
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
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.attach_file, size: 17),
              label: const Text('Choose File & Upload'),
            ),
          ],
        ),
      ),
    );
    final drgNo = drgNoCtrl.text.trim();
    final revCode = revCtrl.text.trim().isEmpty ? 'R01' : revCtrl.text.trim();
    drgNoCtrl.dispose();
    revCtrl.dispose();
    if (confirmed != true) return;

    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'pdf'],
    );
    if (files.isEmpty) return;
    final f = files.first;
    final fileBytes = await f.readAsBytes();
    final check = DrawingFileValidator.validate(fileBytes, f.name);
    if (check.error != null || check.file == null) {
      if (mounted) {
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
    final part = activeParts.where((p) => p['id'] == selectedPartId).firstOrNull;
    final bucket =
        docType == 'sop' ? 'sop-documents' : 'engineering-drawings';
    final folder = (part?['part_number'] ?? 'manual')
        .toString()
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final safeName = f.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final out = await ref.read(stage3MasterProvider.notifier).uploadEngineeringDocument(
      bucket: bucket,
      storagePath: '$folder/${DateTime.now().millisecondsSinceEpoch}_$safeName',
      bytes: fileBytes,
      mimeType: mime,
      metadata: {
        'doc_type': docType,
        'title': drgNo.isNotEmpty ? '$drgNo ($revCode)' : f.name,
        'revision_code': revCode,
        'part_id': part?['id'],
        'customer_id': part?['customer_id'],
        'drawing_number': drgNo.isNotEmpty ? drgNo : f.name,
        'original_filename': f.name,
        'set_as_part_primary': setPrimary,
      },
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(out.error ?? 'Uploaded ${f.name} successfully.'),
          backgroundColor: out.error != null ? AppColors.red : AppColors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(stage3MasterProvider);
    final docs = m.engineeringDocuments.where((d) {
      final q = _search.toLowerCase().trim();
      if (q.isEmpty) return true;
      return (d['title'] ?? '').toString().toLowerCase().contains(q) ||
          (d['drawing_number'] ?? '').toString().toLowerCase().contains(q) ||
          (d['original_filename'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return ManagementScaffold(
      pageTitle: widget.readOnlyQc
          ? 'Drawing and SOP Reference'
          : 'Engineering Drawing & Document Master',
      activeRoute: widget.readOnlyQc
          ? '/management/qc/drawings'
          : '/management/masters',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (!widget.readOnlyQc) ...[
                  TextButton.icon(
                    onPressed: () => context.go('/management/masters'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Master Data'),
                  ),
                  FilledButton.icon(
                    onPressed: _uploadNewDoc,
                    icon: const Icon(Icons.upload_outlined),
                    label: const Text('Upload Drawing (PNG/JPG/WebP/PDF)'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            const InfoNoticeBar(
              message:
                  'Private storage buckets only (signed temporary URLs). Engineering drawing images (PNG, JPG, JPEG, WebP) and PDFs are permitted. General photography is disabled in Phase 1.',
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search by drawing number, title, or filename...',
                isDense: true,
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 14),
            for (final d in docs)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.blueSoft,
                    child: Icon(
                      (d['mime_type'] ?? '').toString().contains('pdf')
                          ? Icons.picture_as_pdf_outlined
                          : Icons.architecture_outlined,
                      color: AppColors.navy,
                    ),
                  ),
                  title: Text(
                    '${d['drawing_number'] ?? d['title']} • Rev ${d['revision_code'] ?? 'R01'}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Part: ${m.partNumberById(d['part_id'] as String?)} • ${d['original_filename'] ?? d['storage_path']} • ${d['mime_type']} • Balloons: ${m.drawingBalloons.where((b) => b['drawing_doc_id'] == d['id']).length}',
                  ),
                  trailing: Wrap(
                    spacing: 6,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.visibility_outlined, size: 17),
                        label: const Text('View'),
                        onPressed: () => context.go(
                          widget.readOnlyQc
                              ? '/management/qc/drawings/view/${d['id']}'
                              : '/management/masters/drawings/view/${d['id']}',
                        ),
                      ),
                      if (!widget.readOnlyQc) ...[
                        FilledButton.icon(
                          icon: const Icon(Icons.adjust, size: 17),
                          label: const Text('Balloons'),
                          onPressed: () => context.go(
                              '/management/masters/balloon-editor/${d['id']}'),
                        ),
                        IconButton(
                          tooltip: 'Delete drawing',
                          icon: const Icon(Icons.delete_outline, color: AppColors.red),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Delete Engineering Document?'),
                                content: Text(
                                  'Permanently delete "${d['drawing_number'] ?? d['title']}" and its balloons?',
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
                            if (ok != true || !context.mounted) return;
                            final err = await ref
                                .read(stage3MasterProvider.notifier)
                                .deleteMaster('engineering_document', d['id'].toString());
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(err ?? 'Drawing deleted.'),
                                backgroundColor:
                                    err != null ? AppColors.red : AppColors.green,
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (docs.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('No engineering drawings uploaded yet.'),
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
// Dedicated Full-Screen Drawing Viewer (Plant Head + Quality Supervisor)
// -----------------------------------------------------------------------------
class DrawingViewerScreen extends ConsumerStatefulWidget {
  const DrawingViewerScreen({
    super.key,
    required this.docId,
    this.readOnlyQc = false,
  });

  final String docId;
  final bool readOnlyQc;

  @override
  ConsumerState<DrawingViewerScreen> createState() =>
      _DrawingViewerScreenState();
}

class _DrawingViewerScreenState extends ConsumerState<DrawingViewerScreen> {
  String? _signedUrl;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadUrl());
  }

  Future<void> _loadUrl({bool refreshMaster = false}) async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    var m = ref.read(stage3MasterProvider);
    var doc = m.engineeringDocuments
        .where((d) => d['id'] == widget.docId)
        .firstOrNull;
    if (doc == null || refreshMaster) {
      await ref.read(stage3MasterProvider.notifier).loadAll(force: true);
      m = ref.read(stage3MasterProvider);
      doc = m.engineeringDocuments
          .where((d) => d['id'] == widget.docId)
          .firstOrNull;
    }
    if (doc == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Document record not found.';
        });
      }
      return;
    }
    final res = await ref
        .read(stage3MasterProvider.notifier)
        .createSignedDocumentUrlDetailed(
          bucket: (doc['storage_bucket'] ?? 'engineering-drawings').toString(),
          storagePath: (doc['storage_path'] ?? '').toString(),
        );
    if (mounted) {
      setState(() {
        _signedUrl = res.url;
        _error = res.error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(stage3MasterProvider);
    final doc = m.engineeringDocuments
        .where((d) => d['id'] == widget.docId)
        .firstOrNull;
    if (doc == null && _loading) {
      return ManagementScaffold(
        pageTitle: 'Loading Drawing...',
        activeRoute: widget.readOnlyQc
            ? '/management/qc/drawings'
            : '/management/settings',
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (doc == null) {
      return ManagementScaffold(
        pageTitle: 'Drawing Not Found',
        activeRoute: widget.readOnlyQc
            ? '/management/qc/drawings'
            : '/management/settings',
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Document record not found.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => context.go(widget.readOnlyQc
                    ? '/management/qc/drawings'
                    : '/management/masters/drawings'),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to Drawings'),
              ),
            ],
          ),
        ),
      );
    }
    final balloons = m.drawingBalloons
        .where((b) => b['drawing_doc_id'] == widget.docId)
        .toList();
    final isPdf = (doc['mime_type'] ?? '').toString().toLowerCase().contains('pdf') ||
        (doc['original_filename'] ?? '').toString().toLowerCase().endsWith('.pdf');

    return ManagementScaffold(
      pageTitle: 'Drawing Viewer — ${doc['drawing_number'] ?? doc['title']}',
      activeRoute: widget.readOnlyQc
          ? '/management/qc/drawings'
          : '/management/settings',
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => context.go(widget.readOnlyQc
                      ? '/management/qc/drawings'
                      : '/management/masters/drawings'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back'),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Refresh preview',
                  onPressed: () => _loadUrl(refreshMaster: true),
                  icon: const Icon(Icons.refresh),
                ),
                const Spacer(),
                if (_signedUrl != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton.icon(
                      onPressed: () => openExternalUrl(_signedUrl!),
                      icon: const Icon(Icons.open_in_new, size: 17),
                      label: const Text('Open in New Tab'),
                    ),
                  ),
                if (!widget.readOnlyQc)
                  FilledButton.icon(
                    onPressed: () => context.go(
                        '/management/masters/balloon-editor/${widget.docId}'),
                    icon: const Icon(Icons.adjust),
                    label: const Text('Open Balloon Editor'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: EngineeringDrawingCanvas(
                title: (doc['title'] ?? doc['drawing_number'] ?? 'Drawing').toString(),
                revision: (doc['revision_code'] ?? 'R01').toString(),
                signedImageUrl: _signedUrl,
                isPdf: isPdf,
                isLoading: _loading,
                errorMessage: _error,
                onRetry: () => _loadUrl(refreshMaster: true),
                balloons: balloons,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Stage 3F — Interactive Drawing Balloon Editor (Plant Head)
// -----------------------------------------------------------------------------
class InteractiveBalloonEditorScreen extends ConsumerStatefulWidget {
  const InteractiveBalloonEditorScreen({super.key, required this.docId});
  final String docId;

  @override
  ConsumerState<InteractiveBalloonEditorScreen> createState() =>
      _InteractiveBalloonEditorScreenState();
}

class _InteractiveBalloonEditorScreenState
    extends ConsumerState<InteractiveBalloonEditorScreen> {
  final List<List<Map<String, dynamic>>> _undoStack = [];
  final List<List<Map<String, dynamic>>> _redoStack = [];
  List<Map<String, dynamic>> _balloons = [];
  String? _selectedNo;
  bool _addMode = false;
  bool _initialized = false;
  String? _signedUrl;
  String? _loadError;
  bool _loadingUrl = true;

  void _pushUndo() {
    _undoStack.add(_balloons.map((e) => Map<String, dynamic>.from(e)).toList());
    _redoStack.clear();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDrawingUrl());
  }

  Future<void> _loadDrawingUrl() async {
    setState(() {
      _loadingUrl = true;
      _loadError = null;
    });
    var m = ref.read(stage3MasterProvider);
    var doc = m.engineeringDocuments
        .where((d) => d['id'] == widget.docId)
        .firstOrNull;
    if (doc == null) {
      await ref.read(stage3MasterProvider.notifier).loadAll(force: true);
      m = ref.read(stage3MasterProvider);
      doc = m.engineeringDocuments
          .where((d) => d['id'] == widget.docId)
          .firstOrNull;
    }
    if (doc == null) {
      if (mounted) {
        setState(() {
          _loadingUrl = false;
          _loadError = 'Drawing not found.';
        });
      }
      return;
    }
    final res = await ref
        .read(stage3MasterProvider.notifier)
        .createSignedDocumentUrlDetailed(
          bucket: (doc['storage_bucket'] ?? 'engineering-drawings').toString(),
          storagePath: (doc['storage_path'] ?? '').toString(),
        );
    if (mounted) {
      setState(() {
        _signedUrl = res.url;
        _loadError = res.error;
        _loadingUrl = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(stage3MasterProvider);
    final doc = m.engineeringDocuments
        .where((d) => d['id'] == widget.docId)
        .firstOrNull;
    if (doc == null) {
      return const ManagementScaffold(
        pageTitle: 'Balloon Editor',
        activeRoute: '/management/masters',
        body: Center(child: Text('Drawing not found.')),
      );
    }

    if (!_initialized) {
      _initialized = true;
      _balloons = m.drawingBalloons
          .where((b) => b['drawing_doc_id'] == widget.docId)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    final isTiff = (doc['original_filename'] ?? '')
            .toString()
            .toLowerCase()
            .endsWith('.tif') ||
        (doc['original_filename'] ?? '')
            .toString()
            .toLowerCase()
            .endsWith('.tiff');

    final selIdx = _balloons
        .indexWhere((b) => (b['balloon_no'] ?? '').toString() == _selectedNo);

    return ManagementScaffold(
      pageTitle: 'Interactive Balloon Editor — ${doc['drawing_number'] ?? doc['title']}',
      activeRoute: '/management/masters',
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/management/masters/drawings'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Drawings'),
                ),
                FilterChip(
                  avatar: const Icon(Icons.add_circle_outline, size: 17),
                  label: Text(_addMode ? 'Tap Drawing to Place Balloon' : 'Add Balloon'),
                  selected: _addMode,
                  onSelected: (v) => setState(() => _addMode = v),
                ),
                IconButton.outlined(
                  tooltip: 'Undo',
                  onPressed: _undoStack.isEmpty
                      ? null
                      : () => setState(() {
                            _redoStack.add(_balloons.map((e) => Map<String, dynamic>.from(e)).toList());
                            _balloons = _undoStack.removeLast();
                          }),
                  icon: const Icon(Icons.undo),
                ),
                IconButton.outlined(
                  tooltip: 'Redo',
                  onPressed: _redoStack.isEmpty
                      ? null
                      : () => setState(() {
                            _undoStack.add(_balloons.map((e) => Map<String, dynamic>.from(e)).toList());
                            _balloons = _redoStack.removeLast();
                          }),
                  icon: const Icon(Icons.redo),
                ),
                OutlinedButton.icon(
                  onPressed: () => _save('draft', doc),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save Draft'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                  onPressed: () => _save('published', doc),
                  icon: const Icon(Icons.publish),
                  label: const Text('Publish Balloons'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (isTiff) ...[
              const InfoNoticeBar(
                message:
                    'This file is a TIFF (.tif) drawing, which web browsers cannot display directly. Please re-upload as PNG, JPG, WebP, or PDF for live viewing and ballooning.',
                color: Color(0xFFB45309),
                backgroundColor: AppColors.orangeSoft,
                icon: Icons.warning_amber_outlined,
              ),
              const SizedBox(height: 8),
            ],
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 900;
                  final canvas = EngineeringDrawingCanvas(
                    title: (doc['title'] ?? 'Drawing').toString(),
                    revision: (doc['revision_code'] ?? 'R01').toString(),
                    signedImageUrl: _signedUrl,
                    isPdf: (doc['mime_type'] ?? '').toString().toLowerCase().contains('pdf') ||
                        (doc['original_filename'] ?? '').toString().toLowerCase().endsWith('.pdf'),
                    isLoading: _loadingUrl,
                    errorMessage: _loadError,
                    onRetry: _loadDrawingUrl,
                    balloons: _balloons,
                    selectedBalloonNo: _selectedNo,
                    editMode: true,
                    addBalloonMode: _addMode,
                    onBalloonTap: (no) => setState(() => _selectedNo = no),
                    onCanvasTapNormalized: (pos) {
                      if (!_addMode) return;
                      _pushUndo();
                      final nextNo = '${_balloons.length + 1}';
                      setState(() {
                        _balloons.add({
                          'balloon_no': nextNo,
                          'balloon_x': pos.dx,
                          'balloon_y': pos.dy,
                          'anchor_x': (pos.dx + 0.06).clamp(0.05, 0.95),
                          'anchor_y': (pos.dy + 0.06).clamp(0.05, 0.95),
                          'radius_norm': 0.022,
                          'is_ctq': false,
                          'label_hint': 'Parameter #$nextNo',
                        });
                        _selectedNo = nextNo;
                        _addMode = false;
                      });
                    },
                    onBalloonMoved: (idx, pos) {
                      setState(() {
                        _balloons[idx]['balloon_x'] = pos.dx;
                        _balloons[idx]['balloon_y'] = pos.dy;
                      });
                    },
                  );

                  final sidebar = Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Balloons (${_balloons.length})',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.navy),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Normalized coordinates (0.00–1.00) preserve alignment across zoom, rotation & tablet resize.',
                            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                          ),
                          const Divider(height: 16),
                          Expanded(
                            child: ListView.builder(
                              itemCount: _balloons.length,
                              itemBuilder: (_, i) {
                                final b = _balloons[i];
                                final no = (b['balloon_no'] ?? '${i + 1}').toString();
                                final isSel = no == _selectedNo;
                                return ListTile(
                                  selected: isSel,
                                  selectedTileColor: AppColors.orangeSoft,
                                  dense: true,
                                  leading: CircleAvatar(
                                    radius: 14,
                                    backgroundColor: b['is_ctq'] == true ? AppColors.red : AppColors.blue,
                                    child: Text(no, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                  ),
                                  title: Text((b['label_hint'] ?? 'Balloon #$no').toString()),
                                  subtitle: Text(
                                    'x=${((b['balloon_x'] as num).toDouble()).toStringAsFixed(2)}, y=${((b['balloon_y'] as num).toDouble()).toStringAsFixed(2)}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.red),
                                    onPressed: () {
                                      _pushUndo();
                                      setState(() => _balloons.removeAt(i));
                                    },
                                  ),
                                  onTap: () => setState(() => _selectedNo = no),
                                );
                              },
                            ),
                          ),
                          if (selIdx >= 0) ...[
                            const Divider(),
                            TextFormField(
                              key: ValueKey('bal_label_${widget.docId}_$_selectedNo'),
                              initialValue: (_balloons[selIdx]['label_hint'] ?? '').toString(),
                              decoration: const InputDecoration(
                                labelText: 'Balloon Label / Dimension',
                                isDense: true,
                              ),
                              onChanged: (v) => _balloons[selIdx]['label_hint'] = v,
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text('CTQ (Critical to Quality)'),
                              value: _balloons[selIdx]['is_ctq'] == true,
                              onChanged: (v) => setState(() => _balloons[selIdx]['is_ctq'] = v),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );

                  if (wide) {
                    return Row(
                      children: [
                        Expanded(flex: 7, child: canvas),
                        const SizedBox(width: 12),
                        Expanded(flex: 3, child: sidebar),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(flex: 6, child: canvas),
                      const SizedBox(height: 10),
                      Expanded(flex: 4, child: sidebar),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(String status, Map<String, dynamic> doc) async {
    final err = await ref.read(stage3MasterProvider.notifier).saveBalloons(
      drawingDocId: widget.docId,
      drawingRevision: (doc['revision_code'] ?? 'R01').toString(),
      pageNo: 1,
      balloons: _balloons,
      status: status,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err ?? 'Saved ${_balloons.length} balloon(s) as ${status.toUpperCase()}.'),
          backgroundColor: err != null ? AppColors.red : AppColors.green,
        ),
      );
    }
  }
}

// -----------------------------------------------------------------------------
// Stage 3F — FPI Template & Parameter Master Screen
// -----------------------------------------------------------------------------
class FpiTemplateMasterScreen extends ConsumerWidget {
  const FpiTemplateMasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(stage3MasterProvider);
    final poById = {for (final po in m.partOperations) po['id']: po};

    return ManagementScaffold(
      pageTitle: 'FPI Template & Parameter Master',
      activeRoute: '/management/masters',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/management/masters'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Master Data'),
                ),
                FilledButton.icon(
                  onPressed: m.partOperations.isEmpty
                      ? null
                      : () => _openTemplateDialog(context, ref, m),
                  icon: const Icon(Icons.add),
                  label: const Text('New FPI Template / Revision'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const InfoNoticeBar(
              message:
                  'Supports bilateral/unilateral tolerances, min-only, max-only, direct limits, OK/NG, Go/No-Go, and text checks. Published templates linked to inspections are immutable — editing forks a new revision automatically.',
            ),
            const SizedBox(height: 14),
            for (final t in m.inspectionTemplates) ...[
              Builder(builder: (context) {
                final po = poById[t['part_operation_id']];
                final revs = m.inspectionTemplateRevisions
                    .where((r) => r['template_id'] == t['id'])
                    .toList();
                final latestRev = revs.firstOrNull;
                final params = latestRev != null
                    ? m.inspectionParameters
                        .where((p) => p['template_revision_id'] == latestRev['id'])
                        .toList()
                    : const <Map<String, dynamic>>[];

                return Card(
                  child: ExpansionTile(
                    leading: const Icon(Icons.fact_check_outlined, color: AppColors.navy),
                    title: Text(
                      '${t['template_code']} — ${t['title']}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Part: ${m.partNumberById(po?['part_id'] as String?)} • Op: ${m.operationNameById(po?['operation_id'] as String?)} • Rev: R${latestRev?['revision_no'] ?? 1} (${latestRev?['status'] ?? 'published'}) • ${params.length} param(s)',
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete FPI template',
                      icon: const Icon(Icons.delete_outline, color: AppColors.red),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Delete FPI Template?'),
                            content: Text(
                              'Delete "${t['template_code']} — ${t['title']}"? Blocked automatically if inspections already use it.',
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
                        if (ok != true || !context.mounted) return;
                        final err = await ref
                            .read(stage3MasterProvider.notifier)
                            .deleteMaster('fpi_template', t['id'].toString());
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(err ?? 'FPI template deleted.'),
                            backgroundColor:
                                err != null ? AppColors.red : AppColors.green,
                          ),
                        );
                      },
                    ),
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Seq')),
                            DataColumn(label: Text('Balloon')),
                            DataColumn(label: Text('Parameter')),
                            DataColumn(label: Text('Type')),
                            DataColumn(label: Text('Nominal / Tol')),
                            DataColumn(label: Text('Limits')),
                            DataColumn(label: Text('CTQ')),
                          ],
                          rows: params
                              .map((p) => DataRow(cells: [
                                    DataCell(Text('${p['sequence_no'] ?? 10}')),
                                    DataCell(Text((p['balloon_no'] ?? '—').toString())),
                                    DataCell(Text((p['param_name'] ?? '').toString())),
                                    DataCell(Text((p['observation_type'] ?? 'numeric').toString())),
                                    DataCell(Text(p['nominal_value'] == null
                                        ? 'Attribute'
                                        : '${p['nominal_value']} (${p['lower_tolerance'] ?? 0} / +${p['upper_tolerance'] ?? 0}) ${p['unit'] ?? ''}')),
                                    DataCell(Text(p['min_limit'] != null || p['max_limit'] != null
                                        ? '${p['min_limit'] ?? '—'} .. ${p['max_limit'] ?? '—'}'
                                        : '—')),
                                    DataCell(Text(p['is_ctq'] == true ? 'CTQ' : 'No')),
                                  ]))
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  void _openTemplateDialog(
      BuildContext context, WidgetRef ref, Stage3MasterState m) {
    final codeCtrl = TextEditingController(text: 'FPI-NEW-${m.inspectionTemplates.length + 1}');
    final titleCtrl = TextEditingController();
    final pNameCtrl = TextEditingController(text: 'Bore Diameter');
    final nomCtrl = TextEditingController(text: '55.10');
    final ltCtrl = TextEditingController(text: '-0.10');
    final utCtrl = TextEditingController(text: '0.10');
    var poId = m.partOperations.first['id'] as String;
    var isCtq = true;
    var status = 'published';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final nom = double.tryParse(nomCtrl.text.trim()) ?? 0;
          final lt = double.tryParse(ltCtrl.text.trim()) ?? 0;
          final ut = double.tryParse(utCtrl.text.trim()) ?? 0;
          return AlertDialog(
            title: const Text('Create FPI Template & Parameter'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Template Code *')),
                    const SizedBox(height: 8),
                    TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Template Name *')),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: poId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Part — Operation *'),
                      items: m.partOperations.take(150).map((po) => DropdownMenuItem(
                            value: po['id'] as String,
                            child: Text('${m.partNumberById(po['part_id'] as String?)} • ${m.operationCodeById(po['operation_id'] as String?)}'),
                          )).toList(),
                      onChanged: (v) => setD(() => poId = v ?? poId),
                    ),
                    const Divider(height: 18),
                    TextField(controller: pNameCtrl, decoration: const InputDecoration(labelText: 'First Parameter Name *')),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: nomCtrl, onChanged: (_) => setD(() {}), decoration: const InputDecoration(labelText: 'Nominal'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: ltCtrl, onChanged: (_) => setD(() {}), decoration: const InputDecoration(labelText: 'Lower Tol'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: utCtrl, onChanged: (_) => setD(() {}), decoration: const InputDecoration(labelText: 'Upper Tol'))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Calculated Limits: Min ${(nom + lt).toStringAsFixed(2)} mm • Max ${(nom + ut).toStringAsFixed(2)} mm',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.navy),
                    ),
                    SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('CTQ Parameter'), value: isCtq, onChanged: (v) => setD(() => isCtq = v)),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      decoration: const InputDecoration(labelText: 'Template Status'),
                      items: const [
                        DropdownMenuItem(value: 'draft', child: Text('Draft')),
                        DropdownMenuItem(value: 'published', child: Text('Published')),
                      ],
                      onChanged: (v) => setD(() => status = v ?? 'published'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final err = await ref.read(stage3MasterProvider.notifier).upsertFpiTemplate({
                    'template_code': codeCtrl.text.trim(),
                    'part_operation_id': poId,
                    'title': titleCtrl.text.trim().isEmpty ? codeCtrl.text.trim() : titleCtrl.text.trim(),
                    'drawing_revision': 'R01',
                    'status': status,
                    'parameters': [
                      {
                        'sequence_no': 10,
                        'param_no': 'P-01',
                        'balloon_no': '1',
                        'param_name': pNameCtrl.text.trim(),
                        'observation_type': 'numeric',
                        'tolerance_mode': 'bilateral',
                        'nominal_value': nom.toStringAsFixed(4),
                        'lower_tolerance': lt.toStringAsFixed(4),
                        'upper_tolerance': ut.toStringAsFixed(4),
                        'min_limit': (nom + lt).toStringAsFixed(4),
                        'max_limit': (nom + ut).toStringAsFixed(4),
                        'unit': 'mm',
                        'decimal_precision': 2,
                        'is_ctq': isCtq,
                        'is_mandatory': true,
                        'drawing_page': 1,
                      },
                    ],
                  });
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(err ?? 'FPI template saved.')),
                    );
                  }
                },
                child: const Text('Save Template'),
              ),
            ],
          );
        },
      ),
    );
  }
}
