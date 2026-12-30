import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_client.dart';
import 'providers.dart' show preferencesProvider;

class Family {
  const Family({required this.id, required this.name, required this.role});
  final String id, name, role;
  factory Family.fromMap(Map<String, dynamic> data) =>
      Family(id: data['id'], name: data['name'], role: data['role']);
  String get roleLabel => switch (role) {
    'owner' => 'Administrador',
    'editor' => 'Puede editar',
    _ => 'Solo lectura',
  };
}

class AuthState {
  const AuthState({
    this.loading = false,
    this.demo = false,
    this.user,
    this.families = const [],
    this.activeId,
    this.error,
  });
  const AuthState.demo()
    : loading = false,
      demo = true,
      user = null,
      families = const [],
      activeId = null,
      error = null;
  final bool loading, demo;
  final Map<String, dynamic>? user;
  final List<Family> families;
  final String? activeId, error;
  Family? get active => families.where((f) => f.id == activeId).firstOrNull;
  bool get canEdit => demo || (active != null && active!.role != 'viewer');
}

final apiClientProvider = Provider<ApiClient>((ref) {
  final api = ApiClient();
  api.onUnauthorized = () {
    if (ref.mounted && ref.read(authProvider).user != null) {
      ref.read(authProvider.notifier).expired();
    }
  };
  ref.onDispose(api.close);
  return api;
});
final authProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthState> {
  int _epoch = 0;
  @override
  AuthState build() {
    Future.microtask(restore);
    return const AuthState(loading: true);
  }

  Future<void> restore() async {
    final epoch = _epoch;
    if (ref.read(preferencesProvider).getBool('nido_demo') == true) {
      if (ref.mounted) state = const AuthState.demo();
      return;
    }
    try {
      final data = await ref.read(apiClientProvider).request('/auth/me');
      if (ref.mounted && epoch == _epoch) await apply(data);
    } on ApiException catch (e) {
      if (ref.mounted && epoch == _epoch) {
        state = AuthState(error: e.status == 401 ? null : e.message);
      }
    } on Object {
      if (ref.mounted && epoch == _epoch) {
        state = const AuthState(
          error: 'No pudimos recuperar tu sesión. Intentá iniciar sesión.',
        );
      }
    }
  }

  Future<void> apply(Map<String, dynamic> data) async {
    _epoch++;
    final api = ref.read(apiClientProvider),
        prefs = ref.read(preferencesProvider);
    await api.remember(data);
    await prefs.setBool('nido_demo', false);
    final user = Map<String, dynamic>.from(data['user']);
    final families = (data['households'] as List)
        .map((m) => Family.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    final selected =
        data['selected_household_id'] as String? ??
        prefs.getString('nido_active_${user['id']}');
    final active = families.any((f) => f.id == selected)
        ? selected
        : families.length == 1
        ? families.first.id
        : null;
    if (active != null) {
      await prefs.setString('nido_active_${user['id']}', active);
    }
    if (ref.mounted) {
      state = AuthState(user: user, families: families, activeId: active);
    }
  }

  Future<void> authenticate(String route, Map<String, dynamic> body) async =>
      apply(
        await ref
            .read(apiClientProvider)
            .request('/auth/$route', method: 'POST', body: body),
      );
  Future<void> refresh() async =>
      apply(await ref.read(apiClientProvider).request('/auth/me'));
  Future<void> select(String? id) async {
    _epoch++;
    if (id != null && !state.families.any((f) => f.id == id)) return;
    final previous = state;
    if (id != null) {
      await ref
          .read(preferencesProvider)
          .setString('nido_active_${previous.user!['id']}', id);
    }
    if (ref.mounted) {
      state = AuthState(
        user: previous.user,
        families: previous.families,
        activeId: id,
      );
    }
  }

  Future<void> createFamily(String name) async => apply(
    await ref
        .read(apiClientProvider)
        .request('/households', method: 'POST', body: {'name': name}),
  );
  Future<void> accept(String token) async => apply(
    await ref
        .read(apiClientProvider)
        .request('/invitations/accept', method: 'POST', body: {'token': token}),
  );
  Future<void> enterDemo() async {
    _epoch++;
    await ref.read(preferencesProvider).setBool('nido_demo', true);
    if (ref.mounted) state = const AuthState.demo();
  }

  Future<void> logout() async {
    _epoch++;
    if (!state.demo) {
      await ref.read(apiClientProvider).request('/auth/logout', method: 'POST');
    }
    await ref.read(apiClientProvider).forget();
    await ref.read(preferencesProvider).setBool('nido_demo', false);
    if (ref.mounted) state = const AuthState();
  }

  void expired() {
    _epoch++;
    unawaited(ref.read(apiClientProvider).forget());
    if (ref.mounted && !state.demo) state = const AuthState();
  }
}
