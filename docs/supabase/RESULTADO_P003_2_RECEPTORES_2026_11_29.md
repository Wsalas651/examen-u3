# P003-2 — Validación negativa de receptores

Fecha: **29/11/2026**, America/Lima. Resultado: **APROBADA**.
Proyecto consultado: `nedeqnvpkalrchswrapr`.

## Ejecución por consola

Script externo al repositorio:
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/p003_2_receptores_authenticated.sql`

SHA-256: `bc8d98dfb1005aa550bb556f5baf669396606254939a5f7d6326eb49a4ab9e3c`.

Se ejecutó `registrar_ficha_hu003` con rol PostgreSQL `authenticated`, claims
locales de un perfil temporal activo ENFERMERIA y asignación al área solicitante.
La preparación de fixtures se hizo con la conexión administrativa; **las llamadas
bajo prueba no se ejecutaron como postgres ni service_role**. No se usaron claves
ni sesiones de personas reales. La identidad se validó antes de cada grupo.

| Control | Resultado |
|---|---|
| current_user authenticated, auth.uid del actor, rol ENFERMERIA | PASS |
| Receptor activo ENFERMERIA del área solicitante: validador devuelve nombre canónico | PASS |
| Registro con receptor ENFERMERIA de otra área | Rechazado, SQLSTATE 22023 |
| Registro con receptor ENFERMERIA inactivo del área | Rechazado, SQLSTATE 22023 |
| Registro con receptor activo FARMACIA del área | Rechazado, SQLSTATE 22023 |
| Sin cabeceras, ítems, auditoría ni cambios de stock tras los rechazos | PASS |
| Perfiles/auth/asignaciones temporales revertidos; estado inicial restituido | PASS |

Los tres rechazos devolvieron:

> El receptor debe ser personal de Enfermería/Técnico activo y asignado al área solicitante.

## Aislamiento y límites

Transacción REPEATABLE READ con tiempos máximos de bloqueo/ejecución. Cada intento
inválido usa un subbloque de excepción: no acepta un error cualquiera; comprueba
el SQLSTATE y mensaje de la validación central del receptor. Si la RPC acepta la
petición o falla por una causa diferente, la prueba aborta y no se marca aprobada.

Los cinco perfiles ficticios (sin contraseña ni acceso emitido) y sus asignaciones
se crean dentro de un subbloque cuya excepción controlada revierte todos los
cambios. Después se comprueban ausencia de fixtures y conteos iniciales de Auth,
perfiles, asignaciones, fichas, ítems y auditoría, y total de stock. Solo se conserva
el resultado en una tabla temporal de la conexión. El COMMIT exterior no conserva
usuarios, pedidos ni movimientos de prueba; no cambia datos reales.

Esta ejecución comprueba las RPC instaladas bajo `authenticated` y sus validaciones
de servidor. **No es una prueba de login, emisión de JWT ni transporte HTTP de
PostgREST.** La exclusión visual de receptores inválidos corresponde a la validación
manual reportada por el usuario. No se repitieron P003-1 ni P003-3 automáticamente.
