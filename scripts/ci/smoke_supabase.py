"""Comprueba salud y una consulta LIMIT 0 al catálogo, sin recuperar registros."""

import base64
import json
import os
from pathlib import Path
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


class SinRedireccion(urllib.request.HTTPRedirectHandler):
    """Impide reenviar la clave pública a un destino redirigido."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def configuracion():
    """Lee variables opcionales o las constantes públicas usadas por Flutter."""
    ruta = Path(__file__).resolve().parents[2] / 'app/lib/core/config/supabase_config.dart'
    fuente = ruta.read_text(encoding='utf-8')

    def constante(nombre):
        coincidencia = re.search(rf"\b{nombre}\s*=\s*'([^']+)'", fuente)
        if not coincidencia:
            raise ValueError(f'Falta la configuración pública {nombre}.')
        return coincidencia.group(1)

    url = os.environ.get('SUPABASE_URL') or constante('supabaseUrl')
    clave = os.environ.get('SUPABASE_PUBLIC_KEY') or constante('supabaseAnonKey')
    validar_configuracion(url, clave)
    return url.rstrip('/'), clave


def validar_configuracion(url, clave):
    """Solo permite HTTPS de Supabase y claves públicas; rechaza service_role."""
    destino = urllib.parse.urlsplit(url)
    if (destino.scheme != 'https' or destino.username or destino.password
            or destino.port not in (None, 443) or destino.query or destino.fragment
            or destino.path not in ('', '/')
            or not re.fullmatch(r'[a-z0-9-]+\.supabase\.co', destino.hostname or '')):
        raise ValueError('Se requiere la URL HTTPS base de un proyecto Supabase.')
    if clave.startswith('sb_publishable_') and len(clave) > 20:
        return
    try:
        payload = clave.split('.')[1]
        datos = json.loads(base64.urlsafe_b64decode(payload + '=' * (-len(payload) % 4)))
        if len(clave.split('.')) == 3 and isinstance(datos, dict) and datos.get('role') == 'anon':
            return
    except (IndexError, ValueError, UnicodeError):
        pass
    raise ValueError('Se requiere una clave pública anon o publishable.')


def comprobar(url, clave, abrir=None):
    """Valida Auth y Data API; imprime solo servicio, estado HTTP y duración."""
    abrir = abrir or urllib.request.build_opener(SinRedireccion()).open
    fallos = 0
    for nombre, ruta, tipo in (
        ('Supabase Auth', '/auth/v1/health', 'salud'),
        ('Supabase Data API', '/rest/v1/areas?select=id&limit=0', 'catalogo'),
    ):
        inicio = time.monotonic()
        cabeceras = {'apikey': clave, 'User-Agent': 'SITRA-Luz-smoke/1.0'}
        # Las claves anon heredadas también son JWT para PostgREST; no son una sesión.
        if not clave.startswith('sb_publishable_'):
            cabeceras['Authorization'] = f'Bearer {clave}'
        peticion = urllib.request.Request(url + ruta, method='GET', headers=cabeceras)
        try:
            with abrir(peticion, timeout=15) as respuesta:
                if respuesta.status != 200:
                    raise ValueError('Estado HTTP inesperado')
                contenido = json.loads(respuesta.read(4096))
                if tipo == 'salud' and (not isinstance(contenido, dict) or not contenido.get('version')):
                    raise ValueError('Respuesta de salud inválida')
                if tipo == 'catalogo' and contenido != []:
                    raise ValueError('La consulta LIMIT 0 debe devolver cero filas')
            print(f'OK | {nombre} | HTTP 200 | {time.monotonic() - inicio:.2f}s')
        except urllib.error.HTTPError as error:
            # 42501 prueba que PostgREST llegó a PostgreSQL y aplicó sus permisos.
            # No aceptar un 401 genérico: también puede significar clave inválida.
            if tipo == 'catalogo' and error.code in (401, 403):
                try:
                    contenido = json.loads(error.read(4096))
                    if isinstance(contenido, dict) and contenido.get('code') == '42501':
                        print(f'OK | {nombre} | disponible; catálogo protegido para anon (42501)')
                        continue
                except (ValueError, OSError):
                    pass
            fallos += 1
            print(f'ERROR | {nombre} | HTTP {error.code}')
        except (OSError, ValueError, urllib.error.URLError) as error:
            fallos += 1
            # Nunca imprimir cuerpos HTTP, credenciales ni URLs de error.
            print(f'ERROR | {nombre} | {type(error).__name__}')
    return 1 if fallos else 0


def main():
    try:
        return comprobar(*configuracion())
    except ValueError as error:
        print(f'ERROR de configuración: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
