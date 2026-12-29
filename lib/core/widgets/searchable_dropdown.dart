/// Reusable Searchable Dropdown Field for VMIPL ProTrack (Stage 3.1).
///
/// Supports:
///  - Dropdown arrow & clear button
///  - Case-insensitive partial matching on primary title & secondary subtitle
///  - Touch-friendly modal/dialog list with keyboard focus
///  - Optional explicit "+ Add New" callback for authorized Master Admin only
///  - Clean empty-results state
library;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class SearchableDropdownItem<T> {
  const SearchableDropdownItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.searchText,
  });

  final T value;
  final String label;
  final String? subtitle;
  final String? searchText;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return label.toLowerCase().contains(q) ||
        (subtitle ?? '').toLowerCase().contains(q) ||
        (searchText ?? '').toLowerCase().contains(q);
  }
}

class SearchableDropdownField<T> extends StatelessWidget {
  const SearchableDropdownField({
    super.key,
    required this.label,
    required this.items,
    required this.value,
    required this.onChanged,
    this.hintText = 'Tap to search & select...',
    this.prefixIcon,
    this.allowClear = true,
    this.enabled = true,
    this.onAddNew,
    this.addNewLabel = 'Add New',
  });

  final String label;
  final List<SearchableDropdownItem<T>> items;
  final T? value;
  final ValueChanged<T?> onChanged;
  final String hintText;
  final IconData? prefixIcon;
  final bool allowClear;
  final bool enabled;
  final VoidCallback? onAddNew;
  final String addNewLabel;

  @override
  Widget build(BuildContext context) {
    final selected = items.where((i) => i.value == value).firstOrNull;
    final displayText = selected == null
        ? ''
        : (selected.subtitle != null && selected.subtitle!.isNotEmpty
            ? '${selected.label} — ${selected.subtitle}'
            : selected.label);

    return InkWell(
      onTap: enabled ? () => _openPicker(context) : null,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        isEmpty: selected == null,
        decoration: InputDecoration(
          labelText: label,
          hintText: hintText,
          enabled: enabled,
          prefixIcon: prefixIcon != null ? Icon(prefixIcon) : null,
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (allowClear && selected != null && enabled)
                IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => onChanged(null),
                ),
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(Icons.arrow_drop_down),
              ),
            ],
          ),
        ),
        child: Text(
          displayText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: selected != null ? FontWeight.w600 : FontWeight.w400,
            color: selected != null
                ? AppColors.textPrimary
                : AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  Future<void> _openPicker(BuildContext context) async {
    final picked = await showDialog<T>(
      context: context,
      builder: (ctx) => _SearchablePickerDialog<T>(
        title: label,
        items: items,
        selectedValue: value,
        onAddNew: onAddNew,
        addNewLabel: addNewLabel,
      ),
    );
    if (picked != null) {
      onChanged(picked);
    }
  }
}

class _SearchablePickerDialog<T> extends StatefulWidget {
  const _SearchablePickerDialog({
    required this.title,
    required this.items,
    required this.selectedValue,
    this.onAddNew,
    required this.addNewLabel,
  });

  final String title;
  final List<SearchableDropdownItem<T>> items;
  final T? selectedValue;
  final VoidCallback? onAddNew;
  final String addNewLabel;

  @override
  State<_SearchablePickerDialog<T>> createState() =>
      _SearchablePickerDialogState<T>();
}

class _SearchablePickerDialogState<T>
    extends State<_SearchablePickerDialog<T>> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.items.where((i) => i.matches(_query)).toList();

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
              decoration: const BoxDecoration(
                color: AppColors.navy,
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Select ${widget.title.replaceAll('*', '').trim()}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Type to filter...',
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.search_off,
                                size: 36, color: AppColors.textMuted),
                            const SizedBox(height: 8),
                            Text(
                              'No matching results for "$_query"',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (widget.onAddNew != null) ...[
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  widget.onAddNew!();
                                },
                                icon: const Icon(Icons.add),
                                label: Text(widget.addNewLabel),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final item = filtered[idx];
                        final isSelected = item.value == widget.selectedValue;
                        return ListTile(
                          selected: isSelected,
                          selectedTileColor: AppColors.blueSoft,
                          title: Text(
                            item.label,
                            style: TextStyle(
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              fontSize: (item.subtitle == null ||
                                      item.subtitle!.isEmpty)
                                  ? 16.5
                                  : 14.5,
                            ),
                          ),
                          subtitle: item.subtitle != null &&
                                  item.subtitle!.isNotEmpty
                              ? Text(item.subtitle!,
                                  style: const TextStyle(fontSize: 12.5))
                              : null,
                          trailing: isSelected
                              ? const Icon(Icons.check_circle,
                                  color: AppColors.green)
                              : null,
                          onTap: () => Navigator.pop(context, item.value),
                        );
                      },
                    ),
            ),
            if (widget.onAddNew != null)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onAddNew!();
                    },
                    icon: const Icon(Icons.add),
                    label: Text(widget.addNewLabel),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
