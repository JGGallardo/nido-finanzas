import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/auth.dart';
import 'auth_pages.dart';
import 'widgets.dart';

final familyDetailsProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final family = ref.watch(authProvider).active;
  if (family == null) {
    return {'members': <dynamic>[], 'invitations': <dynamic>[]};
  }
  return ref
      .watch(apiClientProvider)
      .request('/households/${family.id}/members');
});

class FamilyPage extends ConsumerStatefulWidget {
  const FamilyPage({super.key});
  @override
  ConsumerState<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends ConsumerState<FamilyPage> {
  bool busy = false;
  String? error;
  Future<void> action(Future<void> Function() work) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
      ref.invalidate(familyDetailsProvider);
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> invite() async {
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const InviteDialog(),
    );
    if (data == null || !mounted) return;
    String? copyMessage;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          title: const Text('Tu invitación está lista'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Compartí este enlace en privado con la persona invitada. Vence en 7 días y se puede usar una sola vez.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: data['url'] as String,
                  readOnly: true,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Enlace de invitación',
                  ),
                ),
                if (copyMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(copyMessage!),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Listo'),
            ),
            FilledButton.icon(
              onPressed: () async {
                try {
                  await Clipboard.setData(
                    ClipboardData(text: data['url'] as String),
                  );
                  if (context.mounted) {
                    updateDialog(() => copyMessage = 'Enlace copiado');
                  }
                } catch (_) {
                  if (context.mounted) {
                    updateDialog(
                      () => copyMessage =
                          'El navegador bloqueó la copia. Seleccioná el enlace y copialo manualmente.',
                    );
                  }
                }
              },
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copiar enlace'),
            ),
          ],
        ),
      ),
    );
    ref.invalidate(familyDetailsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authProvider), family = session.active;
    if (session.demo || family == null) {
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('Una cuenta para toda tu familia'),
            const SizedBox(height: 12),
            const Text(
              'Creá un espacio familiar e invitá a sus integrantes. Cada persona ingresa con su propio email y contraseña. La información de esta demo no se mezcla con tu familia.',
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => context.go('/register'),
              icon: const Icon(Icons.home_outlined),
              label: const Text('Crear mi cuenta familiar'),
            ),
            TextButton(
              onPressed: () => context.go('/login'),
              child: const Text('Ya tengo un usuario'),
            ),
          ],
        ),
      );
    }
    final admin = family.role == 'owner';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SoftIcon(Icons.home_outlined),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          family.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(family.roleLabel),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '${session.user!['display_name']} · ${session.user!['email']}',
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => context.go('/families'),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Cambiar o crear familia'),
                  ),
                  if (admin)
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              final name = await askFamilyName(
                                context,
                                initial: family.name,
                              );
                              if (name != null) {
                                await action(() async {
                                  final data = await ref
                                      .read(apiClientProvider)
                                      .request(
                                        '/households/${family.id}',
                                        method: 'PATCH',
                                        body: {'name': name},
                                      );
                                  await ref
                                      .read(authProvider.notifier)
                                      .apply(data);
                                });
                              }
                            },
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Cambiar nombre'),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ref
            .watch(familyDetailsProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Panel(
                child: Column(
                  children: [
                    Text(friendlyError(e)),
                    TextButton(
                      onPressed: () => ref.invalidate(familyDetailsProvider),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
              data: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const SectionTitle('Integrantes'),
                            if (admin)
                              FilledButton.icon(
                                onPressed: busy ? null : invite,
                                icon: const Icon(
                                  Icons.person_add_alt_1_outlined,
                                ),
                                label: const Text('Invitar integrante'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Administrador: gestiona la familia. Edición: registra operaciones. Solo lectura: consulta la información.',
                        ),
                        for (final member in data['members'] as List)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.person_outline),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            member['display_name'],
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            member['email'],
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (member['role'] == 'owner')
                                      const Chip(label: Text('Administrador')),
                                  ],
                                ),
                                if (member['role'] != 'owner')
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: admin
                                        ? Row(
                                            children: [
                                              Expanded(
                                                child: DropdownButtonFormField<String>(
                                                  key: ValueKey(
                                                    '${member['id']}:${member['role']}',
                                                  ),
                                                  initialValue: member['role'],
                                                  decoration:
                                                      const InputDecoration(
                                                        labelText: 'Permiso',
                                                      ),
                                                  items: const [
                                                    DropdownMenuItem(
                                                      value: 'editor',
                                                      child: Text(
                                                        'Puede editar',
                                                      ),
                                                    ),
                                                    DropdownMenuItem(
                                                      value: 'viewer',
                                                      child: Text(
                                                        'Solo lectura',
                                                      ),
                                                    ),
                                                  ],
                                                  onChanged: busy
                                                      ? null
                                                      : (role) {
                                                          if (role != null) {
                                                            action(() async {
                                                              await ref
                                                                  .read(
                                                                    apiClientProvider,
                                                                  )
                                                                  .request(
                                                                    '/households/${family.id}/members/${member['id']}',
                                                                    method:
                                                                        'PATCH',
                                                                    body: {
                                                                      'role':
                                                                          role,
                                                                    },
                                                                  );
                                                            });
                                                          }
                                                        },
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              IconButton(
                                                tooltip: 'Quitar integrante',
                                                onPressed: busy
                                                    ? null
                                                    : () async {
                                                        final confirmed =
                                                            await confirmFamilyAction(
                                                              context,
                                                              '¿Quitar a ${member['display_name']}?',
                                                              'Esta persona dejará de tener acceso a los datos de la familia. Sus operaciones se conservan.',
                                                            );
                                                        if (confirmed) {
                                                          await action(() async {
                                                            await ref
                                                                .read(
                                                                  apiClientProvider,
                                                                )
                                                                .request(
                                                                  '/households/${family.id}/members/${member['id']}',
                                                                  method:
                                                                      'DELETE',
                                                                );
                                                          });
                                                        }
                                                      },
                                                icon: const Icon(
                                                  Icons.person_remove_outlined,
                                                ),
                                              ),
                                            ],
                                          )
                                        : Text(
                                            member['role'] == 'editor'
                                                ? 'Puede editar'
                                                : 'Solo lectura',
                                          ),
                                  ),
                                const Divider(height: 24),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (admin) ...[
                    const SizedBox(height: 20),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionTitle('Invitaciones'),
                          const SizedBox(height: 12),
                          if ((data['invitations'] as List).isEmpty)
                            const Text('Todavía no creaste invitaciones.'),
                          for (final invite in data['invitations'] as List)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(invite['email']),
                              subtitle: Text(
                                invite['accepted_at'] != null
                                    ? 'Aceptada'
                                    : invite['revoked_at'] != null
                                    ? 'Revocada'
                                    : DateTime.parse(
                                        invite['expires_at'].toString(),
                                      ).isBefore(DateTime.now())
                                    ? 'Vencida'
                                    : '${invite['role'] == 'editor' ? 'Puede editar' : 'Solo lectura'} · Pendiente',
                              ),
                              trailing:
                                  invite['accepted_at'] == null &&
                                      invite['revoked_at'] == null &&
                                      DateTime.parse(
                                        invite['expires_at'].toString(),
                                      ).isAfter(DateTime.now())
                                  ? TextButton(
                                      onPressed: busy
                                          ? null
                                          : () async {
                                              if (await confirmFamilyAction(
                                                context,
                                                '¿Revocar invitación?',
                                                'El enlace dejará de funcionar. Podés crear una nueva invitación cuando quieras.',
                                              )) {
                                                await action(() async {
                                                  await ref
                                                      .read(apiClientProvider)
                                                      .request(
                                                        '/households/${family.id}/invitations/${invite['id']}',
                                                        method: 'DELETE',
                                                      );
                                                });
                                              }
                                            },
                                      child: const Text('Revocar'),
                                    )
                                  : null,
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
      ],
    );
  }
}

class InviteDialog extends ConsumerStatefulWidget {
  const InviteDialog({super.key});
  @override
  ConsumerState<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends ConsumerState<InviteDialog> {
  final key = GlobalKey<FormState>(), email = TextEditingController();
  String role = 'editor';
  String? error;
  bool busy = false;
  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!key.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final family = ref.read(authProvider).active!;
      final data = await ref
          .read(apiClientProvider)
          .request(
            '/households/${family.id}/invitations',
            method: 'POST',
            body: {'email': email.text.trim(), 'role': role},
          );
      if (mounted) Navigator.pop(context, data);
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Invitar a tu familia'),
    content: SizedBox(
      width: 420,
      child: Form(
        key: key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email de la persona',
              ),
              validator: (v) =>
                  v != null &&
                      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim())
                  ? null
                  : 'Ingresá un email válido.',
            ),
            const SizedBox(height: 20),
            DropdownButtonFormField<String>(
              initialValue: role,
              decoration: const InputDecoration(labelText: 'Permiso'),
              items: const [
                DropdownMenuItem(value: 'editor', child: Text('Puede editar')),
                DropdownMenuItem(value: 'viewer', child: Text('Solo lectura')),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null) setState(() => role = v);
                    },
            ),
            const SizedBox(height: 18),
            const Text(
              'Vas a obtener un enlace para compartir. La persona crea su propio usuario; no necesita tu contraseña.',
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: busy ? null : submit,
        child: Text(busy ? 'Creando…' : 'Crear invitación'),
      ),
    ],
  );
}

