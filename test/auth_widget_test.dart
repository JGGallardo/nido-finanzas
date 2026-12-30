import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nido_finanzas/core/auth.dart';
import 'package:nido_finanzas/core/providers.dart';
import 'package:nido_finanzas/main.dart';
import 'package:nido_finanzas/presentation/auth_pages.dart';
import 'package:nido_finanzas/presentation/family_page.dart';
import 'package:nido_finanzas/services/api_client.dart';

class TestAuth extends AuthController {
  TestAuth(this.initial);
  final AuthState initial;
  @override
  AuthState build() => initial;
}

class TestApi extends ApiClient {
  final calls = <String>[];
  final bodies = <Map<String, dynamic>>[];
  @override
  Future<void> remember(Map<String, dynamic> data) async {}
  @override
  Future<void> forget() async {}
  @override
  Future<Map<String, dynamic>> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    calls.add(path);
    bodies.add(body ?? {});
    if (path.endsWith('/members')) {
      return {
        'members': [
          {
            'id': 'm1',
            'display_name': 'Ana',
            'email': 'ana@example.test',
            'role': 'viewer',
            'user_id': 'u1',
          },
        ],
        'invitations': <dynamic>[],
      };
    }
    return {
      'user': {'id': 'u1', 'display_name': 'Ana', 'email': 'ana@example.test'},
      'households': <dynamic>[],
    };
  }
}

Future<TestApi> mount(
  WidgetTester tester,
  String route, {
  double width = 390,
  AuthState state = const AuthState(),
}) async {
  tester.view.physicalSize = Size(width, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final api = TestApi();
  router.go(route);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(prefs),
        apiClientProvider.overrideWithValue(api),
        authProvider.overrideWith(() => TestAuth(state)),
      ],
      child: const NidoApp(),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

void main() {
  test(
    'invitation links retain the fragment token without exposing other URL data',
    () {
      final token = 'a' * 43;
      expect(
        invitationToken(
          'https://nido.example/nido-finanzas/#/join?token=$token',
        ),
        token,
      );
      expect(invitationToken(' $token '), token);
    },
  );
  for (final width in [390.0, 900.0, 1440.0]) {
    testWidgets('Login, registration and join render at width $width', (
      tester,
    ) async {
      await mount(tester, '/login', width: width);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(tester.takeException(), isNull);
      router.go('/register');
      await tester.pumpAndSettle();
      expect(find.text('Creá tu cuenta familiar'), findsOneWidget);
      expect(tester.takeException(), isNull);
      router.go('/join');
      await tester.pumpAndSettle();
      expect(find.text('Unite a tu familia'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
    'Protected routes require a session; invalid passwords never reach the server',
    (tester) async {
      final api = await mount(tester, '/accounts');
      expect(find.text('Qué bueno volver a casa'), findsOneWidget);
      router.go('/register');
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Ana');
      await tester.enterText(fields.at(1), 'Familia Ana');
      await tester.enterText(fields.at(2), 'ana@example.test');
      await tester.enterText(fields.at(3), 'corta');
      await tester.enterText(fields.at(4), 'otra');
      await tester.ensureVisible(find.text('Crear mi familia'));
      await tester.tap(find.text('Crear mi familia'));
      await tester.pumpAndSettle();
      expect(find.text('Usá entre 12 y 128 caracteres.'), findsOneWidget);
      expect(api.calls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Family viewer sees members without invitation or permission controls',
    (tester) async {
      const state = AuthState(
        user: {'id': 'u1', 'display_name': 'Ana', 'email': 'ana@example.test'},
        families: [Family(id: 'family-a', name: 'Familia Ana', role: 'viewer')],
        activeId: 'family-a',
      );
      final api = await mount(tester, '/families', state: state);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            apiClientProvider.overrideWithValue(api),
            authProvider.overrideWith(() => TestAuth(state)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: FamilyPage())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Invitar integrante'), findsNothing);
      expect(find.text('ana@example.test'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
