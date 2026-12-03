# CI y entrega continua de SITRA-Luz

## Adaptación del ejemplo AppBanca

AppBanca levanta una API Python y PostgreSQL. SITRA-Luz es una aplicación
Flutter Android conectada a Supabase, por lo que no se copia esa API ni se
levanta una base PostgreSQL vacía como sustituto de Supabase.

Docker Compose ejecuta el análisis estático y las pruebas unitarias/de widgets
en un entorno Linux aislado. Las pruebas usan datos simulados; no ejecutan
migraciones ni escriben en la base de datos clínica.

## Archivos

- `docker-compose.yml`: servicio `calidad` y exportación de cobertura.
- `docker/flutter/Dockerfile`: Flutter 3.47.8 sobre Ubuntu 24.04.
- `.dockerignore`: excluye cachés, configuración Firebase y claves de firma.
- `.github/workflows/flutter_ci.yml`: calidad y entrega Android.
- `.github/workflows/ci.yml`: detección de secretos con Trivy.
- `.github/workflows/scheduled.yml`: revisión semanal y manual de calidad.
- `.github/workflows/smoke-entorno.yml`: disponibilidad manual del backend real.
- `scripts/ci/smoke_supabase.py`: comprobaciones HTTP con límite de 15 segundos
  por servicio; `smoke_supabase_test.py` valida el comprobador con datos simulados.
- `trivy-secret.yaml`: excepción para el valor exacto de la clave pública `anon`
  distribuida en la app. Se comprobó su rol; no se excluyen archivos completos,
  otros JWT ni claves privilegiadas. Su protección depende de las políticas RLS.

Los workflows de CI y seguridad se ejecutan en push y pull request a `main`, `develop` y
`Sprint-*`. También admiten ejecución manual desde Actions. El APK solo se
genera en push o ejecución manual y después de superar análisis y pruebas.
Cada ejecución identifica el commit evaluado.

## Ejecutar localmente

Requiere Docker Desktop iniciado, con contenedores Linux y Docker Compose v2.
Desde la raíz del repositorio:

```powershell
docker compose config --quiet
docker compose run --build --rm calidad
docker compose down
```

El comando devuelve error si falla el análisis o alguna prueba. La cobertura
queda en `artifacts/coverage/lcov.info`, excluida del control de versiones.
No hace falta ejecutar Flutter ni el emulador al mismo tiempo. En equipos con
8 GB de RAM conviene usar Actions para estas verificaciones.

## Configuración Android en GitHub

El secreto de Actions `GOOGLE_SERVICES_JSON` debe contener el archivo de
configuración Android de Firebase, con el cliente `pe.sitraluz.app`. Se restaura
temporalmente durante la compilación y se elimina al finalizar. No subir el
archivo al repositorio. No se necesitan claves de servicio de Firebase,
contraseñas de PostgreSQL ni claves privilegiadas de Supabase.

## Evidencia para el docente

1. Hacer push a `main` de `Wsalas651/examen-u3` o abrir un pull request.
2. Abrir Actions y comprobar ambos workflows para ese mismo commit.
3. En `SITRA-Luz CI y entrega Android`, revisar los jobs `calidad` y `entrega`.
4. Descargar los artefactos de cobertura y `SITRA-Luz-revision-<commit>`.
5. Instalar el APK de revisión en un dispositivo/emulador para validación manual.

Los artefactos se conservan 14 días. Este flujo demuestra integración y
**entrega continua**, no despliegue automático a Google Play ni a Supabase.
El APK usa firma de depuración y es exclusivamente de revisión. La publicación
real necesita un flujo de release con clave de subida y autorización de Play.
Las pruebas automatizadas no reemplazan la validación funcional de historias,
permisos RLS, movimientos reales, cámara, notificaciones o Drive.

## Revisión semanal

`Revisión semanal de SITRA-Luz` se ejecuta los lunes a las 06:17 de Perú/Colombia
(`17 11 * * 1`, UTC) sobre `main`. GitHub puede retrasar el inicio. También
puede ejecutarse desde **Actions → Revisión semanal de SITRA-Luz → Run workflow**.
Repite análisis y pruebas con Docker Compose, conserva cobertura e informa qué
dependencias tienen versiones nuevas. Ese informe es informativo: no es una
auditoría de vulnerabilidades, no modifica paquetes ni crea APK semanal.
La cobertura y el informe se conservan 14 días como artefactos.

## Comprobación manual de disponibilidad

Abrir **Actions → Disponibilidad de Supabase → Run workflow → main**.
El comprobador usa el backend público configurado en la app. Si se necesita
otro proyecto Supabase, configurar juntas las variables de Actions
`SUPABASE_URL` y `SUPABASE_PUBLIC_KEY` para ese proyecto; solo admite HTTPS y
claves públicas `anon`/`publishable`. No se crean entornos development/staging
ficticios: actualmente hay un único backend configurado.

- `GET /auth/v1/health`: exige HTTP 200 y una respuesta de salud con versión.
- `GET /rest/v1/areas?select=id&limit=0`: consulta el catálogo de áreas sin
  recuperar filas. Acepta HTTP 200 con `[]` o el rechazo PostgreSQL `42501`
  (HTTP 401/403), que demuestra disponibilidad con acceso anónimo restringido.
  Un 401 genérico, JWT inválido u otro error falla. No se usa la raíz OpenAPI,
  que Supabase restringe para claves públicas.

No se recuperan registros ni se consultan perfiles, fichas, stock o funciones RPC; no se usan
contraseñas, credenciales de usuarios ni claves `service_role`. Un error HTTP,
DNS o de conexión deja la ejecución en rojo. Los logs muestran solo servicio,
estado y duración. Un resultado verde verifica disponibilidad, no acredita que
el login, las migraciones, las políticas RLS o todas las historias funcionen.

Para ejecutar ambas comprobaciones desde la raíz local:

```powershell
python -m unittest discover -s scripts/ci -p '*_test.py' -v
python scripts/ci/smoke_supabase.py
```

## Referencias

- [Ejecutar tareas con Docker Compose](https://docs.docker.com/compose/how-tos/jobs/).
- [Configurar Flutter en Actions](https://github.com/subosito/flutter-action).
- [Endpoint de salud de Supabase Auth](https://supabase.com/kb/troubleshooting/how-do-i-check-gotrueapi-version-of-a-supabase-project-lQAnOR).
