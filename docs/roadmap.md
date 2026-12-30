# Próxima etapa

## Autenticación y hogares

La versión 0.2 publicada implementa sesiones revocables, contraseñas protegidas, límites de intentos, cookies web HttpOnly, almacenamiento seguro nativo, selector de familias, invitaciones y roles owner/editor/viewer. Ver [cuentas familiares](family-accounts.md). Falta verificar correo, recuperar contraseñas, MFA, probar los dispositivos nativos y ofrecer una migración voluntaria de datos locales hacia una familia.

## API Express y PostgreSQL

Las migraciones, validaciones de servidor, aislamiento por familia, transacciones e idempotencia de pagos están implementados. La suite local usa PGlite y CI configura PostgreSQL 17. Quedan auditoría de acciones, contratos OpenAPI, observabilidad, backups y sincronización offline con conflictos. Considerar RLS como segunda capa de aislamiento.

## Railway independiente

Proyecto nuevo `nido-finanzas` desplegado con servicios exclusivos `nido-app` y `Postgres`, volumen, credenciales, referencia privada `DATABASE_URL`, dominio HTTPS, CORS y healthcheck propios. Las migraciones se aplican al iniciar. Quedan backups, restauración y observabilidad operativa: el backup programado requiere workspace Pro y no se activó en el plan actual. No se modificaron recursos de otros productos.

## Producto y publicación comercial

- Implementar backup/exportación y restauración de datos locales antes de invitar a usuarios a registrar información importante.
- Anular pagos/aportes con movimientos de reversión; retiros y reasignación de metas; conciliación de tarjetas, cierre, pago de resumen y comisiones.
- Adjuntos de comprobantes, notificaciones locales, recurrentes opcionales automáticos y filtro por cuenta/categoría.
- Sincronización offline familiar y políticas de privacidad/retención.
- Definir monedas adicionales y conversión; el MVP solo admite ARS y permite elegir símbolo o código monetario.
- Revisar accesibilidad, tamaños de texto, lectores de pantalla y almacenamiento en Safari/Chrome móvil con dispositivos reales.
- Firmar Android e iOS con credenciales fuera del repositorio, definir identificadores finales de paquete, preparar fichas, screenshots, política de privacidad y cumplir los requisitos vigentes de las tiendas.
- Compilar y probar plataformas nativas con sus herramientas correspondientes. iOS/macOS requieren macOS con Xcode; Windows requiere Visual Studio con C++; Android requiere SDK/JDK. Las carpetas generadas no equivalen a builds nativos verificados.
- Pagos y suscripciones comerciales se mantienen fuera de esta etapa.
