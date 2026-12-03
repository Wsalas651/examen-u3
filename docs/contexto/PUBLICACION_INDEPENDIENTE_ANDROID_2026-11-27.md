# Publicación independiente de SITRA-Luz — 27/11/2026

## Identidad Android

La publicación anterior de otro integrante utiliza `ap.sitra.luz.clinica`.
Para la publicación independiente acordada se configura `applicationId =
"pe.sitraluz.app"` en `app/android/app/build.gradle.kts`.
El nombre visible continúa siendo SITRA-Luz.

Se conservan `namespace = "ap.sitra.luz.clinica"`, el paquete de MainActivity
y el identificador del canal interno de galería. Son identificadores internos
y no necesitan coincidir con el applicationId de distribución. El manifiesto
se resuelve durante la compilación; el sonido usa el packageName de ejecución.

## Firebase y datos

El JSON aportado por el usuario registra ambas aplicaciones Android en el mismo
proyecto Firebase `sitra-luz`, incluida `pe.sitraluz.app`. Se copia a
`app/android/app/google-services.json`, ignorado por Git. No se publican valores
de claves ni se cambian los secretos del servidor. Supabase, usuarios y datos
permanecen en la misma configuración.

## Firma y distribución

La nueva publicación usa la primera clave de subida generada localmente para
esta entrega, guardada fuera del repositorio en la carpeta privada de firma.
No es la firma del AAB anterior del compañero. Este cambio crea otra aplicación:
no actualiza instalaciones ni la ficha anterior de Google Play.

Quien publique debe comprobar acceso a producción, disponibilidad del nuevo
identificador y requisitos de revisión. La publicación antes del 3 de diciembre
depende de Google Play y no se garantiza por generar el AAB.

## Materiales

Las carpetas Español y English del paquete de entrega deben usar
`pe.sitraluz.app` en sus políticas y documentos, y contener el mismo AAB firmado.
La interfaz real de la app sigue en español. Las capturas las prepara el usuario.

Con autorización explícita del usuario se publicó la política en GitHub Pages,
en un repositorio público independiente de la cuenta Wsalas651:

- Política en español: https://wsalas651.github.io/sitra-luz-privacy-policy/
- Seguridad y datos: https://wsalas651.github.io/sitra-luz-privacy-policy/seguridad/
- Solicitudes de eliminación: https://wsalas651.github.io/sitra-luz-privacy-policy/eliminacion/
- Política en inglés: https://wsalas651.github.io/sitra-luz-privacy-policy/en/
- Repositorio del sitio: https://github.com/Wsalas651/sitra-luz-privacy-policy

Se publican solo las políticas y un icono; no contiene archivos de firma,
credenciales, datos clínicos ni código móvil. Pages usa main y la raíz.
La publicación del sitio no recompila el AAB ni incorpora un enlace en Flutter.
Pendiente antes del envío: proporcionar acceso a la política dentro de la app y
completar las declaraciones de Play Console. La categoría informativa es Medicina.

## Validación

`flutter analyze --no-pub`: sin observaciones el 27/11/2026. El manifiesto de
release generado contiene `package="pe.sitraluz.app"` y conserva la actividad
interna `ap.sitra.luz.clinica.MainActivity`.

`flutter build appbundle --release --no-pub`: compilación finalizada correctamente.
Los recursos generados de Google Services corresponden a la app Firebase
registrada con `pe.sitraluz.app`. No se han ejecutado pruebas funcionales ni se
ha subido esta compilación a Play Console.

La compilación no sustituye comprobar recepción FCM, login y flujos funcionales
en la aplicación instalada con la nueva identidad.

Referencia oficial sobre independencia de applicationId y namespace:
https://developer.android.com/build/configure-app-module
