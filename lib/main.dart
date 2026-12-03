import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:notification_listener_service/notification_event.dart';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models/mypulse_models.dart';
import 'services/bank_sms_parser.dart';
import 'widgets/analytics_section.dart';
import 'widgets/filter_bar.dart';
import 'widgets/tenant_rent_card.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyPulseApp());
}

class MyPulseApp extends StatefulWidget {
  const MyPulseApp({super.key});

  @override
  State<MyPulseApp> createState() => _MyPulseAppState();
}

class _MyPulseAppState extends State<MyPulseApp> {
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('mypulse_theme_mode') ?? 'system';
    setState(() {
      _themeMode = saved == 'light'
          ? ThemeMode.light
          : saved == 'dark'
              ? ThemeMode.dark
              : ThemeMode.system;
    });
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final prefs = await SharedPreferences.getInstance();
    final val = mode == ThemeMode.light
        ? 'light'
        : mode == ThemeMode.dark
            ? 'dark'
            : 'system';
    await prefs.setString('mypulse_theme_mode', val);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MyPulse',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0D9488),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0D9488),
        brightness: Brightness.dark,
      ),
      home: MyPulseHome(
        themeMode: _themeMode,
        onChangeThemeMode: _setThemeMode,
      ),
    );
  }
}

class MyPulseHome extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onChangeThemeMode;

  const MyPulseHome({
    super.key,
    required this.themeMode,
    required this.onChangeThemeMode,
  });

  @override
  State<MyPulseHome> createState() => _MyPulseHomeState();
}

