import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Opens a short-lived private signed URL in a new browser tab as fallback
/// when a browser blocks inline PDF embedding.
void openExternalUrl(String url) {
  web.window.open(url, '_blank', 'noopener,noreferrer');
}

/// Real inline PDF viewer on Flutter Web using an embedded browser iframe
/// backed by a short-lived private Supabase Storage signed URL.
class InlinePdfViewer extends StatefulWidget {
  const InlinePdfViewer({super.key, required this.url, required this.title});
  final String url;
  final String title;

  @override
  State<InlinePdfViewer> createState() => _InlinePdfViewerState();
}

class _InlinePdfViewerState extends State<InlinePdfViewer> {
  late final String _viewType;
  web.HTMLIFrameElement? _iframe;

  @override
  void initState() {
    super.initState();
    _viewType =
        'vmipl-pdf-${widget.url.hashCode}-${DateTime.now().microsecondsSinceEpoch}';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final iframe = web.HTMLIFrameElement()
        ..src = widget.url
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.backgroundColor = '#ffffff'
        ..title = widget.title;
      _iframe = iframe;
      return iframe;
    });
  }

  @override
  void didUpdateWidget(covariant InlinePdfViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url && _iframe != null) {
      _iframe!.src = widget.url;
    }
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
