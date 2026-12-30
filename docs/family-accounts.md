# Cuentas familiares · versión 0.2

## Flujo disponible

Desde el acceso se puede crear una familia con nombre, nombre del administrador, email y contraseña; ingresar con un usuario existente; o aceptar una invitación. Cada familia empieza con categorías predeterminadas, sin cuentas ni movimientos demo.

Un usuario puede integrar varias familias. La selección activa se recuerda por usuario. El administrador puede cambiar el nombre, crear invitaciones para edición o lectura, revocar invitaciones, cambiar permisos y quitar integrantes. El rol administrador no se degrada ni se elimina desde estos controles. Las operaciones financieras permanecen al quitar a un integrante.

Las invitaciones se crean para un email específico. El administrador obtiene un enlace para compartir en privado. No se envían correos automáticamente. El destinatario puede crear su usuario o entrar con uno existente. El enlace se invalida al aceptarlo, revocarlo, reemplazarlo o cumplir 7 días. El token se coloca en el fragmento del enlace, no en la ruta enviada al servidor web.

## Separación de datos

La demo mantiene la base Drift/SQLite existente, con su hogar y datos locales. Registrarse no sube ni copia esa información. La familia real utiliza `RemoteFinanceRepository`, la API REST y las tablas PostgreSQL normalizadas con `household_id`. Todos los accesos comprueban sesión y membresía en el backend. Las referencias entre cuentas, categorías y operaciones deben pertenecer a la misma familia.

Los datos familiares se consultan de nuevo cada 30 segundos y después de guardar. Los cambios requieren conexión. La sincronización SQLite ↔ PostgreSQL con escritura offline, resolución de conflictos y caché autenticada es una etapa posterior. La demo conserva su funcionamiento sin conexión después de la primera carga completa.

Las escrituras se serializan por familia dentro de transacciones PostgreSQL. Los comandos incluyen un UUID de idempotencia y una huella del contenido: un reintento no duplica un pago y reutilizar ese UUID con otra operación devuelve conflicto. Las cuotas, pagos de deudas y aportes generan su movimiento y actualizan el progreso en la misma transacción. Los contadores de pagos y el origen de movimientos generados no se pueden falsificar con el editor público.

## Sesiones y permisos

En web, sesión opaca en cookie `HttpOnly`, `Secure` en producción, `SameSite=Strict`, con prefijo `__Host-` y sin dominio compartido. Los tokens de sesión no se guardan en localStorage, sessionStorage ni SharedPreferences. En nativo se utiliza `flutter_secure_storage`; faltan pruebas con los toolchains y dispositivos de cada plataforma.

La aplicación web y la API están publicadas en el mismo origen HTTPS. GitHub Pages publica una entrada liviana que redirige directamente hacia ese origen, conserva la ruta del fragmento y ofrece un enlace visible como alternativa. Así también actualiza navegadores que conservan la demo Flutter en caché y evita cookies de terceros. El workflow usa la URL pública actual como valor predeterminado; la variable opcional del repositorio `NIDO_API_BASE_URL` permite reemplazarla. `API_BASE_URL` y `REDIRECT_TO_SERVER` mantienen disponible la redirección para otros builds web.

Las contraseñas tienen de 12 a 128 caracteres y se almacenan con scrypt (N=65536, r=8, p=2), sal aleatoria por usuario y comparación de tiempo constante mediante Node crypto. Los tokens de sesión e invitación son aleatorios y solo se conservan sus huellas en PostgreSQL. Se limita la concurrencia del cálculo de contraseñas y los intentos de acceso. Las sesiones vencen a los 7 días o tras 12 horas de inactividad y se revocan al cerrar sesión.

Cada operación de escritura exige JSON, cabecera de la app y origen permitido para solicitudes web. Se usan consultas parametrizadas, lista de campos admitidos, límites de entrada, CSP y respuestas sin caché. Los usuarios de lectura tienen controles de edición deshabilitados y el servidor rechaza cualquier intento de escritura. Solo el administrador gestiona miembros e invitaciones.

Referencias: [OWASP: almacenamiento de contraseñas](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html), [OWASP: sesiones](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html). Estas medidas no equivalen a una auditoría externa.

## Prueba local completa

Desde la raíz:

```sh
flutter pub get
flutter build web --release --base-href /nido-finanzas/ --no-web-resources-cdn
node tool/generate_sw.mjs
cd backend
npm ci
npm run preview
```

Abrir `http://127.0.0.1:8082/nido-finanzas/`. `PREVIEW_PORT` permite cambiar el puerto. El servidor escucha solamente en `127.0.0.1`. Utiliza PostgreSQL embebido PGlite para ejecutar las mismas migraciones y consultas, con datos de revisión en `backend/.preview-data/`, excluidos de Git y Docker. Este servidor se niega a iniciar con `NODE_ENV=production`. El servicio de producción usa `pg` y PostgreSQL independiente.

