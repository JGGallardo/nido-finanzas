import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/providers.dart';
import 'presentation/shell.dart';
import 'presentation/theme.dart';
import 'presentation/auth_pages.dart';
import 'services/api_config.dart';
import 'services/transport.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final apiOrigin = Uri.parse(ApiConfig.resolvedBaseUrl).origin;
  if (browserOrigin != null &&
      browserOrigin != apiOrigin &&
      !['localhost', '127.0.0.1'].contains(Uri.parse(browserOrigin!).host) &&
      ApiConfig.redirectToServer) {
    openWebApp(
      Uri.parse(
        '$apiOrigin/nido-finanzas/${browserFragment.isEmpty ? '#/login' : browserFragment}',
      ),
    );
    return;
  }
  await initializeDateFormatting('es_AR');
  final preferences = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [preferencesProvider.overrideWithValue(preferences)],
      child: const NidoApp(),
    ),
  );
}

final router = GoRouter(
  routes: [
    GoRoute(path: '/', redirect: (_, _) => '/login'),
    GoRoute(
      path: '/login',
      builder: (_, state) =>
          AuthPage(token: state.uri.queryParameters['token']),
    ),
    GoRoute(
      path: '/register',
      builder: (_, _) => const AuthPage(mode: 'register'),
    ),
    GoRoute(
      path: '/join',
      builder: (_, state) =>
          AuthPage(mode: 'join', token: state.uri.queryParameters['token']),
    ),
    GoRoute(
      path: '/families',
      builder: (_, _) => const AuthBoundary(child: FamilyChooserPage()),
    ),
    for (final item in destinations)
      GoRoute(
        path: item.path,
        builder: (context, state) =>
            AuthBoundary(child: AppShell(section: item.key)),
      ),
  ],
);

class NidoApp extends ConsumerWidget {
  const NidoApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'Nido Finanzas',
    debugShowCheckedModeBanner: false,
    theme: appTheme(false),
    darkTheme: appTheme(true),
    themeMode: ref.watch(themeProvider),
    locale: const Locale('es', 'AR'),
    supportedLocales: const [Locale('es', 'AR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    routerConfig: router,
  );
}
