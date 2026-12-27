import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/entities/entities.dart';

/// Pure search filter supporting part number, description, and customer name.
/// Case-insensitive and designed to handle 2,000+ parts smoothly.
List<PartItem> filterPartsCatalog({
  required List<PartItem> allParts,
  required String query,
}) {
  final q = query.trim().toLowerCase();
  return allParts
      .where((p) =>
          p.isActive &&
          (q.isEmpty ||
              p.partNumber.toLowerCase().contains(q) ||
              p.partName.toLowerCase().contains(q) ||
              p.customerName.toLowerCase().contains(q)))
      .toList(growable: false);
}

/// Bounded searchable part selection dialog/sheet for industrial tablets.
/// Replaces unscalable DropdownButtonFormField for catalogs with 2,000+ parts.
Future<PartItem?> showSearchablePartPicker({
  required BuildContext context,
  required List<PartItem> allParts,
  required List<String> recentPartIds,
  required AppStrings strings,
  PartItem? current,
}) {
  return showDialog<PartItem>(
    context: context,
    builder: (ctx) => _PartPickerDialog(
      allParts: allParts,
      recentPartIds: recentPartIds,
      strings: strings,
      current: current,
    ),
  );
}

class _PartPickerDialog extends StatefulWidget {
  const _PartPickerDialog({
    required this.allParts,
    required this.recentPartIds,
    required this.strings,
    this.current,
  });

  final List<PartItem> allParts;
  final List<String> recentPartIds;
  final AppStrings strings;
  final PartItem? current;

  @override
  State<_PartPickerDialog> createState() => _PartPickerDialogState();
}

class _PartPickerDialogState extends State<_PartPickerDialog> {
  final _ctrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final filtered = filterPartsCatalog(
      allParts: widget.allParts,
      query: _query,
    );
    final recentParts = _query.isEmpty
        ? widget.recentPartIds
            .map((id) => widget.allParts
                .where((p) => p.id == id && p.isActive)
                .firstOrNull)
            .whereType<PartItem>()
            .toList()
        : const <PartItem>[];

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.partSelection,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: s.searchPartHint,
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() {
                            _ctrl.clear();
                            _query = '';
                          }),
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              if (recentParts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  s.recentParts,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: recentParts
                      .map(
                        (p) => ActionChip(
                          avatar: const Icon(Icons.history, size: 15),
                          label: Text(p.partNumber),
                          onPressed: () => Navigator.pop(context, p),
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                '${filtered.length} matching part(s)',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: filtered.isEmpty
                    ? Center(child: Text(s.emptyHistory))
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final p = filtered[idx];
                          final selected = widget.current?.id == p.id;
                          return ListTile(
                            selected: selected,
                            selectedTileColor: AppColors.blueSoft,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.navy.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.settings_outlined,
                                size: 20,
                                color: AppColors.navy,
                              ),
                            ),
                            title: Text(
                              '${p.partNumber} — ${p.partName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              '${p.customerName} • ${p.drawingNumber} (${p.drawingRevision})',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            trailing: selected
                                ? const Icon(Icons.check_circle,
                                    color: AppColors.blue)
                                : const Icon(Icons.chevron_right,
                                    color: AppColors.textMuted),
                            onTap: () => Navigator.pop(context, p),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
