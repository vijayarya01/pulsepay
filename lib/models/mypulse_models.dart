class TransactionItem {
  final String id;
  final String payee;
  final String mode;
  final double amount;
  final String date; // YYYY-MM-DD
  final String category;
  final String type; // 'debit' | 'credit'
  final String bank;
  final String rawSms;
  final String description;

  TransactionItem({
    required this.id,
    required this.payee,
    required this.mode,
    required this.amount,
    required this.date,
    required this.category,
    required this.type,
    required this.bank,
    required this.rawSms,
    this.description = '',
  });

  TransactionItem copyWith({
    String? id,
    String? payee,
    String? mode,
    double? amount,
    String? date,
    String? category,
    String? type,
    String? bank,
    String? rawSms,
    String? description,
  }) {
    return TransactionItem(
      id: id ?? this.id,
      payee: payee ?? this.payee,
      mode: mode ?? this.mode,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      category: category ?? this.category,
      type: type ?? this.type,
      bank: bank ?? this.bank,
      rawSms: rawSms ?? this.rawSms,
      description: description ?? this.description,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'payee': payee,
        'mode': mode,
        'amount': amount,
        'date': date,
        'category': category,
        'type': type,
        'bank': bank,
        'rawSms': rawSms,
        'description': description,
      };

  factory TransactionItem.fromJson(Map<String, dynamic> j) => TransactionItem(
        id: j['id'] ?? '',
        payee: j['payee'] ?? 'Merchant',
        mode: j['mode'] ?? 'UPI',
        amount: (j['amount'] as num?)?.toDouble() ?? 0.0,
        date: j['date'] ?? '2026-12-01',
        category: j['category'] ?? 'Other',
        type: j['type'] ?? 'debit',
        bank: j['bank'] ?? 'Bank SMS',
        rawSms: j['rawSms'] ?? '',
        description: j['description'] ?? '',
      );
}

class BillReminder {
  final String id;
  final String title;
  final double amount;
  final String dueDate;
  final String mode;
  bool paid;

  BillReminder({
    required this.id,
    required this.title,
    required this.amount,
    required this.dueDate,
    required this.mode,
    this.paid = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'amount': amount,
        'dueDate': dueDate,
        'mode': mode,
        'paid': paid,
      };

  factory BillReminder.fromJson(Map<String, dynamic> j) => BillReminder(
        id: j['id'] ?? '',
        title: j['title'] ?? '',
        amount: (j['amount'] as num?)?.toDouble() ?? 0.0,
        dueDate: j['dueDate'] ?? '2026-12-05',
        mode: j['mode'] ?? 'UPI',
        paid: j['paid'] == true,
      );
}

class TenantRentItem {
  final String id;
  final String name;
  final String floor;
  final String phone;
  final String dueDate; // YYYY-MM-DD
  final double rent;
  final double electricity;
  final double maintenance;
  final double other;
  bool received;
  String? lastReminded;

  TenantRentItem({
    required this.id,
    required this.name,
    required this.floor,
    required this.phone,
    required this.dueDate,
    required this.rent,
    this.electricity = 0,
    this.maintenance = 0,
    this.other = 0,
    this.received = false,
    this.lastReminded,
  });

  double get totalDue => rent + electricity + maintenance + other;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'floor': floor,
        'phone': phone,
        'dueDate': dueDate,
        'rent': rent,
        'electricity': electricity,
        'maintenance': maintenance,
        'other': other,
        'received': received,
        'lastReminded': lastReminded,
      };

  factory TenantRentItem.fromJson(Map<String, dynamic> j) => TenantRentItem(
        id: j['id'] ?? '',
        name: j['name'] ?? 'Tenant',
        floor: j['floor'] ?? 'Ground Floor',
        phone: j['phone'] ?? '',
        dueDate: j['dueDate'] ?? '2026-12-05',
        rent: (j['rent'] as num?)?.toDouble() ?? 0.0,
        electricity: (j['electricity'] as num?)?.toDouble() ?? 0.0,
        maintenance: (j['maintenance'] as num?)?.toDouble() ?? 0.0,
        other: (j['other'] as num?)?.toDouble() ?? 0.0,
        received: j['received'] == true,
        lastReminded: j['lastReminded'],
      );
}