class _MyPulseHomeState extends State<MyPulseHome>
    with WidgetsBindingObserver {
  static const String _storageKey = 'mypulse_flutter_v5';

  int _tabIndex = 0;
  bool _consentAccepted = false;
  bool _androidListenerGranted = false;
  bool _isExporting = false;
  double? _monthlyBudget; // null = Not set by user
  String? _lastAutoBanner;

  String _selectedMonth = 'ALL';
  String _selectedMode = 'ALL';
  String _selectedType = 'ALL';
  String _sortBy = 'date_desc';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  StreamSubscription<ServiceNotificationEvent>? _notifSub;
  StreamSubscription<Uri>? _deepLinkSub;
  final AppLinks _appLinks = AppLinks();

  List<TransactionItem> _transactions = [];
  List<BillReminder> _reminders = [];
  List<TenantRentItem> _tenants = [];

  final _inrFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadState();
    _initDeepLinks();
    _initAndroidNotificationListener();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notifSub?.cancel();
    _deepLinkSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !kIsWeb &&
        Platform.isAndroid) {
      _initAndroidNotificationListener();
    }
  }

  List<String> get _availableMonths {
    final set = <String>{'ALL'};
    for (final tx in _transactions) {
      if (tx.date.length >= 7) set.add(tx.date.substring(0, 7));
    }
    final list = set.where((e) => e != 'ALL').toList()
      ..sort((a, b) => b.compareTo(a));
    return ['ALL', ...list];
  }

  List<TransactionItem> get _monthScopedTransactions {
    if (_selectedMonth == 'ALL') return _transactions;
    return _transactions
        .where((t) => t.date.startsWith(_selectedMonth))
        .toList();
  }

  List<TransactionItem> get _filteredTransactions {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _monthScopedTransactions.where((t) {
      final modeMatch = _selectedMode == 'ALL' ||
          t.mode.toLowerCase() == _selectedMode.toLowerCase();
      if (!modeMatch) return false;

      final typeMatch = _selectedType == 'ALL' || t.type == _selectedType;
      if (!typeMatch) return false;

      if (q.isEmpty) return true;
      final hay =
          '${t.payee} ${t.bank} ${t.category} ${t.mode} ${t.description} ${t.rawSms}'
              .toLowerCase();
      return hay.contains(q);
    }).toList();

    filtered.sort((a, b) {
      switch (_sortBy) {
        case 'date_asc':
          return a.date.compareTo(b.date);
        case 'amount_desc':
          return b.amount.compareTo(a.amount);
        case 'amount_asc':
          return a.amount.compareTo(b.amount);
        case 'date_desc':
        default:
          return b.date.compareTo(a.date);
      }
    });
    return filtered;
  }

  bool get _hasActiveFilters =>
      _selectedMonth != 'ALL' ||
      _selectedMode != 'ALL' ||
      _selectedType != 'ALL' ||
      _sortBy != 'date_desc' ||
      _searchQuery.trim().isNotEmpty;

  void _resetFilters() {
    setState(() {
      _selectedMonth = 'ALL';
      _selectedMode = 'ALL';
      _selectedType = 'ALL';
      _sortBy = 'date_desc';
      _searchQuery = '';
      _searchController.clear();
    });
  }

  Future<void> _loadState() async {
    final prefs = await SharedPreferences.getInstance();
    final consent = prefs.getBool('${_storageKey}_consent') ?? false;
    final budget = prefs.getDouble('${_storageKey}_budget');
    final rawTx = prefs.getString('${_storageKey}_tx');
    final rawRem = prefs.getString('${_storageKey}_rem');
    final rawTen = prefs.getString('${_storageKey}_tenants');

    setState(() {
      _consentAccepted = consent;
      _monthlyBudget = (budget != null && budget > 0) ? budget : null;
      _transactions = rawTx != null
          ? (jsonDecode(rawTx) as List)
              .map((e) => TransactionItem.fromJson(e as Map<String, dynamic>))
              .toList()
          : _defaultTransactions();
      _reminders = rawRem != null
          ? (jsonDecode(rawRem) as List)
              .map((e) => BillReminder.fromJson(e as Map<String, dynamic>))
              .toList()
          : _defaultReminders();
      _tenants = rawTen != null
          ? (jsonDecode(rawTen) as List)
              .map((e) => TenantRentItem.fromJson(e as Map<String, dynamic>))
              .toList()
          : _defaultTenants();
    });
  }

  Future<void> _saveState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('${_storageKey}_consent', _consentAccepted);
    if (_monthlyBudget != null && _monthlyBudget! > 0) {
      await prefs.setDouble('${_storageKey}_budget', _monthlyBudget!);
    } else {
      await prefs.remove('${_storageKey}_budget');
    }
    await prefs.setString(
      '${_storageKey}_tx',
      jsonEncode(_transactions.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      '${_storageKey}_rem',
      jsonEncode(_reminders.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      '${_storageKey}_tenants',
      jsonEncode(_tenants.map((e) => e.toJson()).toList()),
    );
  }

  List<TransactionItem> _defaultTransactions() => [
        TransactionItem(
          id: 'tx-1',
          payee: 'Swiggy',
          mode: 'UPI',
          amount: 485,
          date: '2026-12-01',
          category: 'Food & Dining',
          type: 'debit',
          bank: 'HDFC Bank',
          description: 'Dinner order',
          rawSms:
              'Sent Rs.485.00 from HDFC Bank A/C *4821 via UPI to Swiggy on 01-12-26.',
        ),
        TransactionItem(
          id: 'tx-2',
          payee: 'Monthly Salary',
          mode: 'NetBanking',
          amount: 85000,
          date: '2026-12-01',
          category: 'Salary',
          type: 'credit',
          bank: 'HDFC Bank',
          description: 'December salary credit',
          rawSms:
              'INR 85,000.00 credited to HDFC Bank A/c *4821 towards Salary on 01-12-26.',
        ),
        TransactionItem(
          id: 'tx-3',
          payee: 'Blinkit',
          mode: 'UPI',
          amount: 1120,
          date: '2026-11-30',
          category: 'Groceries',
          type: 'debit',
          bank: 'HDFC Bank',
          description: 'Weekly fruits & milk',
          rawSms:
              'Rs.1120.00 debited from HDFC Bank A/c *4821 via UPI to Blinkit on 30-11-26.',
        ),
        TransactionItem(
          id: 'tx-4',
          payee: 'Amazon India',
          mode: 'Credit Card',
          amount: 4599,
          date: '2026-11-29',
          category: 'Shopping',
          type: 'debit',
          bank: 'ICICI Bank',
          rawSms:
              'ICICI Bank Credit Card XX9012 debited for INR 4,599.00 at Amazon India on 29-11-26.',
        ),
      ];

  List<BillReminder> _defaultReminders() => [
        BillReminder(
          id: 'rem-1',
          title: 'HDFC Credit Card Bill',
          amount: 14250,
          dueDate: '2026-12-03',
          mode: 'NetBanking',
        ),
        BillReminder(
          id: 'rem-2',
          title: 'Airtel Fiber Broadband',
          amount: 1179,
          dueDate: '2026-12-05',
          mode: 'UPI',
        ),
      ];

  List<TenantRentItem> _defaultTenants() => [
        TenantRentItem(
          id: 'ten-1',
          name: 'Rahul Sharma',
          floor: '1st Floor',
          phone: '9876543210',
          dueDate: '2026-11-28',
          rent: 14000,
          electricity: 1650,
          maintenance: 500,
          other: 0,
          received: false,
          lastReminded: '2026-11-29',
        ),
        TenantRentItem(
          id: 'ten-2',
          name: 'Priya Verma',
          floor: '2nd Floor',
          phone: '9811223344',
          dueDate: '2026-12-05',
          rent: 12500,
          electricity: 1280,
          maintenance: 500,
          other: 200,
          received: false,
        ),
      ];

  // --------------------------------------------------------------------------
  // FAST CLIPBOARD PARSER WITH RETRY (FIXES STALE/DELAYED COPY-PASTE)
  // --------------------------------------------------------------------------

  Future<void> _pasteAndParseFromClipboard() async {
    String text = '';
    for (int attempt = 0; attempt < 3; attempt++) {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      text = data?.text?.trim() ?? '';
      if (text.isNotEmpty) break;
      await Future.delayed(const Duration(milliseconds: 120));
    }

    if (text.isEmpty) {
      _showSnack(
        'Clipboard is empty. Copy a bank SMS first, then tap Paste Clipboard.',
        isError: true,
      );
      return;
    }

    final parsed = BankSmsParser.parse(text);
    if (parsed == null || parsed.isOtpBlocked) {
      _showSnack(
        'Security Guard: OTP or non-transaction text blocked.',
        isError: true,
      );
      return;
    }
    if (parsed.amount <= 0) {
      _showSnack(
        'Could not detect ₹ amount in clipboard text. Opening SMS Parser...',
        isError: true,
      );
      _openSmsParserDialog(initialSms: text);
      return;
    }

    _ingestIncomingSms(text, sourceLabel: 'Clipboard', allowDuplicate: true);
  }

  // --------------------------------------------------------------------------
  // BUDGET DIALOG (FIXES HARDCODED 45000 BUDGET)
  // --------------------------------------------------------------------------

  void _openBudgetDialog() {
    final ctrl = TextEditingController(
      text: _monthlyBudget != null ? _monthlyBudget!.toStringAsFixed(0) : '',
    );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set Monthly Spending Budget'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Monthly Budget (₹)',
            hintText: 'Leave empty to clear budget',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => _monthlyBudget = null);
              _saveState();
              Navigator.pop(ctx);
              _showSnack('Monthly budget cleared.');
            },
            child: const Text('Clear'),
          ),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(ctrl.text.trim());
              setState(() {
                _monthlyBudget = (val != null && val > 0) ? val : null;
              });
              _saveState();
              Navigator.pop(ctx);
              _showSnack(_monthlyBudget != null
                  ? 'Monthly budget set to ${_inrFormat.format(_monthlyBudget)}'
                  : 'Monthly budget cleared.');
            },
            child: const Text('Save Budget'),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------------------
  // ADD / EDIT INCOME & EXPENSE MODAL (WITH OPTIONAL DESCRIPTION)
  // --------------------------------------------------------------------------

  void _openTransactionFormDialog({
    required String defaultType, // 'debit' | 'credit'
    TransactionItem? existing,
  }) {
    final isEdit = existing != null;
    String type = existing?.type ?? defaultType;
    final payeeCtrl = TextEditingController(text: existing?.payee ?? '');
    final amountCtrl = TextEditingController(
        text: existing != null ? existing.amount.toStringAsFixed(0) : '');
    final dateCtrl = TextEditingController(
        text: existing?.date ??
            DateFormat('yyyy-MM-dd').format(DateTime.now()));
    final bankCtrl =
        TextEditingController(text: existing?.bank ?? 'Manual Entry');
    final descCtrl = TextEditingController(text: existing?.description ?? '');

    String mode = existing?.mode ?? 'UPI';
    String category = existing?.category ??
        (type == 'credit' ? 'Salary' : 'Food & Dining');

    const debitCategories = [
      'Food & Dining',
      'Groceries',
      'Shopping',
      'Bills & Utilities',
      'Transport',
      'Other',
    ];
    const creditCategories = [
      'Salary',
      'Rental Income',
      'Income / Refund',
      'Business / Consulting',
      'Other',
    ];
    const modes = ['UPI', 'Credit Card', 'Debit Card', 'NetBanking', 'AutoPay'];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final cats = type == 'credit' ? creditCategories : debitCategories;
          if (!cats.contains(category)) category = cats.first;

          return AlertDialog(
            title: Text(isEdit
                ? 'Edit ${type == 'credit' ? 'Income' : 'Expense'}'
                : type == 'credit'
                    ? 'Add Monthly Income'
                    : 'Log Expense'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'debit', label: Text('Expense')),
                      ButtonSegment(value: 'credit', label: Text('Income')),
                    ],
                    selected: {type},
                    onSelectionChanged: (sel) {
                      setModalState(() {
                        type = sel.first;
                        category = type == 'credit'
                            ? creditCategories.first
                            : debitCategories.first;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: payeeCtrl,
                    decoration: InputDecoration(
                      labelText: type == 'credit'
                          ? 'Income Source (e.g. Salary, Rent)'
                          : 'Payee / Merchant',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Amount (₹)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: dateCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Date (YYYY-MM-DD)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: category,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: cats
                              .map((c) => DropdownMenuItem(
                                  value: c, child: Text(c)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => category = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: modes.contains(mode) ? mode : modes.first,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Mode',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: modes
                              .map((m) => DropdownMenuItem(
                                  value: m, child: Text(m)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => mode = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bankCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bank / Account Label',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description / Notes (Optional)',
                      hintText: 'Add reference note, invoice #, or purpose...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final payee = payeeCtrl.text.trim();
                  final amount =
                      double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                  if (payee.isEmpty || amount <= 0) {
                    _showSnack('Enter a valid source/payee and ₹ amount.',
                        isError: true);
                    return;
                  }
                  final date = dateCtrl.text.trim().isEmpty
                      ? DateFormat('yyyy-MM-dd').format(DateTime.now())
                      : dateCtrl.text.trim();
                  final bank = bankCtrl.text.trim().isEmpty
                      ? 'Manual Entry'
                      : bankCtrl.text.trim();
                  final desc = descCtrl.text.trim();

                  setState(() {
                    if (isEdit) {
                      final idx = _transactions
                          .indexWhere((e) => e.id == existing.id);
                      if (idx != -1) {
                        _transactions[idx] = existing.copyWith(
                          payee: payee,
                          amount: amount,
                          date: date,
                          category: category,
                          mode: mode,
                          type: type,
                          bank: bank,
                          description: desc,
                        );
                      }
                    } else {
                      _transactions.insert(
                        0,
                        TransactionItem(
                          id: 'tx-${DateTime.now().millisecondsSinceEpoch}',
                          payee: payee,
                          mode: mode,
                          amount: amount,
                          date: date,
                          category: category,
                          type: type,
                          bank: bank,
                          description: desc,
                          rawSms:
                              'Manual ${type == 'credit' ? 'income' : 'expense'}: $payee (${_inrFormat.format(amount)})',
                        ),
                      );
                    }
                  });
                  _saveState();
                  Navigator.pop(ctx);
                  _showSnack(isEdit
                      ? 'Updated $payee'
                      : 'Saved ${type == 'credit' ? 'income' : 'expense'}: $payee');
                },
                child: Text(isEdit ? 'Update' : 'Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  // --------------------------------------------------------------------------
  // ADD / EDIT / DELETE BILL & EMI REMINDERS
  // --------------------------------------------------------------------------

  void _openBillReminderDialog({BillReminder? existing}) {
    final isEdit = existing != null;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
        text: existing != null ? existing.amount.toStringAsFixed(0) : '');
    final dueCtrl = TextEditingController(
        text: existing?.dueDate ??
            DateFormat('yyyy-MM-dd').format(DateTime.now()));
    String mode = existing?.mode ?? 'UPI';
    const modes = ['UPI', 'NetBanking', 'Credit Card', 'AutoPay'];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(isEdit ? 'Edit Bill Reminder' : 'Add Bill / EMI Reminder'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Bill / EMI Title',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Amount (₹)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dueCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Due Date (YYYY-MM-DD)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: modes.contains(mode) ? mode : 'UPI',
                  decoration: const InputDecoration(
                    labelText: 'Payment Mode',
                    border: OutlineInputBorder(),
                  ),
                  items: modes
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => mode = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final title = titleCtrl.text.trim();
                final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                if (title.isEmpty || amt <= 0) {
                  _showSnack('Enter bill title and valid amount.',
                      isError: true);
                  return;
                }
                setState(() {
                  if (isEdit) {
                    final idx =
                        _reminders.indexWhere((r) => r.id == existing.id);
                    if (idx != -1) {
                      _reminders[idx] = BillReminder(
                        id: existing.id,
                        title: title,
                        amount: amt,
                        dueDate: dueCtrl.text.trim(),
                        mode: mode,
                        paid: existing.paid,
                      );
                    }
                  } else {
                    _reminders.insert(
                      0,
                      BillReminder(
                        id: 'rem-${DateTime.now().millisecondsSinceEpoch}',
                        title: title,
                        amount: amt,
                        dueDate: dueCtrl.text.trim(),
                        mode: mode,
                      ),
                    );
                  }
                });
                _saveState();
                Navigator.pop(ctx);
                _showSnack(isEdit ? 'Updated bill reminder' : 'Added bill reminder');
              },
              child: Text(isEdit ? 'Update' : 'Save Bill'),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // CSV EXPORT & JSON BACKUP
  // --------------------------------------------------------------------------

  String _escapeCsvField(String value) {
    final sanitized = value.replaceAll('\r', ' ').replaceAll('\n', ' ');
    if (sanitized.contains(',') || sanitized.contains('"')) {
      return '"${sanitized.replaceAll('"', '""')}"';
    }
    return sanitized;
  }

  Future<void> _exportTransactionsCsv() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final rows = <String>[
        'ID,Date,Payee,Category,Payment Mode,Type,Amount (INR),Bank,Description,Raw SMS',
      ];
      for (final tx in _transactions) {
        rows.add([
          _escapeCsvField(tx.id),
          _escapeCsvField(tx.date),
          _escapeCsvField(tx.payee),
          _escapeCsvField(tx.category),
          _escapeCsvField(tx.mode),
          _escapeCsvField(tx.type),
          tx.amount.toStringAsFixed(2),
          _escapeCsvField(tx.bank),
          _escapeCsvField(tx.description),
          _escapeCsvField(tx.rawSms),
        ].join(','));
      }
      final csvContent = rows.join('\n');
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final fileName = 'mypulse_transactions_$stamp.csv';

      if (kIsWeb) {
        await Clipboard.setData(ClipboardData(text: csvContent));
        _showSnack('CSV copied to clipboard (Web mode).');
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsString(csvContent, flush: true);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv', name: fileName)],
        subject: 'MyPulse Transaction Ledger ($stamp)',
        text: 'MyPulse CSV export (${_transactions.length} transactions).',
      );
    } catch (e) {
      _showSnack('Could not export CSV: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportFullJsonBackup() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final backupPayload = {
        'app': 'MyPulse by Osvah Technology',
        'schemaVersion': 2,
        'exportedAt': DateTime.now().toIso8601String(),
        'monthlyBudget': _monthlyBudget,
        'transactions': _transactions.map((e) => e.toJson()).toList(),
        'reminders': _reminders.map((e) => e.toJson()).toList(),
        'tenants': _tenants.map((e) => e.toJson()).toList(),
      };

      final jsonString =
          const JsonEncoder.withIndent('  ').convert(backupPayload);
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final fileName = 'mypulse_backup_$stamp.json';

      if (kIsWeb) {
        await Clipboard.setData(ClipboardData(text: jsonString));
        _showSnack('JSON backup copied to clipboard (Web mode).');
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsString(jsonString, flush: true);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json', name: fileName)],
        subject: 'MyPulse Full JSON Backup ($stamp)',
        text: 'Local backup of MyPulse transactions, reminders, and tenants.',
      );
    } catch (e) {
      _showSnack('Could not export JSON backup: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  // --------------------------------------------------------------------------
  // ANDROID NOTIFICATION LISTENER & IOS DEEP LINKS
  // --------------------------------------------------------------------------

  Future<void> _initAndroidNotificationListener() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final granted = await NotificationListenerService.isPermissionGranted();
    setState(() => _androidListenerGranted = granted);
    if (granted) _startListeningNotifications();
  }

  Future<void> _requestAndroidNotificationAccess() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final granted = await NotificationListenerService.requestPermission();
    setState(() => _androidListenerGranted = granted);
    if (granted) {
      _startListeningNotifications();
      _showSnack('Live bank notification tracking enabled!');
    }
  }

  void _startListeningNotifications() {
    _notifSub?.cancel();
    _notifSub = NotificationListenerService.notificationsStream.listen(
      (ServiceNotificationEvent event) {
        if (event.hasRemoved == true) return;
        final pkg = (event.packageName ?? '').toLowerCase();
        const smsPackages = [
          'com.google.android.apps.messaging',
          'com.samsung.android.messaging',
          'com.android.mms',
        ];
        if (!smsPackages.contains(pkg)) return;

        _ingestIncomingSms(
          event.content ?? '',
          sender: event.title ?? '',
          sourceLabel: 'Android Alert',
        );
      },
    );
  }

  Future<void> _initDeepLinks() async {
    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) _handleDeepLink(initialUri);
      _deepLinkSub = _appLinks.uriLinkStream.listen(_handleDeepLink);
    } catch (_) {}
  }

  void _handleDeepLink(Uri uri) {
    final sms = uri.queryParameters['sms'] ??
        uri.queryParameters['text'] ??
        uri.queryParameters['body'];
    final sender = uri.queryParameters['sender'] ?? '';
    if (sms != null && sms.trim().isNotEmpty) {
      _ingestIncomingSms(sms, sender: sender, sourceLabel: 'iOS Shortcut');
    }
  }

  void _ingestIncomingSms(
    String rawSms, {
    String sender = '',
    String sourceLabel = 'Manual',
    bool allowDuplicate = false,
  }) {
    final parsed = BankSmsParser.parse(rawSms, sender: sender);
    if (parsed == null || parsed.isOtpBlocked || parsed.amount <= 0) return;
    if (!allowDuplicate &&
        _transactions.any((t) => t.rawSms.trim() == rawSms.trim())) {
      return;
    }

    final tx = TransactionItem(
      id: 'tx-${DateTime.now().millisecondsSinceEpoch}',
      payee: parsed.payee,
      mode: parsed.mode,
      amount: parsed.amount,
      date: parsed.date,
      category: parsed.category,
      type: parsed.type,
      bank: parsed.bank,
      rawSms: rawSms.trim(),
    );

    setState(() {
      _transactions.insert(0, tx);
      _lastAutoBanner =
          '${_inrFormat.format(tx.amount)} (${tx.payee} • ${tx.mode}) captured via $sourceLabel';
    });
    _saveState();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  // --------------------------------------------------------------------------
  // TENANT RENT REMINDER MODAL & ADD TENANT DIALOG
  // --------------------------------------------------------------------------

  String _composeTenantReminderText(TenantRentItem t) {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final isOverdue = t.dueDate.compareTo(todayStr) < 0 && !t.received;
    return [
      'Hi ${t.name},',
      isOverdue
          ? 'Gentle reminder: Your monthly rent & utility payment for *${t.floor}* (due on ${t.dueDate}) is overdue.'
          : 'Friendly reminder: Your monthly rent & utility payment for *${t.floor}* is due on *${t.dueDate}*.',
      '',
      '*Payment Breakdown:*',
      '• Monthly Rent: ${_inrFormat.format(t.rent)}',
      if (t.electricity > 0)
        '• Electricity Bill: ${_inrFormat.format(t.electricity)}',
      if (t.maintenance > 0)
        '• Maintenance: ${_inrFormat.format(t.maintenance)}',
      if (t.other > 0) '• Other Charges: ${_inrFormat.format(t.other)}',
      '------------------------',
      '*Total Payable: ${_inrFormat.format(t.totalDue)}*',
      '',
      'Please share the UPI payment screenshot once transferred. Thank you!',
    ].join('\n');
  }

  String _normalizeIndianPhone(String rawPhone) {
    final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    return digits.length == 10 ? '91$digits' : digits;
  }

  void _openTenantPreviewModal(TenantRentItem tenant) {
    final msgCtrl =
        TextEditingController(text: _composeTenantReminderText(tenant));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          24 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Rent Reminder • ${tenant.name}',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${tenant.floor} • +91 ${tenant.phone} • Total: ${_inrFormat.format(tenant.totalDue)}',
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: msgCtrl,
                maxLines: 10,
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  labelText: 'Editable WhatsApp / SMS Message',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: msgCtrl.text));
                      _showSnack('Reminder message copied!');
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy Text'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A)),
                    onPressed: () async {
                      final phone = _normalizeIndianPhone(tenant.phone);
                      final encoded = Uri.encodeComponent(msgCtrl.text);
                      final waUri =
                          Uri.parse('https://wa.me/$phone?text=$encoded');
                      if (await canLaunchUrl(waUri)) {
                        await launchUrl(waUri,
                            mode: LaunchMode.externalApplication);
                      } else {
                        _showSnack('Could not open WhatsApp on this device.',
                            isError: true);
                      }
                      setState(() {
                        tenant.lastReminded =
                            DateFormat('yyyy-MM-dd').format(DateTime.now());
                      });
                      _saveState();
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.chat, size: 16),
                    label: const Text('Send WhatsApp'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5)),
                    onPressed: () async {
                      final cleanPhone =
                          tenant.phone.replaceAll(RegExp(r'\D'), '');
                      final encoded = Uri.encodeComponent(msgCtrl.text);
                      final smsUri =
                          Uri.parse('sms:$cleanPhone?body=$encoded');
                      if (await canLaunchUrl(smsUri)) {
                        await launchUrl(smsUri);
                      } else {
                        _showSnack('Could not launch SMS app.', isError: true);
                      }
                      setState(() {
                        tenant.lastReminded =
                            DateFormat('yyyy-MM-dd').format(DateTime.now());
                      });
                      _saveState();
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.sms, size: 16),
                    label: const Text('Open SMS App'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openAddTenantDialog() {
    final nameCtrl = TextEditingController();
    final floorCtrl = TextEditingController(text: 'Ground Floor');
    final phoneCtrl = TextEditingController();
    final dueCtrl = TextEditingController(
        text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
    final rentCtrl = TextEditingController();
    final elecCtrl = TextEditingController(text: '0');
    final maintCtrl = TextEditingController(text: '0');
    final otherCtrl = TextEditingController(text: '0');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Tenant Rent Reminder'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                    labelText: 'Tenant Name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: floorCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Floor / Unit',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                          labelText: 'Mobile / WhatsApp',
                          border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: rentCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Monthly Rent (₹)',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: dueCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Due Date (YYYY-MM-DD)',
                          border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: elecCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Electricity (₹)',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: maintCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Maintenance (₹)',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: otherCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Other (₹)',
                          border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final rent = double.tryParse(rentCtrl.text.trim()) ?? 0;
              if (name.isEmpty || rent <= 0) {
                _showSnack('Enter tenant name and monthly rent.',
                    isError: true);
                return;
              }
              setState(() {
                _tenants.insert(
                  0,
                  TenantRentItem(
                    id: 'ten-${DateTime.now().millisecondsSinceEpoch}',
                    name: name,
                    floor: floorCtrl.text.trim().isEmpty
                        ? 'Unit'
                        : floorCtrl.text.trim(),
                    phone: phoneCtrl.text.trim(),
                    dueDate: dueCtrl.text.trim(),
                    rent: rent,
                    electricity: double.tryParse(elecCtrl.text.trim()) ?? 0,
                    maintenance: double.tryParse(maintCtrl.text.trim()) ?? 0,
                    other: double.tryParse(otherCtrl.text.trim()) ?? 0,
                  ),
                );
              });
              _saveState();
              Navigator.pop(ctx);
              _showSnack('Added tenant rent card for $name');
            },
            child: const Text('Save Tenant'),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------------------
  // SMS PARSER DIALOG (WITH CLEAR BUTTON) & RAW SMS INSPECTOR
  // --------------------------------------------------------------------------

  void _openSmsParserDialog({String initialSms = ''}) {
    final smsCtrl = TextEditingController(text: initialSms);
    final senderCtrl = TextEditingController();
    ParsedSmsResult? preview =
        initialSms.isNotEmpty ? BankSmsParser.parse(initialSms) : null;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          void reparse() {
            setModalState(() {
              preview = BankSmsParser.parse(
                smsCtrl.text,
                sender: senderCtrl.text,
              );
            });
          }

          return AlertDialog(
            title: const Text('Parse Bank SMS'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('HDFC UPI'),
                        onPressed: () {
                          senderCtrl.text = 'JX-HDFCBK-T';
                          smsCtrl.text =
                              'Sent Rs.645.00 from HDFC Bank A/C *4821 via UPI to Swiggy on 01-12-26. Ref No 633519028412.';
                          reparse();
                        },
                      ),
                      ActionChip(
                        label: const Text('Test OTP Guard'),
                        onPressed: () {
                          senderCtrl.text = 'HDFC-OTP';
                          smsCtrl.text =
                              '482910 is your OTP for HDFC Bank login. Do not share.';
                          reparse();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: senderCtrl,
                    onChanged: (_) => reparse(),
                    decoration: const InputDecoration(
                      labelText: 'Sender ID (Optional)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: smsCtrl,
                    maxLines: 3,
                    onChanged: (_) => reparse(),
                    decoration: const InputDecoration(
                      labelText: 'Paste Bank SMS',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (preview != null && preview!.isOtpBlocked)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Security Guard: OTP / verification message detected and blocked automatically.',
                        style: TextStyle(fontSize: 12),
                      ),
                    )
                  else if (preview != null && preview!.amount > 0)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Detected: ${_inrFormat.format(preview!.amount)} • ${preview!.payee}\nMode: ${preview!.mode} | Bank: ${preview!.bank} | ${preview!.type.toUpperCase()}',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  senderCtrl.clear();
                  smsCtrl.clear();
                  setModalState(() => preview = null);
                },
                icon: const Icon(Icons.clear_all, size: 16),
                label: const Text('Clear'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (preview == null ||
                      preview!.isOtpBlocked ||
                      preview!.amount <= 0) {
                    _showSnack('Enter a valid transaction SMS first.',
                        isError: true);
                    return;
                  }
                  _ingestIncomingSms(
                    smsCtrl.text,
                    sender: senderCtrl.text,
                    sourceLabel: 'Manual Parser',
                    allowDuplicate: true,
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Save Entry'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openRawSmsDialog(TransactionItem tx) {
    final isCredit = tx.type == 'credit';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: (isCredit ? Colors.green : Colors.teal)
                  .withValues(alpha: 0.14),
              child: Icon(
                isCredit ? Icons.arrow_downward : Icons.arrow_upward,
                color: isCredit ? Colors.green : Colors.teal,
                size: 16,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tx.payee,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${isCredit ? '+' : '-'}${_inrFormat.format(tx.amount)}',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: isCredit ? Colors.green : null,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(tx.bank, style: const TextStyle(fontSize: 11)),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(tx.mode, style: const TextStyle(fontSize: 11)),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label:
                        Text(tx.category, style: const TextStyle(fontSize: 11)),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(tx.date, style: const TextStyle(fontSize: 11)),
                  ),
                ],
              ),
              if (tx.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Description / Note',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 4),
                Text(tx.description, style: const TextStyle(fontSize: 13)),
              ],
              const SizedBox(height: 14),
              const Text(
                'Original Bank SMS / Alert',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx)
                      .colorScheme
                      .surfaceContainerHighest
                      .withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(ctx).colorScheme.outlineVariant,
                  ),
                ),
                child: SelectableText(
                  tx.rawSms.isNotEmpty
                      ? tx.rawSms
                      : 'No raw SMS recorded for this entry.',
                  style: const TextStyle(
                    fontSize: 13,
                    fontFamily: 'monospace',
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _openTransactionFormDialog(
                  defaultType: tx.type, existing: tx);
            },
            icon: const Icon(Icons.edit, size: 16),
            label: const Text('Edit'),
          ),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: tx.rawSms));
              Navigator.pop(ctx);
              _showSnack('Original bank SMS copied to clipboard!');
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy SMS'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------------------
  // DEDICATED SECTION: PARSED SMS GROUPED BY SENDER / BANK
  // --------------------------------------------------------------------------

  Widget _buildParsedSmsBySenderCard(List<TransactionItem> sourceTx) {
    final Map<String, List<TransactionItem>> grouped = {};
    for (final tx in sourceTx) {
      final key = tx.bank.trim().isEmpty ? 'Other Sender' : tx.bank.trim();
      grouped.putIfAbsent(key, () => []).add(tx);
    }

    final groups = grouped.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Parsed SMS by Sender / Bank',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Tap a sender group to filter in Full Ledger',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('${groups.length} Senders',
                      style: const TextStyle(fontSize: 11)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (groups.isEmpty)
              const Text(
                'No parsed SMS entries in this view.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              )
            else
              ...groups.map((entry) {
                final senderName = entry.key;
                final items = entry.value;
                final totalDebit = items
                    .where((t) => t.type == 'debit')
                    .fold<double>(0, (s, t) => s + t.amount);
                final totalCredit = items
                    .where((t) => t.type == 'credit')
                    .fold<double>(0, (s, t) => s + t.amount);

                return ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: Colors.teal.withValues(alpha: 0.14),
                    child: const Icon(Icons.account_balance,
                        size: 16, color: Colors.teal),
                  ),
                  title: Text(
                    senderName,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${items.length} SMS • Spent ${_inrFormat.format(totalDebit)}${totalCredit > 0 ? ' • In ${_inrFormat.format(totalCredit)}' : ''}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: IconButton(
                    tooltip: 'Filter in Ledger',
                    icon: const Icon(Icons.filter_list, size: 18),
                    onPressed: () {
                      setState(() {
                        _searchQuery = senderName;
                        _searchController.text = senderName;
                        _tabIndex = 1;
                      });
                    },
                  ),
                  children: items
                      .take(4)
                      .map((tx) => ListTile(
                            dense: true,
                            onTap: () => _openRawSmsDialog(tx),
                            title: Text(tx.payee,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text('${tx.mode} • ${tx.date}',
                                style: const TextStyle(fontSize: 11)),
                            trailing: Text(
                              '${tx.type == 'credit' ? '+' : '-'}${_inrFormat.format(tx.amount)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color:
                                    tx.type == 'credit' ? Colors.green : null,
                              ),
                            ),
                          ))
                      .toList(),
                );
              }),
          ],
        ),
      ),
    );
  }

  void _openDeviceSetupSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          24 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Demo Device Real-Time Setup',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                '1. Samsung Galaxy Z Fold 7 (Google Play Safe)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text(
                'Uses NotificationListenerService (zero READ_SMS permission). Grant Notification Access below and set Battery to Unrestricted in Samsung Settings.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              if (!kIsWeb && Platform.isAndroid)
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _requestAndroidNotificationAccess();
                  },
                  icon: Icon(_androidListenerGranted
                      ? Icons.check_circle
                      : Icons.notifications_active),
                  label: Text(_androidListenerGranted
                      ? 'Notification Access Active'
                      : 'Enable Fold 7 Auto-Tracking'),
                ),
              const Divider(height: 24),
              const Text(
                '2. Apple iPhone 13 (App Store Safe)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text(
                'Open iOS Shortcuts → Automation → + → Message (contains "debited") → Run Immediately → Add action "Open URLs":\nmypulse://parse?sms=[Shortcut Input]',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(
                      const ClipboardData(text: 'mypulse://parse?sms='));
                  Navigator.pop(ctx);
                  _showSnack('Copied mypulse://parse?sms= to clipboard');
                },
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copy iOS Shortcut URL Scheme'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConsentGate() {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: Colors.teal.shade600,
                            child: const Icon(Icons.account_balance_wallet,
                                color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('MyPulse',
                                  style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold)),
                              Text('by Osvah Technology',
                                  style: TextStyle(fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Privacy-First Transaction Parsing',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '• MyPulse never reads personal chats or OTP codes.\n'
                        '• On Android, only bank SMS notification alerts are parsed locally on your device.\n'
                        '• On iOS, bank alerts are passed via your personal Apple Shortcut.\n'
                        '• You can erase all local data anytime in Settings.',
                        style: TextStyle(fontSize: 13, height: 1.45),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () {
                            setState(() => _consentAccepted = true);
                            _saveState();
                            if (!kIsWeb &&
                                Platform.isAndroid &&
                                !_androidListenerGranted) {
                              _requestAndroidNotificationAccess();
                            }
                          },
                          child: const Text('Accept & Continue'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_consentAccepted) return _buildConsentGate();

    final width = MediaQuery.of(context).size.width;
    final isFoldUnfoldedOrTablet = width >= 680;

    final monthTx = _monthScopedTransactions;
    final filteredTx = _filteredTransactions;

    final monthDebits = monthTx.where((t) => t.type == 'debit').toList();
    final totalSpent =
        monthDebits.fold<double>(0, (sum, t) => sum + t.amount);
    final totalIncome = monthTx
        .where((t) => t.type == 'credit')
        .fold<double>(0, (sum, t) => sum + t.amount);
    final pendingBills = _reminders.where((r) => !r.paid).toList();
    final pendingTenantRent = _tenants
        .where((t) => !t.received)
        .fold<double>(0, (s, t) => s + t.totalDue);
    final totalDue =
        pendingBills.fold<double>(0, (sum, r) => sum + r.amount);

    final filterBar = TransactionFilterBar(
      selectedMonth: _selectedMonth,
      availableMonths: _availableMonths,
      onMonthChanged: (val) => setState(() => _selectedMonth = val),
      selectedMode: _selectedMode,
      onModeChanged: (val) => setState(() => _selectedMode = val),
      selectedType: _selectedType,
      onTypeChanged: (val) => setState(() => _selectedType = val),
      sortBy: _sortBy,
      onSortChanged: (val) => setState(() => _sortBy = val),
      searchController: _searchController,
      onSearchChanged: (val) => setState(() => _searchQuery = val),
      onClearFilters: _resetFilters,
      hasActiveFilters: _hasActiveFilters,
    );

    final budgetSubtitle = _monthlyBudget != null
        ? 'Budget: ${_inrFormat.format(_monthlyBudget)} (Tap to edit)'
        : 'Budget: Not Set (Tap to set)';

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('MyPulse',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.teal.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                isFoldUnfoldedOrTablet ? 'Fold Unfolded' : 'Mobile Safe',
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Manual SMS Parser',
            icon: const Icon(Icons.sms_outlined),
            onPressed: () => _openSmsParserDialog(),
          ),
          IconButton(
            tooltip: 'Demo Device Setup',
            icon: const Icon(Icons.smartphone),
            onPressed: _openDeviceSetupSheet,
          ),
          PopupMenuButton<ThemeMode>(
            tooltip: 'Theme (System / Light / Dark)',
            icon: Icon(
              widget.themeMode == ThemeMode.light
                  ? Icons.light_mode
                  : widget.themeMode == ThemeMode.dark
                      ? Icons.dark_mode
                      : Icons.brightness_auto,
            ),
            onSelected: widget.onChangeThemeMode,
            itemBuilder: (ctx) => const [
              PopupMenuItem(
                value: ThemeMode.system,
                child: Row(
                  children: [
                    Icon(Icons.brightness_auto, size: 18),
                    SizedBox(width: 8),
                    Text('System Default'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: ThemeMode.light,
                child: Row(
                  children: [
                    Icon(Icons.light_mode, size: 18),
                    SizedBox(width: 8),
                    Text('Light Theme'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: ThemeMode.dark,
                child: Row(
                  children: [
                    Icon(Icons.dark_mode, size: 18),
                    SizedBox(width: 8),
                    Text('Dark Theme'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _pasteAndParseFromClipboard,
        icon: const Icon(Icons.content_paste_go),
        label: const Text('Paste Clipboard'),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined), label: 'Overview'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'Ledger'),
          NavigationDestination(
              icon: Icon(Icons.notifications_outlined), label: 'Reminders'),
          NavigationDestination(
              icon: Icon(Icons.shield_outlined), label: 'Privacy'),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(
          index: _tabIndex,
          children: [
            // TAB 0: OVERVIEW
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              children: [
                if (_lastAutoBanner != null)
                  Card(
                    color: Colors.teal.shade700,
                    child: ListTile(
                      leading:
                          const Icon(Icons.check_circle, color: Colors.white),
                      title: Text(
                        _lastAutoBanner!,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () =>
                            setState(() => _lastAutoBanner = null),
                      ),
                    ),
                  ),
                if (!kIsWeb && Platform.isAndroid && !_androidListenerGranted)
                  Card(
                    color: Colors.amber.shade100,
                    child: ListTile(
                      leading: const Icon(Icons.warning_amber_rounded,
                          color: Colors.black87),
                      title: const Text(
                        'Enable Notification Access for Live Fold 7 SMS Tracking',
                        style: TextStyle(
                            color: Colors.black87,
                            fontSize: 13,
                            fontWeight: FontWeight.bold),
                      ),
                      trailing: TextButton(
                        onPressed: _requestAndroidNotificationAccess,
                        child: const Text('Enable'),
                      ),
                    ),
                  ),
                // Quick Action Bar: + Expense & + Monthly Income
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () =>
                            _openTransactionFormDialog(defaultType: 'debit'),
                        icon: const Icon(Icons.remove_circle_outline, size: 18),
                        label: const Text('Log Expense'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () =>
                            _openTransactionFormDialog(defaultType: 'credit'),
                        icon: const Icon(Icons.add_circle_outline, size: 18),
                        label: const Text('Add Income'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                filterBar,
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: isFoldUnfoldedOrTablet ? 4 : 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: isFoldUnfoldedOrTablet ? 1.55 : 1.45,
                  children: [
                    _kpiCard(
                      'Total Spent',
                      _inrFormat.format(totalSpent),
                      budgetSubtitle,
                      onTap: _openBudgetDialog,
                    ),
                    _kpiCard(
                      'Monthly Income',
                      _inrFormat.format(totalIncome),
                      'Tap to add income',
                      onTap: () =>
                          _openTransactionFormDialog(defaultType: 'credit'),
                    ),
                    _kpiCard(
                      'Bills Due',
                      _inrFormat.format(totalDue),
                      '${pendingBills.length} pending',
                      onTap: () => setState(() => _tabIndex = 2),
                    ),
                    _kpiCard(
                      'Rent Receivable',
                      _inrFormat.format(pendingTenantRent),
                      '${_tenants.where((t) => !t.received).length} tenants',
                      onTap: () => setState(() => _tabIndex = 2),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                MyPulseAnalyticsSection(
                  debits: monthDebits,
                  isWideScreen: isFoldUnfoldedOrTablet,
                  inrFormat: _inrFormat,
                ),
                const SizedBox(height: 14),
                _buildParsedSmsBySenderCard(monthTx),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Matching Transactions (${filteredTx.length})',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _tabIndex = 1),
                      child: const Text('Open Full Ledger →'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (filteredTx.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        'No transactions match your current filter.',
                        style: TextStyle(color: Colors.grey, fontSize: 13),
                      ),
                    ),
                  )
                else
                  ...filteredTx
                      .take(6)
                      .map((tx) => _txTile(tx, showActions: true)),
              ],
            ),

            // TAB 1: FULL LEDGER (WITH SORTING, FILTERING, EDIT & DELETE)
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: filterBar,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Showing ${filteredTx.length} of ${_transactions.length} entries',
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      Text(
                        'Net: ${_inrFormat.format(filteredTx.fold<double>(0, (s, t) => s + (t.type == 'credit' ? t.amount : -t.amount)))}',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: filteredTx.isEmpty
                      ? const Center(
                          child: Text(
                            'No matching transactions found.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                          itemCount: filteredTx.length,
                          itemBuilder: (ctx, i) =>
                              _txTile(filteredTx[i], showActions: true),
                        ),
                ),
              ],
            ),

            // TAB 2: TENANT RENT REMINDERS & EDITABLE/DELETABLE BILL REMINDERS
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tenant Rent Payment Reminders',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Rent, Electricity, Maintenance & WhatsApp/SMS preview',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                      ),
                      onPressed: _openAddTenantDialog,
                      icon: const Icon(Icons.person_add, size: 16),
                      label: const Text('Add Tenant'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (isFoldUnfoldedOrTablet)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      mainAxisExtent: 210,
                    ),
                    itemCount: _tenants.length,
                    itemBuilder: (ctx, i) => TenantRentCard(
                      tenant: _tenants[i],
                      inrFormat: _inrFormat,
                      onPreviewAndSend: () =>
                          _openTenantPreviewModal(_tenants[i]),
                      onMarkReceived: () => _markTenantReceived(_tenants[i]),
                    ),
                  )
                else
                  ..._tenants.map(
                    (t) => TenantRentCard(
                      tenant: t,
                      inrFormat: _inrFormat,
                      onPreviewAndSend: () => _openTenantPreviewModal(t),
                      onMarkReceived: () => _markTenantReceived(t),
                    ),
                  ),
                const Divider(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Bill & EMI Reminders',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openBillReminderDialog(),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Add Bill'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ..._reminders.map((r) => Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.title,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14)),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Due: ${r.dueDate} • ${r.mode} • ${_inrFormat.format(r.amount)}',
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                            if (r.paid)
                              const Chip(label: Text('Paid ✓'))
                            else
                              FilledButton(
                                onPressed: () {
                                  setState(() {
                                    r.paid = true;
                                    _transactions.insert(
                                      0,
                                      TransactionItem(
                                        id: 'tx-${DateTime.now().millisecondsSinceEpoch}',
                                        payee: r.title,
                                        mode: r.mode,
                                        amount: r.amount,
                                        date: DateFormat('yyyy-MM-dd')
                                            .format(DateTime.now()),
                                        category: 'Bills & Utilities',
                                        type: 'debit',
                                        bank: 'Bill Reminder',
                                        rawSms: 'Paid reminder: ${r.title}',
                                      ),
                                    );
                                  });
                                  _saveState();
                                },
                                child: const Text('Pay'),
                              ),
                            IconButton(
                              tooltip: 'Edit Bill',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () =>
                                  _openBillReminderDialog(existing: r),
                            ),
                            IconButton(
                              tooltip: 'Delete Bill',
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () {
                                setState(() => _reminders
                                    .removeWhere((item) => item.id == r.id));
                                _saveState();
                                _showSnack('Deleted bill: ${r.title}');
                              },
                            ),
                          ],
                        ),
                      ),
                    )),
              ],
            ),

            // TAB 3: STORE COMPLIANCE, CSV/JSON EXPORT & DATA ERASURE
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              children: [
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Store Compliance & Privacy',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        SizedBox(height: 8),
                        Text(
                          '• Zero READ_SMS permission in AndroidManifest.xml.\n'
                          '• Automatic OTP & verification code filtering.\n'
                          '• Local-only storage; zero financial SMS sent to external servers.',
                          style: TextStyle(fontSize: 13, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Data Portability & Backups',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Export ${_transactions.length} ledger transactions as a spreadsheet CSV or share a complete JSON snapshot.',
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed:
                                    _isExporting ? null : _exportTransactionsCsv,
                                icon: const Icon(Icons.table_view, size: 18),
                                label: const Text('Export CSV'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed:
                                    _isExporting ? null : _exportFullJsonBackup,
                                icon: const Icon(Icons.data_object, size: 18),
                                label: const Text('JSON Backup'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                  ),
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Erase All Local Data?'),
                        content: const Text(
                          'This permanently deletes all parsed SMS transactions, bill reminders, and tenant records from this device.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                            ),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Confirm Delete'),
                          ),
                        ],
                      ),
                    );
                    if (confirm != true) return;
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.clear();
                    setState(() {
                      _consentAccepted = false;
                      _monthlyBudget = null;
                      _transactions = _defaultTransactions();
                      _reminders = _defaultReminders();
                      _tenants = _defaultTenants();
                    });
                    _showSnack('All local data erased.');
                  },
                  icon: const Icon(Icons.delete_forever),
                  label: const Text('Delete Account & Erase All Local Data'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _markTenantReceived(TenantRentItem t) {
    setState(() {
      t.received = true;
      _transactions.insert(
        0,
        TransactionItem(
          id: 'tx-${DateTime.now().millisecondsSinceEpoch}',
          payee: 'Rent • ${t.name} (${t.floor})',
          mode: 'UPI',
          amount: t.totalDue,
          date: DateFormat('yyyy-MM-dd').format(DateTime.now()),
          category: 'Rental Income',
          type: 'credit',
          bank: 'Rental Income',
          rawSms:
              'Rent received from ${t.name} (${t.floor}): ${_inrFormat.format(t.totalDue)}',
        ),
      );
    });
    _saveState();
    _showSnack('Logged ${_inrFormat.format(t.totalDue)} rental income!');
  }

  Widget _kpiCard(String label, String value, String sub,
      {VoidCallback? onTap}) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(label,
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 4),
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.teal)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _txTile(TransactionItem tx, {bool showActions = true}) {
    final isCredit = tx.type == 'credit';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => _openRawSmsDialog(tx),
        leading: CircleAvatar(
          backgroundColor:
              (isCredit ? Colors.green : Colors.teal).withValues(alpha: 0.14),
          child: Icon(
            isCredit ? Icons.arrow_downward : Icons.arrow_upward,
            color: isCredit ? Colors.green : Colors.teal,
            size: 18,
          ),
        ),
        title: Text(tx.payee,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${tx.bank} • ${tx.mode} • ${tx.category} • ${tx.date}',
                style: const TextStyle(fontSize: 12)),
            if (tx.description.isNotEmpty)
              Text(
                tx.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    color: Colors.grey),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${isCredit ? '+' : '-'}${_inrFormat.format(tx.amount)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isCredit ? Colors.green : null,
              ),
            ),
            if (showActions) ...[
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: () =>
                    _openTransactionFormDialog(defaultType: tx.type, existing: tx),
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () {
                  setState(() =>
                      _transactions.removeWhere((e) => e.id == tx.id));
                  _saveState();
                  _showSnack('Deleted ${tx.payee}');
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
