import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class TransactionFilterBar extends StatelessWidget {
  final String selectedMonth;
  final List<String> availableMonths;
  final ValueChanged<String> onMonthChanged;

  final String selectedMode;
  final ValueChanged<String> onModeChanged;

  final String selectedType; // 'ALL' | 'debit' | 'credit'
  final ValueChanged<String> onTypeChanged;

  final String sortBy; // 'date_desc' | 'date_asc' | 'amount_desc' | 'amount_asc'
  final ValueChanged<String> onSortChanged;

  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearFilters;
  final bool hasActiveFilters;

  const TransactionFilterBar({
    super.key,
    required this.selectedMonth,
    required this.availableMonths,
    required this.onMonthChanged,
    required this.selectedMode,
    required this.onModeChanged,
    required this.selectedType,
    required this.onTypeChanged,
    required this.sortBy,
    required this.onSortChanged,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearFilters,
    required this.hasActiveFilters,
  });

  static const List<String> modes = [
    'ALL',
    'UPI',
    'Credit Card',
    'Debit Card',
    'NetBanking',
    'AutoPay',
  ];

  String _formatMonthLabel(String ym) {
    if (ym == 'ALL') return 'All Months';
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final year = int.tryParse(parts[0]) ?? 2026;
    final month = int.tryParse(parts[1]) ?? 1;
    return DateFormat('MMM yyyy').format(DateTime(year, month));
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Search Input + Month Dropdown
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    decoration: InputDecoration(
                      hintText: 'Search payee, bank, note, SMS...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                searchController.clear();
                                onSearchChanged('');
                              },
                            )
                          : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: availableMonths.contains(selectedMonth)
                          ? selectedMonth
                          : 'ALL',
                      icon: const Icon(Icons.calendar_month, size: 18),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                      items: availableMonths
                          .map((ym) => DropdownMenuItem(
                                value: ym,
                                child: Text(_formatMonthLabel(ym)),
                              ))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) onMonthChanged(val);
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Row 2: Type Filter (All / Expenses / Income) + Sort Dropdown
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('All', style: TextStyle(fontSize: 11)),
                          selected: selectedType == 'ALL',
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => onTypeChanged('ALL'),
                        ),
                        const SizedBox(width: 6),
                        ChoiceChip(
                          label: const Text('Expenses',
                              style: TextStyle(fontSize: 11)),
                          selected: selectedType == 'debit',
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => onTypeChanged('debit'),
                        ),
                        const SizedBox(width: 6),
                        ChoiceChip(
                          label: const Text('Income',
                              style: TextStyle(fontSize: 11)),
                          selected: selectedType == 'credit',
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => onTypeChanged('credit'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: sortBy,
                      icon: const Icon(Icons.sort, size: 16),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'date_desc', child: Text('Newest First')),
                        DropdownMenuItem(
                            value: 'date_asc', child: Text('Oldest First')),
                        DropdownMenuItem(
                            value: 'amount_desc', child: Text('Highest ₹')),
                        DropdownMenuItem(
                            value: 'amount_asc', child: Text('Lowest ₹')),
                      ],
                      onChanged: (val) {
                        if (val != null) onSortChanged(val);
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Row 3: Payment Mode Filter Chips + Reset
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: modes.map((m) {
                        final isSelected = selectedMode == m;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            label: Text(
                              m == 'ALL' ? 'All Modes' : m,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: isSelected,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => onModeChanged(m),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                if (hasActiveFilters)
                  TextButton.icon(
                    onPressed: onClearFilters,
                    icon: const Icon(Icons.filter_alt_off, size: 16),
                    label: const Text('Reset', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