Future<bool> confirmFamilyAction(
  BuildContext context,
  String title,
  String message,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    ) ??
    false;

class SessionMenu extends ConsumerWidget {
  const SessionMenu({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider);
    final name = session.user?['display_name'] as String? ?? 'Mi hogar';
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0])
        .join()
        .toUpperCase();
    return PopupMenuButton<String>(
      tooltip: 'Tu usuario y familia',
      onSelected: (value) async {
        if (value == 'family') context.go('/family');
        if (value == 'switch') context.go('/families');
        if (value == 'register') context.go('/register');
        if (value == 'logout') {
          try {
            await ref.read(authProvider.notifier).logout();
            if (context.mounted) context.go('/login');
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(friendlyError(e))));
            }
          }
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: Text(session.demo ? 'Hogar de ejemplo' : name),
        ),
        const PopupMenuItem(value: 'family', child: Text('Mi familia')),
        if (session.demo)
          const PopupMenuItem(
            value: 'register',
            child: Text('Crear cuenta familiar'),
          ),
        if (!session.demo)
          const PopupMenuItem(value: 'switch', child: Text('Cambiar familia')),
        PopupMenuItem(
          value: 'logout',
          child: Text(session.demo ? 'Salir de la demo' : 'Cerrar sesión'),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: CircleAvatar(
          radius: 18,
          backgroundColor: const Color(0xFFE6EBDD),
          child: Text(
            initials,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF286552),
            ),
          ),
        ),
      ),
    );
  }
}
