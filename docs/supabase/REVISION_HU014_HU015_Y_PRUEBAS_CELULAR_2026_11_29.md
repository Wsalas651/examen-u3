# HU-014 y HU-015 — revisión y pruebas de celular, 29/11/2026

> Informe histórico. Los defectos de código aquí descritos ya fueron corregidos;
> consultar el [cierre vigente](CIERRE_CORRECCIONES_HU014_HU015_2026_11_29.md).

## Alcance confirmado por el usuario

OCR con Flash: leer varias caras de la caja, extraer los campos necesarios y
estandarizar nombre, presentación/cantidad y laboratorio. Se mantiene el prompt
y su alcance; no se añaden campos de evidencia, nuevas pantallas ni razonamientos.
La concentración correcta del ejemplo es **8MG/2ML**, nunca 8M/2ML.
Se corrigió ese ejemplo en el prompt. La cantidad por presentación leída del
empaque y la cantidad de unidades que ingresan al Almacén son conceptos distintos;
la segunda la indica el usuario al registrar el ingreso.

## Actualización posterior con fotos reales

La segunda clave logró extracción con 2.5 Flash para Kalium y Epinefrina.
La primera devolvió 404/503. En Epinefrina hubo un error de año de vencimiento;
consultar [campos de la vista y resultado de las fotos](RESULTADO_HU014_FOTOS_REALES_2026_11_29.md).
Los resultados de abajo describen la comprobación inicial, anterior a esa prueba.

## Claves facilitadas: resultado inicial

Se identifican únicamente por su posición en el mensaje del usuario, del 1 al 6.
No se guardaron sus valores en el repositorio, archivos de pruebas ni reportes;
se utilizaron en memoria en peticiones HTTPS al proveedor con x-goog-api-key.
No se cambiaron las claves activas del sistema ni se probaron modelos Pro.

| Claves | Consulta de modelos | Generación OCR con gemini-3.8-flash |
| --- | --- | --- |
| 1, 3, 4, 5 y 6 | HTTP 200 | HTTP 503 UNAVAILABLE |
| 2 | HTTP 200 | Tiempo de espera agotado |

Las seis fueron aceptadas para listar modelos. **Ninguna queda certificada como
funcional para OCR en esta comprobación**, porque no se obtuvo una extracción
exitosa. Tampoco hay evidencia para calificarlas como inválidas: no devolvieron
401/403. No se detectó agotamiento de cuota 429 en estas solicitudes reales.

Primero se probó generación mínima con gemini-2.5-flash-lite: devolvió 404 para
las seis, aunque aparecía en el listado. Después gemini-flash-latest devolvió
503/tiempo de espera. La prueba final usó gemini-3.8-flash y una etiqueta PNG
sintética con lote TEST291126 y vencimiento 31/12/2030; no se envió información
clínica ni fotos personales. Los errores no demuestran una caída global de Google
ni permiten recomendar una de las seis como operativa para fotografía.
No se alteró el modelo de la aplicación como parte de esta revisión.

## Prompt actual: qué se comprobó

El servicio envía de 1 a 4 fotos en la misma solicitud, descritas como caras del
mismo empaque. Pide GTIN, RS, nombre, principio activo, presentación, laboratorio,
cantidad por presentación, lote y fechas, además de los campos que ya existían.
El JSON se procesa en MedicamentoExtraccionIA; el nombre se estandariza también
en Dart y el laboratorio se compara con el catálogo.

Se conserva esta estructura por instrucción del usuario. Leer RS del empaque no
consulta ni acredita su vigencia en DIGEMID. Para GTIN/GS1 existe lectura local
independiente de Gemini. Ver un campo completado desde catálogo o código no
acredita que la extracción fotográfica haya funcionado.

## Pruebas por consola realizadas

**Servidor real**, con perfiles temporales bajo authenticated y operaciones
revertidas, sin modificar datos, stock o credenciales reales:

- RPC de ingreso guarda los campos corregidos del producto y el lote.
- Stock inicial 37 solo en ALMACEN; no se asigna a Farmacia.
- Ingreso auditado con su usuario.
- Reintento con la misma operación devuelve el mismo lote.
- Otro ingreso del mismo lote se rechaza.
- Una misma clave de operación con contenido diferente se rechaza.
- Cantidad inválida no deja un medicamento a medio crear.
- Clave sintética cifrada en Vault, metadatos sin secreto.
- Solo Administrador puede listar/gestionar las claves; Almacén puede consultar
  disponibilidad del servicio; Farmacia, Enfermería y Jefatura no pueden hacerlo.
- Los clientes autenticados no pueden obtener la credencial del servidor.

