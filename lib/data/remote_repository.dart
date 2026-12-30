import 'package:uuid/uuid.dart';
import '../domain/models.dart';
import '../services/api_client.dart';

class RemoteFinanceRepository implements FinanceRepository {
  RemoteFinanceRepository(this.api, this.householdId);
  final ApiClient api;
  final String householdId;
  @override
  Future<FinanceSnapshot> load() async {
    final data = await api.request('/households/$householdId/finance');
    List<Map<String, dynamic>> rows(String name) =>
        (data[name] as List).map((e) => Map<String, dynamic>.from(e)).toList();
    return FinanceSnapshot(
      accounts: rows('accounts').map(Account.fromMap).toList(),
      categories: rows('categories').map(Category.fromMap).toList(),
      movements: rows('movements').map(Movement.fromMap).toList(),
      budgets: rows('budgets'),
      recurring: rows('recurring'),
      installments: rows('installments'),
      debts: rows('debts'),
      goals: rows('goals'),
    );
  }

  Future<void> _command(Map<String, dynamic> data) async {
    await api.request(
      '/households/$householdId/commands',
      method: 'POST',
      body: {'request_id': const Uuid().v4(), ...data},
    );
  }

  @override
  Future<void> save(
    String collection,
    Map<String, dynamic> values, {
    String? id,
  }) => _command({
    'action': 'save',
    'collection': collection,
    'values': values,
    'id': ?id,
  });
  @override
  Future<void> remove(String collection, String id) =>
      _command({'action': 'remove', 'collection': collection, 'id': id});
  @override
  Future<void> payRecurring(String id) =>
      _command({'action': 'pay_recurring', 'id': id});
  @override
  Future<void> payInstallment(String id) =>
      _command({'action': 'pay_installment', 'id': id});
  @override
  Future<void> settleDebt(String id, String accountId, int amountCents) =>
      _command({
        'action': 'settle_debt',
        'id': id,
        'account_id': accountId,
        'amount_cents': amountCents,
      });
  @override
  Future<void> contribute(String id, String sourceAccountId, int amountCents) =>
      _command({
        'action': 'contribute',
        'id': id,
        'account_id': sourceAccountId,
        'amount_cents': amountCents,
      });
}
