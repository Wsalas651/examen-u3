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
- `trivy-secret.yaml`: excepción para el valor exacto de la clave pública `anon`
  distribuida en la app. Se comprobó su rol; no se excluyen archivos completos,
  otros JWT ni claves privilegiadas. Su protección depende de las políticas RLS.

Los workflows se ejecutan en push y pull request a `main`, `develop` y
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

1. Hacer push a `Sprint-08` o abrir un pull request.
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

## Referencias

- [Ejecutar tareas con Docker Compose](https://docs.docker.com/compose/how-tos/jobs/).
- [Configurar Flutter en Actions](https://github.com/subosito/flutter-action).