**Código real mediante Flutter test**, sin red, seis comprobaciones completadas:

- GS1 obtiene GTIN/EAN equivalente, lote y vencimiento sin IA.
- Se interpreta JSON válido y se rechaza texto que no es JSON.
- Respuestas simuladas de credencial inválida/cuota se propagan.
- Tres diagnósticos reproducen observaciones pendientes (no son aprobaciones
  funcionales de esas conductas): valores predeterminados, fecha inválida y
  actualización parcial del flujo de medicamento existente.

## Observaciones pendientes del código, sin pedir más campos

1. Si la IA omite presentación/cantidad/confianza, la normalización puede poner
   Tableta, 1 y ALTA; puede formar un nombre X 1 sin que esa cantidad estuviera
   visible. Debe distinguirse un valor predeterminado de un dato reconocido.
2. 2030-02-31 se convierte en 2030-03-03 en el parser de extracción. El formulario
   valida su fecha final, pero ya no puede saber que el OCR dio una fecha imposible.
3. Para un medicamento existente, AlmacenViewModel actualiza sus metadatos y
   después registra el lote mediante otra llamada. Si esta falla, la primera
   actualización no se revierte. La RPC de lote sí es atómica; el flujo completo
   de esa rama todavía no lo es. Diagnóstico reproducido con repositorio simulado.
4. Un error 429 al descubrir modelos se titula «Clave API rechazada por Google»,
   aunque el mensaje interior indica cuota. No confundir cuota con clave inválida.
5. La ruta del datasource también sincroniza categoría por separado y captura
   errores; debe revisarse con la atomicidad completa antes de cerrar P015-2.

No se corrigieron estas observaciones ni se amplió el prompt en esta revisión;
la única corrección de código fue el ejemplo 8MG. HU-014/HU-015 siguen abiertas.

## Lo que debe probar el usuario en el celular

**Rol principal: Almacén.** Administrador solo configura/activa la clave en Claves
de IA. No se necesita escribirla dentro del módulo Almacén.

1. Escanear el código de una caja y comparar GTIN, lote y vencimiento cuando el
   código los incluya. Un EAN simple puede traer solo la identidad del producto.
2. Fotografiar la misma caja en 3 o 4 caras: frontal y concentración;
   composición/presentación y laboratorio; lote y vencimiento; RS y código de
   barras (pueden coincidir varias zonas en una foto). Comprobar esos campos con
   la caja física y que 8MG no termine como 8M.
3. Comprobar cantidad por caja: por ejemplo X 10 frente a X 100. La cantidad del
   ingreso se escribe manualmente; no confundirla con concentración o volumen.
4. Tapar o dejar ilegible un dato y cancelar una captura. Revisar que no se dé por
   reconocido un dato ausente y que las otras fotos/borrador se conserven.
5. Activar modo avión durante el flujo y reintentar: aviso comprensible, sin
   guardado automático ni pérdida del borrador mientras la pantalla sigue abierta.
6. Con producto/lote de prueba, corregir campos, revisar la confirmación, guardar
   y volver a consultar. Stock solo en Almacén; mismo lote no debe duplicarse.
   La corrección de un producto ya existente tiene la observación de atomicidad
   anterior: evitar usar registros reales para comprobar ese fallo.
7. Probar desde Almacén en el celular sin ver la clave. Con Farmacia/Enfermería/
   Jefatura, comprobar que no se permita configurar ni ejecutar reconocimiento.

Falta una extracción fotográfica exitosa real y estas comprobaciones del celular
para acreditar P014-1/P014-2 y las partes móviles de P015. El éxito del servidor
no sustituye la lectura de una caja ni cierra el riesgo de actualización parcial.

## Evidencia externa y fuentes

Scripts/resultados fuera del proyecto, en
C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/: p015_servidor_aislado.sql,
p015_servidor_resultado.json, p014_015_revision_codigo_test.dart y su resultado,
p014_claves_resultado.json, p014_claves_generacion_resultado.json y
p014_claves_vision_resultado.json. Estos archivos no contienen las claves reales.

- [Autenticación Gemini](https://aistudio.google.com/docs/api-key): envío de clave
  en cabecera y tipos de credenciales; el resultado observado procede de las
  peticiones ejecutadas, no de inferencias por el prefijo de la clave.
- [Imágenes múltiples](https://aistudio.google.com/docs/image-understanding):
  permite combinar imágenes para analizar sus datos visibles.
- [GS1 Application Identifiers](https://ref.gs1.org/ai/): 01 identifica GTIN,
  10 identifica lote y 17 vencimiento. No todos los códigos son GS1 compuestos.
