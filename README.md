# Nido Finanzas

**Más calma. Más futuro.** Aplicación multiplataforma para organizar las finanzas del hogar, construida con Flutter y arquitectura local-first.

[Abrir la aplicación web](https://jggallardo.github.io/nido-finanzas/) · [Repositorio](https://github.com/JGGallardo/nido-finanzas) · [Publicaciones y controles](https://github.com/JGGallardo/nido-finanzas/actions)

## Estado de la versión 0.2

MVP local funcional con datos de demostración. Proyectos Android, iOS, web, Windows, macOS y Linux generados. La versión web es la plataforma compilada y verificada en esta etapa; las plataformas nativas requieren sus toolchains y pruebas en dispositivos antes de distribuir.

Esta versión incorpora registro de cuenta familiar, login, varios integrantes por familia, invitaciones y permisos. El backend Node/Express implementa sesiones y datos financieros compartidos sobre PostgreSQL propio. La vista local permite probar el flujo completo sin provisionar servicios externos. La activación pública de estos servicios está pendiente de aprobación; el enlace de Pages continúa mostrando la entrega anterior hasta activar el backend y publicar esta versión.

El proyecto es independiente de cualquier otro producto: almacenamiento, backend, configuración y servicios propios. La demo conserva SQLite local y funcionamiento offline. Las cuentas familiares usan la API y requieren conexión; la sincronización offline de datos familiares sigue pendiente. No hay pagos comerciales ni suscripciones.

## Cuentas familiares

- Crear una familia genera un usuario administrador y categorías iniciales; las cuentas, movimientos y saldos comienzan vacíos.
- Cada integrante usa su propio email y contraseña. Un usuario puede participar en varias familias y elegir con cuál trabajar.
- El administrador crea invitaciones dirigidas a un email, con permiso de edición o solo lectura. El enlace se comparte manualmente, vence a los 7 días y se usa una vez.
- El administrador cambia permisos, quita integrantes, revoca invitaciones y modifica el nombre de la familia. El administrador conserva su acceso.
- Cuentas, movimientos, presupuestos, pagos, cuotas, deudas y metas se comparten entre integrantes y se validan por familia en el servidor. La demo conserva sus datos separados.

Detalles de arquitectura, API, seguridad, validación y activación: [cuentas familiares](docs/family-accounts.md).

## Funcionalidades

- Dashboard: saldo consolidado, ingresos, gastos y balance mensual, evolución, distribución por categoría, vencimientos, presupuestos, metas y deudas.
- Cuentas de efectivo, banco, billetera, tarjeta, ahorros y otras; saldo inicial y saldo derivado del historial.
- Ingresos, gastos y transferencias: alta, edición, eliminación lógica, fecha, importe, categoría/subcategoría, cuenta y notas. Buscador y filtro por tipo/mes.
- Categorías y subcategorías personalizadas, protegidas contra ciclos y eliminación mientras están en uso.
- Presupuestos por categoría/mes, progreso y monto disponible/excedido. Incluyen subcategorías.
- Recurrentes con frecuencia, vencimiento y registro manual de pago.
- Tarjetas y compras en cuotas con distribución exacta, avance de cuotas registradas y proyección a seis meses.
- Deudas por pagar/cobrar, vencimiento y pagos/cobros parciales.
- Metas de ahorro con aportes mediante transferencias y progreso.
- Reportes de ingresos/gastos, saldo acumulado, categorías, comparación mensual y presupuesto vs. real.
- Tema claro/oscuro persistente, moneda ARS con símbolo/código configurable, navegación inferior móvil y menú lateral de escritorio.
- SQLite local nativo y SQLite WASM en navegador. Demo de seis meses, incluyendo transferencias y ejemplos de todos los módulos.
- Cola outbox transaccional, UUID, revisiones y eliminaciones lógicas para futura sincronización.

## Requisitos

- Flutter **3.47.6 stable**, Dart 3.13.5 (incluido en Flutter).
- Node.js >=22 para el backend y scripts de preview/caché offline.
- Git.
- Para Windows: modo desarrollador habilitado para enlaces simbólicos de plugins, y Visual Studio con C++ si se compila desktop.
- Para Android: Android SDK/JDK. Para iOS/macOS: macOS + Xcode. Para Linux: herramientas requeridas por Flutter desktop.

Las versiones se resuelven en `pubspec.lock` y `backend/package-lock.json`. El analizador se limita a `<14.5.0` por incompatibilidad detectada entre esa versión y build_runner 2.16.1. Revisar ese límite al actualizar el generador.

## Instalación y ejecución

Desde la raíz del proyecto:

```sh
flutter pub get
dart run build_runner build
flutter run -d chrome
```

Para dispositivos nativos, seleccionar el destino correspondiente en `flutter devices`, por ejemplo `flutter run -d windows` en un entorno con las herramientas necesarias.

En Windows, instalar el SDK de Flutter en una ruta sin espacios: el ejecutor de native assets de esta versión presenta problemas con rutas con espacios al ejecutar tests. La carpeta del proyecto puede tener espacios. No agregar el SDK al repositorio.

Los datos demo se crean una sola vez al entrar en la demo; cerrar y abrir no duplica registros. La demo funciona localmente. Las familias creadas con usuario requieren conexión con el servidor para consultar o modificar sus datos compartidos. La aplicación todavía no incluye backup/exportación desde la interfaz.

## Variables de entorno

`.env.example` documenta configuración pública Flutter y configuración privada de backend. Flutter no lee ese archivo automáticamente: utilizar `--dart-define` cuando se incorpore el adaptador REST:

```sh
flutter run --dart-define=API_BASE_URL=http://localhost:3000/api/v1 --dart-define=SYNC_ENABLED=false
```

Las variables del frontend quedan visibles en el build; jamás incluir claves privadas o contraseñas. `API_BASE_URL` configura la API de familias; si se omite, la web usa su propio origen y el cliente nativo usa localhost para desarrollo. `SYNC_ENABLED` sigue reservado para el futuro sincronizador SQLite ↔ PostgreSQL.

Para el servicio independiente:

```sh
cd backend
npm ci
# Copiar .env.example a .env y completar valores propios.
npm run check
npm test
npm start
```

`npm start` aplica las migraciones en PostgreSQL propio antes de abrir el servidor. La API implementa sesiones, miembros, invitaciones y operaciones financieras compartidas. `/health` responde con el estado del proceso. Para probar sin servicios externos, compilar la web y ejecutar `npm run preview` desde `backend`, luego abrir `http://127.0.0.1:8082/nido-finanzas/`. Esta revisión local utiliza PGlite y no expone el servidor a la red. Ver [cuentas familiares](docs/family-accounts.md).

## Verificación

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test --coverage
flutter build web --release --base-href /nido-finanzas/ --no-web-resources-cdn
node tool/generate_sw.mjs
```

Los tests cubren centavos y redondeo, transferencias, signo de saldos, ventanas mensuales, subcategorías, cuotas, recurrencias, restricciones entre hogares, rollback, outbox, pagos parciales, aportes, persistencia SQLite y todos los módulos a 390, 900 y 1440 px. El backend verifica salud, respuesta explícita de sync no implementado y endpoints inexistentes.

Para probar el build exacto publicado en Pages:

```sh
node tool/serve_web.mjs
```

Abrir `http://127.0.0.1:8080/nido-finanzas/`. El server de preview solo escucha en la interfaz local. El script de service worker genera un caché versionado del build completo, incluyendo SQLite, fuentes y CanvasKit. La primera carga requiere conexión y completar la caché antes de abrir offline. La navegación usa hash, por lo que las rutas no dependen de reescrituras del servidor.

## GitHub Pages

El workflow `.github/workflows/pages.yml` verifica formato, análisis, tests, build y backend antes de publicar. Los pull requests solo verifican. Cada actualización de `main` y las ejecuciones manuales despliegan la versión web en el entorno `github-pages`.

Repositorio: [JGGallardo/nido-finanzas](https://github.com/JGGallardo/nido-finanzas). GitHub Pages está configurado con **Source → GitHub Actions**. El estado de cada publicación se puede consultar en [Actions](https://github.com/JGGallardo/nido-finanzas/actions).

La demo de Pages conserva almacenamiento local. La versión con cuentas familiares debe activarse junto con un servidor HTTPS y PostgreSQL independiente. Web y API se sirven desde el mismo origen para proteger las sesiones con cookies HttpOnly. La variable GitHub `NIDO_API_BASE_URL` prepara la redirección desde Pages hacia ese servicio. No publicar esta versión para usuarios reales antes de configurar y comprobar el backend.

## Arquitectura y siguiente etapa

Consultar [cuentas familiares](docs/family-accounts.md), [arquitectura](docs/architecture.md), [próximos pasos](docs/roadmap.md) y [origen de assets SQLite](docs/web-assets.md). La próxima etapa es activar el backend independiente con PostgreSQL, verificar emails, recuperar contraseñas y desarrollar la sincronización offline familiar. Railway se configura después de autorizar el despliegue.

Pendientes: backup/restauración, anulación transaccional de pagos y aportes, gestión completa de resumen de tarjeta, retiros/reasignación de metas, adjuntos, notificaciones, multimoneda, pruebas nativas y preparación de tiendas. Las deudas y cuotas futuras son compromisos planificados; no alteran automáticamente el saldo hasta registrar sus movimientos.

## Propiedad y dependencias

Nombre provisional: Nido Finanzas. El repositorio no incluye una licencia que otorgue derechos de uso del código comercial del proyecto. Las dependencias conservan sus licencias originales.
