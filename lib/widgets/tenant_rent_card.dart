import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/mypulse_models.dart';

class TenantRentCard extends StatelessWidget {
  final TenantRentItem tenant;
  final NumberFormat inrFormat;
  final VoidCallback onPreviewAndSend;
  final VoidCallback onMarkReceived;

  const TenantRentCard({
    super.key,
    required this.tenant,
    required this.inrFormat,
    required this.onPreviewAndSend,
    required this.onMarkReceived,
  });

  @override
  Widget build(BuildContext context) {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final isOverdue =
        !tenant.received && tenant.dueDate.compareTo(todayStr) < 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${tenant.name} • ${tenant.floor}',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Due: ${tenant.dueDate} • +91 ${tenant.phone}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isOverdue ? Colors.red.shade600 : Colors.grey,
                          fontWeight:
                              isOverdue ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      inrFormat.format(tenant.totalDue),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: (tenant.received
                                ? Colors.green
                                : isOverdue
                                    ? Colors.red
                                    : Colors.amber)
                            .withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tenant.received
                            ? 'Received ✓'
                            : isOverdue
                                ? 'Overdue'
                                : 'Due Soon',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tenant.received
                              ? Colors.green.shade700
                              : isOverdue
                                  ? Colors.red.shade700
                                  : Colors.amber.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('Rent: ${inrFormat.format(tenant.rent)}',
                      style: const TextStyle(fontSize: 11)),
                ),
                if (tenant.electricity > 0)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('Elec: ${inrFormat.format(tenant.electricity)}',
                        style: const TextStyle(fontSize: 11)),
                  ),
                if (tenant.maintenance > 0)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                        'Maint: ${inrFormat.format(tenant.maintenance)}',
                        style: const TextStyle(fontSize: 11)),
                  ),
                if (tenant.other > 0)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('Other: ${inrFormat.format(tenant.other)}',
                        style: const TextStyle(fontSize: 11)),
                  ),
              ],
            ),
            if (tenant.lastReminded != null) ...[
              const SizedBox(height: 4),
              Text(
                'Last reminded on ${tenant.lastReminded}',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                    ),
                    onPressed: onPreviewAndSend,
                    icon: const Icon(Icons.send, size: 16),
                    label: const Text('Preview & Send'),
                  ),
                ),
                if (!tenant.received) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: onMarkReceived,
                    icon: const Icon(Icons.check, size: 16),
                    label: const Text('Received'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
