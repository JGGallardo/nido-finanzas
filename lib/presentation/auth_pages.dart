import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/auth.dart';
import 'theme.dart';
import 'widgets.dart';

String invitationToken(String input) {
  final raw = input.trim();
  if (RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(raw)) return raw;
  final uri = Uri.tryParse(raw);
  return Uri.tryParse(uri?.fragment ?? '')?.queryParameters['token'] ??
      uri?.queryParameters['token'] ??
      raw;
}

class AuthBoundary extends ConsumerWidget {
  const AuthBoundary({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider);
    if (session.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (session.demo) return child;
    if (session.user == null) return const AuthPage();
    if (session.active == null) return const FamilyChooserPage();
    return child;
  }
}

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key, this.mode = 'login', this.token});
  final String mode;
  final String? token;
  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _email = TextEditingController(),
      _password = TextEditingController(),
      _confirm = TextEditingController(),
      _family = TextEditingController(),
      _invitation = TextEditingController();
  bool _busy = false, _showPassword = false;
  bool _redirected = false;
  String? _error;
  Map<String, dynamic>? _preview;
  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider, (_, session) {
      if (!_redirected && widget.mode == 'login' && session.user != null) {
        _redirected = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.go(
              widget.token == null
                  ? '/dashboard'
                  : '/join?token=${Uri.encodeComponent(widget.token!)}',
            );
          }
        });
      }
    }, fireImmediately: true);
    if (widget.token != null) {
      _invitation.text = widget.token!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inspect();
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _email,
      _password,
      _confirm,
      _family,
      _invitation,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _inspect() async {
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
    });
    try {
      final data = await ref
          .read(apiClientProvider)
          .request(
            '/auth/invitation',
            method: 'POST',
            body: {'token': invitationToken(_invitation.text)},
          );
      if (mounted) setState(() => _preview = data);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(authProvider.notifier),
          session = ref.read(authProvider);
      if (widget.mode == 'join' && session.user != null) {
        await auth.accept(invitationToken(_invitation.text));
      } else {
        await auth.authenticate(
          widget.mode == 'register'
              ? 'register'
              : widget.mode == 'join'
              ? 'join'
              : 'login',
          {
            'email': _email.text.trim(),
            'password': _password.text,
            if (widget.mode != 'login') 'display_name': _name.text.trim(),
            if (widget.mode == 'register')
              'household_name': _family.text.trim(),
            if (widget.mode == 'join')
              'token': invitationToken(_invitation.text),
          },
        );
      }
      if (mounted) {
        context.go(
          widget.mode == 'login' && widget.token != null
              ? '/join?token=${Uri.encodeComponent(widget.token!)}'
              : '/dashboard',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authProvider),
        registering = widget.mode == 'register',
        joining = widget.mode == 'join';
    final signedInJoin = joining && session.user != null;
    final title = registering
        ? 'Creá tu cuenta familiar'
        : joining
        ? 'Unite a tu familia'
        : 'Qué bueno volver a casa';
    final form = Container(
      constraints: const BoxConstraints(maxWidth: 460),
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.spa_rounded, color: green, size: 36),
            const SizedBox(height: 10),
            Text(
              'nido',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: green,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              registering
                  ? 'Un espacio compartido para tu familia. Vos administrás quiénes pueden entrar.'
                  : joining
                  ? 'Cada integrante entra con su propio usuario.'
                  : 'Ingresá con tu usuario y elegí la familia que querés organizar.',
            ),
            const SizedBox(height: 24),
            if (joining) ...[
              TextFormField(
                controller: _invitation,
                decoration: const InputDecoration(
                  labelText: 'Enlace o código de invitación',
                  prefixIcon: Icon(Icons.link),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Pegá tu invitación.'
                    : null,
                onChanged: (_) {
                  if (_preview != null) setState(() => _preview = null);
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : _inspect,
                  child: const Text('Ver invitación'),
                ),
              ),
              if (_preview != null)
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: green.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_preview!['household_name']}\nInvitación para ${_preview!['email_hint']} · ${_preview!['role'] == 'viewer' ? 'Solo lectura' : 'Puede editar'}',
                  ),
                ),
            ],
            if (signedInJoin) ...[
              Text(
                'Vas a ingresar como ${session.user!['display_name']} (${session.user!['email']}).',
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        try {
                          await ref.read(authProvider.notifier).logout();
                        } catch (e) {
                          if (mounted) {
                            setState(() => _error = friendlyError(e));
                          }
                        }
                      },
                child: const Text('Usar otro usuario'),
              ),
            ] else ...[
              if (widget.mode != 'login') ...[
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Tu nombre',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Ingresá tu nombre.'
                      : null,
                ),
                const SizedBox(height: 12),
              ],
              if (registering) ...[
                TextFormField(
                  controller: _family,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Nombre de la familia',
                    hintText: 'Por ejemplo, Familia Gallardo',
                    prefixIcon: Icon(Icons.home_outlined),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Dale un nombre a tu familia.'
                      : null,
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                maxLength: 254,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: (v) =>
                    v != null &&
                        RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim())
                    ? null
                    : 'Ingresá un email válido.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: !_showPassword,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: [
                  registering || joining
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'Contraseña',
                  helperText: registering || joining
                      ? 'Entre 12 y 128 caracteres.'
                      : null,
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _showPassword
                        ? 'Ocultar contraseña'
                        : 'Mostrar contraseña',
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
                validator: (v) => v == null || v.isEmpty
                    ? 'Ingresá tu contraseña.'
                    : (registering || joining) &&
                          (v.length < 12 || v.length > 128)
                    ? 'Usá entre 12 y 128 caracteres.'
                    : null,
                onFieldSubmitted: (_) {
                  if (!_busy) _submit();
                },
              ),
              if (registering || joining) ...[
                const SizedBox(height: 18),
                TextFormField(
                  controller: _confirm,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Repetí la contraseña',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  validator: (v) => v != _password.text
                      ? 'Las contraseñas no coinciden.'
                      : null,
                ),
              ],
            ],
            if (_error != null || (!joining && session.error != null)) ...[
              const SizedBox(height: 18),
              Text(
                _error ?? session.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy || session.loading ? null : _submit,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text(
                  _busy
                      ? 'Un momento…'
                      : registering
                      ? 'Crear mi familia'
                      : joining
                      ? signedInJoin
                            ? 'Aceptar invitación'
                            : 'Crear usuario y unirme'
                      : 'Iniciar sesión',
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (!registering && !joining)
              OutlinedButton(
                onPressed: _busy ? null : () => context.go('/register'),
                child: const Text('Crear una cuenta familiar'),
              ),
            if (registering || joining)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => context.go(
                        '/login${joining && _invitation.text.isNotEmpty ? '?token=${Uri.encodeComponent(invitationToken(_invitation.text))}' : ''}',
                      ),
                child: const Text('Ya tengo un usuario · Iniciar sesión'),
              ),
            if (!joining)
              TextButton(
                onPressed: _busy ? null : () => context.go('/join'),
                child: const Text('Tengo una invitación'),
              ),
            const Divider(height: 30),
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      await ref.read(authProvider.notifier).enterDemo();
                      if (context.mounted) context.go('/dashboard');
                    },
              icon: const Icon(Icons.explore_outlined),
              label: const Text('Probar con datos de ejemplo'),
            ),
            const Text(
              'La demo es independiente de los datos de tu familia.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, size) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: size.maxHeight),
              child: Padding(
                padding: EdgeInsets.all(size.maxWidth >= 900 ? 48 : 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (size.maxWidth >= 1000)
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 72),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 430),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.home_work_outlined,
                                  color: green,
                                  size: 66,
                                ),
                                const SizedBox(height: 28),
                                Text(
                                  'Un solo hogar.\nTodos en la misma página.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .displaySmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -1.3,
                                        height: 1.15,
                                      ),
                                ),
                                const SizedBox(height: 24),
                                const Text(
                                  'Cuentas, gastos y planes compartidos. Cada persona con su usuario, y tu familia con su propio espacio.',
                                  style: TextStyle(fontSize: 17, height: 1.6),
                                ),
                                const SizedBox(height: 30),
                                const Text(
                                  'Creá tu familia  →  Invitá a sus integrantes  →  Organizate en equipo',
                                  style: TextStyle(
                                    color: green,
                                    fontWeight: FontWeight.w600,
                                    height: 1.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Flexible(child: form),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FamilyChooserPage extends ConsumerStatefulWidget {
  const FamilyChooserPage({super.key});
  @override
  ConsumerState<FamilyChooserPage> createState() => _FamilyChooserPageState();
}

class _FamilyChooserPageState extends ConsumerState<FamilyChooserPage> {
  bool busy = false;
  String? error;
  Future<void> create() async {
    final name = await askFamilyName(context);
    if (name == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(authProvider.notifier).createFamily(name);
      if (mounted) context.go('/dashboard');
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.spa_rounded, color: green, size: 44),
                  const SizedBox(height: 20),
                  Text(
                    'Tu espacio familiar',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Hola, ${session.user?['display_name'] ?? ''}. Elegí la familia con la que querés trabajar.',
                  ),
                  const SizedBox(height: 24),
                  for (final family in session.families)
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(16),
                        leading: const SoftIcon(Icons.home_outlined),
                        title: Text(family.name),
                        subtitle: Text(family.roleLabel),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: busy
                            ? null
                            : () async {
                                await ref
                                    .read(authProvider.notifier)
                                    .select(family.id);
                                if (context.mounted) context.go('/dashboard');
                              },
                      ),
                    ),
                  if (session.families.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        'Todavía no integrás una familia. Podés crear una o aceptar una invitación.',
                      ),
                    ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: busy ? null : create,
                    icon: const Icon(Icons.add),
                    label: Text(busy ? 'Creando…' : 'Crear otra familia'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => context.go('/join'),
                    child: const Text('Unirme con una invitación'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            try {
                              await ref.read(authProvider.notifier).logout();
                              if (context.mounted) context.go('/login');
                            } catch (e) {
                              if (mounted) {
                                setState(() => error = friendlyError(e));
                              }
                            }
                          },
                    child: const Text('Cerrar sesión'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<String?> askFamilyName(
  BuildContext context, {
  String initial = '',
}) async {
  final controller = TextEditingController(text: initial);
  final key = GlobalKey<FormState>();
  final value = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(initial.isEmpty ? 'Nueva familia' : 'Nombre de la familia'),
      content: Form(
        key: key,
        child: TextFormField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Nombre'),
          validator: (v) =>
              v == null || v.trim().isEmpty ? 'Ingresá un nombre.' : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) {
              Navigator.pop(context, controller.text.trim());
            }
          },
          child: const Text('Guardar'),
        ),
      ],
    ),
  );
  // The route finishes its exit animation before disposing its controller.
  await Future<void>.delayed(const Duration(milliseconds: 250));
  controller.dispose();
  return value;
}