En Windows, los plugins Flutter requieren enlaces de directorio. Si el SDK no puede crearlos, las comprobaciones web y tests pueden ejecutarse tras preparar enlaces locales de los plugins; no se cambiaron las opciones de seguridad de Windows durante esta entrega. Los enlaces generados y el SDK quedan fuera del repositorio.

## Servicio PostgreSQL real

Configurar un PostgreSQL nuevo, exclusivo para Nido. Copiar `backend/.env.example` a `.env`, configurar `DATABASE_URL` y `APP_ORIGIN`, y ejecutar `npm start`. El servidor aplica `001_initial.sql` y `002_family_auth.sql` una sola vez, con transacción y bloqueo de migraciones. `/health` queda disponible después de esa inicialización.

`Dockerfile` prepara Flutter web y Node 22 en una imagen, sirve la web bajo `/nido-finanzas/` y la API bajo `/api/v1`. El SDK se descarga desde el archivo oficial y se comprueba su SHA-256. Railway detecta `Dockerfile`; healthcheck `/health`, puerto 8080 y política de reinicios se configuran directamente en el servicio. El formato anterior `railway.json` se retiró porque Railway ya no permite activarlo en servicios nuevos. Docker no está instalado en el entorno local; la imagen se valida mediante el despliegue autorizado en Railway.

Despliegue activo: [Nido Finanzas](https://nido-app-production-0bc52c40.up.railway.app/nido-finanzas/). Proyecto Railway `nido-finanzas` (`0d5ab2cb-6893-46c9-a627-c53c129279e5`), entorno `production`, servicio `nido-app` y servicio `Postgres` exclusivos. PostgreSQL utiliza la base `nido_finanzas` y volumen persistente. `DATABASE_URL` referencia `${{Postgres.DATABASE_URL}}` por la red privada; las credenciales no se copiaron al repositorio. `APP_ORIGIN` y `CORS_ORIGIN` usan el dominio HTTPS del servicio. Ningún recurso de Mercado Simple participa en este despliegue.

La imagen Docker se construyó y desplegó correctamente en Railway, y las migraciones se aplicaron a PostgreSQL real antes de responder `/health`. El código queda conectado a `main` para las próximas publicaciones. La comprobación HTTPS incluyó registro, sesión segura, dos familias, invitación de un solo uso, saldo compartido, rechazo de escrituras de lectura y revocación de sesión.

El volumen persistente no sustituye un backup. La programación automática de backups no está activada: Railway la rechazó porque requiere un workspace Pro en el plan actual. No se cambió el plan. Falta implementar una política de copias y comprobar una restauración antes de un uso amplio con datos importantes.

## API principal

| Método y ruta bajo `/api/v1` | Función |
|---|---|
| `POST /auth/register` | Crear administrador y familia |
| `POST /auth/login`, `GET /auth/me`, `POST /auth/logout` | Sesión |
| `POST /auth/invitation`, `POST /auth/join` | Consultar invitación y crear integrante |
| `POST /invitations/accept` | Unir un usuario existente |
| `POST /households`, `PATCH /households/:id` | Crear o renombrar familia |
| `GET /households/:id/members` | Listar integrantes y, para administradores, invitaciones |
| `POST /households/:id/invitations` | Crear enlace de invitación |
| `PATCH/DELETE /households/:id/members/:memberId` | Gestionar permiso o acceso |
| `DELETE /households/:id/invitations/:invitationId` | Revocar invitación |
| `GET /households/:id/finance` | Consultar información compartida |
| `POST /households/:id/commands` | Guardar, eliminar lógicamente o registrar pagos/aportes |

## Validación y límites de esta entrega

29 tests Flutter aprobados; incluyen acceso protegido, formularios y todos los módulos a 390, 900 y 1440 px. 14 tests backend aprobados tanto localmente con PGlite como en CI contra PostgreSQL 17. Análisis estático y compilación web verificados. Auditoría de dependencias npm sin vulnerabilidades conocidas en esta comprobación. [CI del código desplegado](https://github.com/JGGallardo/nido-finanzas/actions/runs/52652588339).

Prueba de navegador con datos ficticios: crear familia como administrador, generar invitación, guardar cuenta de ARS 1.500,50, cerrar sesión, registrar un segundo usuario con la invitación, comprobar el mismo saldo y ambos integrantes, recargar y conservar la sesión, y cerrar sesión. No se utilizaron datos financieros reales.

Pendientes para una siguiente etapa: verificar emails, recuperación de contraseña por correo, MFA, transferencia del administrador, auditoría de acciones, backups operativos, pruebas nativas, sincronización offline familiar y revisión de seguridad antes de un lanzamiento comercial amplio.
