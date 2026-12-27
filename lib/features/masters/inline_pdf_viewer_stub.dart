import 'package:flutter/material.dart';

void openExternalUrl(String url) {
  // Handled by native PDF viewer on mobile/desktop.
}

class InlinePdfViewer extends StatelessWidget {
  const InlinePdfViewer({super.key, required this.url, required this.title});
  final String url;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text('Inline PDF preview ($title) available on Web / Android viewer.'),
    );
  }
}
