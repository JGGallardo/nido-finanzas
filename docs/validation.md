# Verificación de la entrega

## Actualización 0.2 · cuentas familiares

29 tests Flutter y 14 tests backend aprobados localmente. El backend ejecuta SQL PostgreSQL mediante PGlite en la prueba local; CI incorpora una instancia PostgreSQL 17 para la misma suite. Análisis estático sin observaciones y build web correctos. Caché de la versión nueva: 42 archivos. Dependencias npm sin vulnerabilidades conocidas en esta comprobación.

Se probó localmente en navegador el alta de un administrador, una cuenta con ARS 1.500,50, la invitación y registro de otro integrante, el saldo compartido, ambos usuarios y la restauración de sesión. Se utilizaron únicamente datos ficticios.

La versión 0.2 está [publicada en Railway](https://nido-app-production-0bc52c40.up.railway.app/nido-finanzas/) con PostgreSQL propio y volumen persistente. Docker compiló correctamente; las migraciones y `/health` respondieron con éxito. La prueba HTTPS con dos usuarios ficticios comprobó cookies Secure/HttpOnly/SameSite, aislamiento entre dos familias, invitación de un solo uso, acceso de lectura al saldo de ARS 1,25, rechazo de escritura y cierre de sesión con revocación. El navegador público mostró el login, el panel, los dos integrantes y el registro. La [suite CI](https://github.com/JGGallardo/nido-finanzas/actions/runs/52652588339) terminó con éxito, incluidos los 14 tests sobre PostgreSQL 17. Detalles y límites en [cuentas familiares](family-accounts.md).

## Entrega inicial publicada

Fecha: 7 de octubre de 2026. Flutter 3.47.6 stable, Dart 3.13.5, Node.js 22.13.0. Build web de producción con base `/nido-finanzas/` y recursos Flutter incluidos localmente.

| Verificación | Resultado |
|---|---|
| `dart format lib test` | Código formateado |
| `flutter analyze --no-pub` | Sin observaciones |
| `flutter test --no-pub --coverage` | 23 tests aprobados |
| `flutter build web --release --base-href /nido-finanzas/ --no-web-resources-cdn` | Build correcto |
| Generación del service worker propio | Caché versionado de 41 archivos |
| Backend: sintaxis de app, servidor y pool | Correcta |
| Backend: test HTTP | 1 test aprobado |
| SQLite nativo: cierre y reapertura | Datos conservados |
| Navegador: creación de cuenta con centavos y recarga | Datos conservados |
| Navegador: apertura, creación y eliminación lógica con servidor detenido | Correctas |
| UI: todos los módulos a 390, 900 y 1440 px | Tests sin desbordes |
| Browser: vista móvil 390 × 844 y desktop 1440 × 1000 | Inspección visual correcta |

Los tests financieros comprueban conservación del consolidado en transferencias, exclusión de transferencias de ingresos/gastos, importes exactos, límites mensuales y cuotas con distribución de centavos. Los tests del repositorio cubren aislamiento por hogar, rechazo de referencias inválidas, rollback de transacciones, outbox, subcategorías sin ciclos, presupuestos únicos, pagos de cuotas/recurrentes, deudas parciales y aportes a metas.

La comprobación offline se realizó después de una primera carga completa y de instalar la caché del sitio. Se detuvo el servidor local, se recargó la app, se creó una cuenta temporal de ARS 8,42 y se eliminó lógicamente para dejar la demo original. No se modificó información financiera real.

## Publicación remota

Repositorio público independiente: [JGGallardo/nido-finanzas](https://github.com/JGGallardo/nido-finanzas).

Aplicación publicada: [Nido Finanzas](https://jggallardo.github.io/nido-finanzas/). Se abrió el enlace público y se comprobó la carga del dashboard, los datos demo y SQLite en el navegador.

La [primera ejecución de GitHub Actions](https://github.com/JGGallardo/nido-finanzas/actions/runs/37628880216) aprobó generación, formato, análisis, tests, compilación web, caché offline y verificación del backend. Los trabajos `verify` y `deploy` terminaron con éxito. El árbol de archivos publicado coincide exactamente con el MVP comprobado localmente. Pages utiliza GitHub Actions como origen y las actualizaciones de `main` publican automáticamente.

No se han ejecutado builds Android, iOS, Windows, macOS o Linux. Las carpetas de plataforma están preparadas; faltan toolchains, firmas y pruebas en dispositivos. La descripción anterior conserva el historial del MVP inicial; la versión 0.2 ya usa PostgreSQL en Railway para familias conectadas. La sincronización offline familiar sigue pendiente.
