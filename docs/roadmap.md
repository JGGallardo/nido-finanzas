# Próxima etapa

## Autenticación y hogares

La versión 0.2 implementa sesiones revocables, contraseñas protegidas, límites de intentos, cookies web HttpOnly, almacenamiento seguro nativo, selector de familias, invitaciones y roles owner/editor/viewer. Ver [cuentas familiares](family-accounts.md). Falta activar el backend público, verificar correo, recuperar contraseñas, MFA, probar los dispositivos nativos y ofrecer una migración voluntaria de datos locales hacia una familia.

## API Express y PostgreSQL

Las migraciones, validaciones de servidor, aislamiento por familia, transacciones e idempotencia de pagos están implementados. La suite local usa PGlite y CI configura PostgreSQL 17. Quedan auditoría de acciones, contratos OpenAPI, observabilidad, backups y sincronización offline con conflictos. Considerar RLS como segunda capa de aislamiento.

## Railway independiente

Crear un nuevo proyecto Railway con dos servicios exclusivos de Nido: API y PostgreSQL. Utilizar credenciales, volumen, variables, dominio y backups propios. Configurar `DATABASE_URL` mediante la referencia de ese PostgreSQL, CORS con el dominio elegido, healthcheck `/health`, HTTPS, límites de conexiones y migraciones durante el despliegue. Confirmar backups, restauración y observabilidad antes de recibir datos reales. Esta etapa no configura ni despliega Railway.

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
