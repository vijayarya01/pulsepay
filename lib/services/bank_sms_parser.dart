import 'package:intl/intl.dart';

class ParsedSmsResult {
  final bool isOtpBlocked;
  final String payee;
  final double amount;
  final String mode;
  final String date;
  final String category;
  final String type;
  final String bank;

  ParsedSmsResult({
    this.isOtpBlocked = false,
    this.payee = 'Merchant / Payee',
    this.amount = 0.0,
    this.mode = 'UPI',
    this.date = '2026-12-01',
    this.category = 'Other',
    this.type = 'debit',
    this.bank = 'Bank SMS',
  });
}

class BankSmsParser {
  static final RegExp _otpRegex = RegExp(
    r'\b(otp|one[\s-]*time[\s-]*password|verification\s*code|cvv|mpin|login\s*code)\b',
    caseSensitive: false,
  );

  static final RegExp _txnVerbRegex = RegExp(
    r'\b(debited|credited|spent|paid|sent|received|withdrawn|transferred|mandate|autopay|trf|purch)\b',
    caseSensitive: false,
  );

  // Supports Rs., Rs, INR, ₹, with or without space, with or without decimals
  static final RegExp _amountRegex = RegExp(
    r'(?:Rs\.?|INR|₹)\s*([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _fallbackAmountRegex = RegExp(
    r'(?:debited|credited|spent|paid|sent|received)\s*(?:by|for|with|of)?\s*(?:Rs\.?|INR|₹)?\s*([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );

  static String normalizeBank(String sender, String body) {
    final cleanSender = sender.trim();
    final hay = '${cleanSender.toUpperCase()} ${body.toUpperCase()}';
    if (hay.contains('HDFC')) return 'HDFC Bank';
    if (hay.contains('ICICI')) return 'ICICI Bank';
    if (hay.contains('SBI')) return 'SBI';
    if (hay.contains('AXIS')) return 'Axis Bank';
    if (hay.contains('KOTAK')) return 'Kotak Bank';
    if (hay.contains('PNB')) return 'PNB';
    if (hay.contains('IDFC')) return 'IDFC First';
    if (hay.contains('YESB')) return 'Yes Bank';
    if (hay.contains('INDUS')) return 'IndusInd';
    if (hay.contains('BOB') || hay.contains('BARODA')) return 'Bank of Baroda';
    if (hay.contains('CANARA')) return 'Canara Bank';
    if (hay.contains('UNION')) return 'Union Bank';
    if (cleanSender.isNotEmpty) return cleanSender;
    return 'Bank SMS';
  }

  static ParsedSmsResult? parse(String rawText, {String sender = ''}) {
    final sms = rawText.trim();
    if (sms.isEmpty) return null;

    if (_otpRegex.hasMatch(sms) && !_txnVerbRegex.hasMatch(sms)) {
      return ParsedSmsResult(isOtpBlocked: true);
    }

    final amtMatch =
        _amountRegex.firstMatch(sms) ?? _fallbackAmountRegex.firstMatch(sms);
    final amount = amtMatch != null
        ? double.tryParse(amtMatch.group(1)!.replaceAll(',', '')) ?? 0.0
        : 0.0;

    final isCredit =
        RegExp(r'\b(credited|received|refund|deposited|reversed)\b',
                    caseSensitive: false)
                .hasMatch(sms) &&
            !RegExp(r'\bdebited\b', caseSensitive: false).hasMatch(sms);
    final type = isCredit ? 'credit' : 'debit';

    String mode = 'UPI';
    if (RegExp(r'credit\s*card|\bcc\b', caseSensitive: false).hasMatch(sms)) {
      mode = 'Credit Card';
    } else if (RegExp(r'debit\s*card|\bdc\b', caseSensitive: false)
        .hasMatch(sms)) {
      mode = 'Debit Card';
    } else if (RegExp(r'net\s*banking|imps|neft|rtgs', caseSensitive: false)
        .hasMatch(sms)) {
      mode = 'NetBanking';
    } else if (RegExp(r'autopay|mandate|si\b', caseSensitive: false)
        .hasMatch(sms)) {
      mode = 'AutoPay';
    }

    String date = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final dMatch =
        RegExp(r'\b(\d{2})[-\/\.](\d{2})[-\/\.](\d{2,4})\b').firstMatch(sms);
    if (dMatch != null) {
      final dd = dMatch.group(1)!;
      final mm = dMatch.group(2)!;
      final yy = dMatch.group(3)!;
      final yyyy = yy.length == 2 ? '20$yy' : yy;
      date = '$yyyy-$mm-$dd';
    }

    String payee = isCredit ? 'Account Credit' : 'Merchant / Payee';
    final payeeMatch = RegExp(
      r'(?:\bto\b|\bat\b|\bfor\b|\bby\b|\bfrom\b|\bvpa\b|\binfo[:\s])\s*([A-Za-z0-9@][A-Za-z0-9\s.@&_-]{1,32}?)(?=\s+(?:on|via|from|ref|avl|upi|bal|not|if)\b|[.,;]|$)',
      caseSensitive: false,
    ).firstMatch(sms);

    if (payeeMatch != null) {
      final candidate =
          payeeMatch.group(1)!.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (!RegExp(r'^(a\/c|acct|account|rs|inr|\d+)$', caseSensitive: false)
          .hasMatch(candidate)) {
        payee = candidate;
      }
    } else {
      final vpaMatch =
          RegExp(r'\b([a-zA-Z0-9._-]+@[a-zA-Z0-9]+)\b').firstMatch(sms);
      if (vpaMatch != null) {
        payee = vpaMatch.group(1)!;
      }
    }

    final lower = '$payee $sms'.toLowerCase();
    String category = 'Other';
    if (isCredit) {
      category = RegExp(r'salary|payroll').hasMatch(lower)
          ? 'Salary'
          : RegExp(r'rent|tenant').hasMatch(lower)
              ? 'Rental Income'
              : 'Income / Refund';
    } else if (RegExp(r'swiggy|zomato|cafe|restaurant|dominos|food')
        .hasMatch(lower)) {
      category = 'Food & Dining';
    } else if (RegExp(r'blinkit|zepto|bigbasket|dmart|grocer').hasMatch(lower)) {
      category = 'Groceries';
    } else if (RegExp(r'amazon|flipkart|myntra|croma|ajio').hasMatch(lower)) {
      category = 'Shopping';
    } else if (RegExp(r'airtel|jio|electricity|uhbvn|fiber|bill|recharge')
        .hasMatch(lower)) {
      category = 'Bills & Utilities';
    } else if (RegExp(r'uber|ola|indianoil|fuel|petrol|metro|irctc|fastag')
        .hasMatch(lower)) {
      category = 'Transport';
    }

    return ParsedSmsResult(
      isOtpBlocked: false,
      payee: payee,
      amount: amount,
      mode: mode,
      date: date,
      category: category,
      type: type,
      bank: normalizeBank(sender, sms),
    );
  }
}
