"""Verifica límites del humo y fallos HTTP sin depender de un servidor real."""

import base64
import io
import json
from unittest import TestCase
from unittest.mock import patch
import urllib.error

from smoke_supabase import comprobar, validar_configuracion


class SmokeSupabaseTest(TestCase):
    def test_rechaza_destinos_inseguros(self):
        for url in ('http://demo.supabase.co', 'https://otro.example',
                    'https://demo.supabase.co/auth/v1',
                    'https://demo.supabase.co?destino=otro'):
            with self.subTest(url=url), self.assertRaises(ValueError):
                validar_configuracion(url, 'sb_publishable_solo_para_prueba')

    def test_rechaza_clave_privilegiada(self):
        payload = base64.urlsafe_b64encode(json.dumps({'role': 'service_role'}).encode()).decode()
        with self.assertRaises(ValueError):
            validar_configuracion('https://demo.supabase.co', f'cabecera.{payload}.firma')

    def test_consulta_salud_y_catalogo_sin_filas_ni_mutaciones(self):
        solicitudes = []

        def abrir(peticion, timeout):
            solicitudes.append((peticion.get_method(), peticion.full_url, timeout))
            respuesta = io.BytesIO(b'{"version":"prueba"}' if '/auth/' in peticion.full_url else b'[]')
            respuesta.status = 200
            return respuesta

        with patch('sys.stdout', new_callable=io.StringIO):
            self.assertEqual(comprobar('https://demo.supabase.co', 'publica', abrir), 0)
        self.assertEqual(solicitudes, [
            ('GET', 'https://demo.supabase.co/auth/v1/health', 15),
            ('GET', 'https://demo.supabase.co/rest/v1/areas?select=id&limit=0', 15),
        ])

    def test_error_http_falla_sin_exponer_el_cuerpo(self):
        def abrir(peticion, timeout):
            raise urllib.error.HTTPError(peticion.full_url, 401, 'dato privado', {}, None)

        with patch('sys.stdout', new_callable=io.StringIO) as salida:
            self.assertEqual(comprobar('https://demo.supabase.co', 'publica', abrir), 1)
        self.assertIn('HTTP 401', salida.getvalue())
        self.assertNotIn('dato privado', salida.getvalue())

    def test_permiso_anon_restringido_demuestra_disponibilidad_sin_aceptar_clave_invalida(self):
        def abrir(peticion, timeout):
            if '/auth/' in peticion.full_url:
                respuesta = io.BytesIO(b'{"version":"prueba"}')
                respuesta.status = 200
                return respuesta
            raise urllib.error.HTTPError(peticion.full_url, 401, '', {},
                                         io.BytesIO(b'{"code":"42501"}'))

        with patch('sys.stdout', new_callable=io.StringIO) as salida:
            self.assertEqual(comprobar('https://demo.supabase.co', 'publica', abrir), 0)
        self.assertIn('catálogo protegido', salida.getvalue())
