class ExpenseItem {
  String id, title, category, date, monthKey;
  String paidBy; // 'me' or 'partner'
  int amount;

  ExpenseItem({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    required this.monthKey,
    this.paidBy = 'me',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'amount': amount,
        'date': date,
        'monthKey': monthKey,
        'paidBy': paidBy,
      };

  factory ExpenseItem.fromJson(Map<String, dynamic> j) => ExpenseItem(
        id: '${j['id'] ?? ''}',
        title: '${j['title'] ?? ''}',
        category: '${j['category'] ?? 'Other'}',
        amount: int.tryParse('${j['amount']}') ?? 0,
        date: '${j['date'] ?? ''}',
        monthKey: '${j['monthKey'] ?? ''}',
        paidBy: '${j['paidBy'] ?? 'me'}' == 'partner' ? 'partner' : 'me',
      );
}
