-- ============================================================================
-- SITRA-Luz • Sistema de Trazabilidad — Clínica La Luz (Sede Tacna)
-- Script de Creación y Configuración Completa de Base de Datos en Supabase (PostgreSQL)
-- Esquema consultado en Supabase: 13 de octubre de 2026.
-- Actualización local HU-012: 15 de octubre de 2026; migración remota pendiente.
-- Actualización local Kits por área: 26 de octubre de 2026. Incluida al final.
-- Temas por área y mensajes independientes: migración de temas incluida al final.
-- ============================================================================
-- Instrucciones:
-- 1. Ingresa a tu proyecto en https://supabase.com
-- 2. Ve a la sección "SQL Editor" en el menú lateral izquierdo.
-- 3. Solo para una base nueva: pega este contenido y presiona "Run".
-- 4. Este setup incluye el detalle por lote y la función transaccional de pedidos.
--    Incluye HU-002 y HU-012 (áreas, seguros/convenios y cobertura).
--    Para reconstruir una base nueva, no necesitas ejecutar otra migración después.
-- Para una base existente, usa la migración; no vuelvas a ejecutar semillas,
-- usuarios ni CREATE POLICY de este archivo.
-- ============================================================================

-- 1. EXTENSIONES
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 2. TABLA DE PERFILES DE USUARIO (Vinculada a auth.users)
-- Cada usuario creado en el módulo Authentication de Supabase tendrá su perfil aquí.
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT NOT NULL UNIQUE,
    nombre TEXT NOT NULL,
    rol TEXT NOT NULL DEFAULT 'ENFERMERIA' CHECK (rol IN (
        'ADMINISTRADOR',
        'JEFATURA_FARMACIA',
        'FARMACIA',
        'ALMACEN',
        'ENFERMERIA'
    )),
    areas_asignadas TEXT[] DEFAULT '{}',
    fcm_token TEXT, -- Almacena el token de Firebase Cloud Messaging para Push Notifications
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- 3. TABLA DE ÁREAS / SERVICIOS CLÍNICOS
CREATE TABLE IF NOT EXISTS public.areas (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    codigo TEXT UNIQUE NOT NULL, -- 'FARMACIA', 'ALMACEN', 'SOP', 'EMERGENCIA', 'HOSPITALIZACION', 'COCHE_PAROS'
    nombre TEXT NOT NULL,
    descripcion TEXT,
    stock_minimo_alerta INT NOT NULL DEFAULT 5,
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- 4. TABLA DE MÉDICOS (Para auditoría de fichas de dispensación)
CREATE TABLE IF NOT EXISTS public.doctores (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    nombre TEXT NOT NULL,
    colegiatura TEXT, -- Ej: CMP-45892
    especialidad TEXT,
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- 5. TABLA MAESTRA DE MEDICAMENTOS (Catálogo con GTIN/GS1)
CREATE TABLE IF NOT EXISTS public.medicamentos (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    gtin TEXT UNIQUE, -- Código de barras / GS1 Datamatrix escaneado por ML Kit
    nombre_comercial TEXT NOT NULL,
    principio_activo TEXT NOT NULL,
    presentacion TEXT NOT NULL, -- 'Cápsula', 'Ampolla', 'Frasco Jarabe', 'Comprimido'
    laboratorio TEXT, -- Fabricante del medicamento; también puede registrarse por lote
    cod_art TEXT, -- Código de artículo interno
    registro_sanitario TEXT, -- Ej: 'RS-12345'
    unidad_presentacion TEXT NOT NULL DEFAULT 'unidades',
    cantidad_por_presentacion INT NOT NULL DEFAULT 1,
    requiere_cadena_frio BOOLEAN NOT NULL DEFAULT false,
    temperatura_min NUMERIC(4, 1) DEFAULT 2.0,
    temperatura_max NUMERIC(4, 1) DEFAULT 8.0,
    imagen_url TEXT,
    precio_kairos NUMERIC(10, 2), -- Precio referencial
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_medicamentos_gtin ON public.medicamentos(gtin);
CREATE INDEX IF NOT EXISTS idx_medicamentos_nombre ON public.medicamentos(nombre_comercial);

-- 6. TABLA DE LOTES (Principio FEFO: First Expired, First Out)
CREATE TABLE IF NOT EXISTS public.lotes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    medicamento_id UUID NOT NULL REFERENCES public.medicamentos(id) ON DELETE CASCADE,
    numero_lote TEXT NOT NULL,
    fecha_fabricacion DATE,
    fecha_vencimiento DATE NOT NULL,
    laboratorio TEXT,
    proveedor TEXT,
    precio_compra NUMERIC(10, 2),
    precio_venta NUMERIC(10, 2),
    num_boleta TEXT,
    justificacion TEXT CHECK (justificacion IN ('Compra', 'Donacion')),
    temperatura_recepcion NUMERIC(4, 1),
    observaciones TEXT,
    activo BOOLEAN NOT NULL DEFAULT true,
    fecha_ingreso TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    CONSTRAINT uq_medicamento_lote UNIQUE (medicamento_id, numero_lote)
);

CREATE INDEX IF NOT EXISTS idx_lotes_vencimiento ON public.lotes(fecha_vencimiento ASC);

-- 7. TABLA DE INVENTARIO Y STOCK POR ÁREA
CREATE TABLE IF NOT EXISTS public.inventario_stock (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id UUID NOT NULL REFERENCES public.lotes(id) ON DELETE CASCADE,
    area_codigo TEXT NOT NULL REFERENCES public.areas(codigo) ON UPDATE CASCADE,
    cantidad INT NOT NULL DEFAULT 0 CHECK (cantidad >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    CONSTRAINT uq_lote_area UNIQUE (lote_id, area_codigo)
);

-- 8. TABLA DE PEDIDOS DE ABASTECIMIENTO (Flujo inter-áreas: Farmacia ↔ Almacén)
-- Registra cada solicitud de reposición de stock entre áreas clínicas.
-- Flujo: PENDIENTE → EN_PREPARACION → LISTO → COMPLETADO (CANCELADO si está pendiente; RECHAZADO antes del despacho)
CREATE TABLE IF NOT EXISTS public.pedidos_abastecimiento (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    codigo TEXT UNIQUE NOT NULL, -- Correlativo automático. Ej: 'PED-2026-001'

    -- ¿Quién pidió? (personal de farmacia que genera la solicitud)
    solicitante_id UUID REFERENCES public.profiles(id), -- La política de creación exige auth.uid()

    -- Áreas involucradas (FK a tabla maestra de áreas para escalabilidad)
    area_origen TEXT NOT NULL DEFAULT 'FARMACIA' REFERENCES public.areas(codigo) ON UPDATE CASCADE,
    area_destino TEXT NOT NULL DEFAULT 'ALMACEN'  REFERENCES public.areas(codigo) ON UPDATE CASCADE,

    -- ¿Quién despachó en almacén? (responsable que toma y prepara el pedido)
    responsable_almacen_id UUID REFERENCES public.profiles(id),

    -- ¿Quién recibió en farmacia? (responsable asignado para recojo o que confirma recepción)
    responsable_farmacia_id UUID REFERENCES public.profiles(id),

    -- Contexto operativo del pedido (lo llena farmacia al solicitar)
    turno TEXT NOT NULL DEFAULT 'DIA' CHECK (turno IN ('DIA', 'TARDE', 'NOCHE')),
    justificacion TEXT NOT NULL DEFAULT 'RELLENAR_STOCK' CHECK (justificacion IN ('STOCK_CERO', 'RELLENAR_STOCK')),

    -- Modalidad de entrega (lo decide ALMACÉN al confirmar el despacho)
    -- ENTREGA = almacén lo llevará a farmacia | RECOJO = farmacia debe ir a buscarlo
    modalidad_entrega TEXT CHECK (modalidad_entrega IN ('ENTREGA', 'RECOJO')),

    -- Estado del flujo con etapas claras:
    -- PENDIENTE: Farmacia envió la solicitud, almacén aún no la ve/toma
    -- EN_PREPARACION: Almacén tomó el pedido y está alistando los ítems
    -- LISTO: Almacén terminó de alistar, eligió modalidad, esperando entrega/recojo
    -- COMPLETADO: Ambas partes confirmaron la entrega y recepción física
    -- CANCELADO: Farmacia canceló la solicitud antes de que almacén la atienda
    -- RECHAZADO: Almacén denegó la solicitud por stock cero u otro motivo
    estado TEXT NOT NULL DEFAULT 'PENDIENTE' CHECK (estado IN (
        'PENDIENTE', 'EN_PREPARACION', 'LISTO', 'COMPLETADO', 'CANCELADO', 'RECHAZADO'
    )),

    -- Almacén confirma al despachar; únicamente Farmacia confirma la recepción física
    confirmado_almacen BOOLEAN NOT NULL DEFAULT false,  -- Almacén marcó "Entregado/Realizado"
    confirmado_farmacia BOOLEAN NOT NULL DEFAULT false,  -- Farmacia marcó "Recibido/Realizado"

    notas TEXT,                -- Observaciones de farmacia al solicitar
    notas_almacen TEXT,        -- Observaciones de almacén al despachar
    motivo_cancelacion TEXT,   -- Solo si estado = CANCELADO (cancelado por Farmacia)
    motivo_rechazo TEXT,       -- Solo si estado = RECHAZADO (rechazado por Almacén)
    cancelado_por UUID REFERENCES public.profiles(id),
    rechazado_por UUID REFERENCES public.profiles(id),
    fecha_rechazo TIMESTAMPTZ,
    observacion_recepcion TEXT, -- Motivo del contra-asiento en recepción

    -- Timestamps del ciclo de vida (cada transición de estado queda registrada)
    fecha_solicitud TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    fecha_toma TIMESTAMPTZ,        -- Cuándo almacén presionó "Tomar Pedido"
    fecha_despacho TIMESTAMPTZ,
    fecha_recepcion TIMESTAMPTZ,   -- Campo existente conservado; la RPC usa fecha_confirmacion_farmacia
    fecha_listo TIMESTAMPTZ,       -- Cuándo almacén presionó "Listo"
    fecha_confirmacion_almacen TIMESTAMPTZ,   -- Cuándo almacén marcó realizado
    fecha_confirmacion_farmacia TIMESTAMPTZ,  -- Cuándo farmacia marcó recibido
    fecha_cancelacion TIMESTAMPTZ, -- Cuándo farmacia canceló el pedido
    fecha_completado TIMESTAMPTZ   -- Cuándo ambas confirmaciones se cumplieron
);

-- 8b. DETALLE DE ÍTEMS POR PEDIDO (con trazabilidad de lote al despachar)
CREATE TABLE IF NOT EXISTS public.pedidos_abastecimiento_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    pedido_id UUID NOT NULL REFERENCES public.pedidos_abastecimiento(id) ON DELETE CASCADE,
    medicamento_id UUID NOT NULL REFERENCES public.medicamentos(id),
    cantidad_solicitada INT NOT NULL CHECK (cantidad_solicitada > 0),
    cantidad_despachada INT NOT NULL DEFAULT 0 CHECK (cantidad_despachada >= 0),
    cantidad_recibida INT, -- La sección 16 instala pedido_cantidad_recibida_check
    -- La migración agrega pedido_abastecimiento_despachos para registrar todos los lotes.
    -- Lote específico del que se descuenta al despachar (FEFO: primero el que vence antes)
    lote_id UUID REFERENCES public.lotes(id)
);

-- 9. TABLA DE KITS PREARMADOS (Para Quirófano SOP, Coche de Paros, etc.)
CREATE TABLE IF NOT EXISTS public.kits (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    nombre TEXT NOT NULL,
    descripcion TEXT,
    area_destino TEXT NOT NULL, -- 'SOP', 'COCHE_PAROS', 'EMERGENCIA'
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE TABLE IF NOT EXISTS public.kit_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    kit_id UUID NOT NULL REFERENCES public.kits(id) ON DELETE CASCADE,
    medicamento_id UUID NOT NULL REFERENCES public.medicamentos(id),
    cantidad INT NOT NULL DEFAULT 1 CHECK (cantidad > 0)
);

-- 10. TABLA DE FICHAS DE DISPENSACIÓN (Áreas Críticas / Enfermería -> Farmacia)
CREATE TABLE IF NOT EXISTS public.dispensaciones (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    numero_ficha TEXT UNIQUE NOT NULL, -- Ej: 'FCH-2026-001'
    tipo TEXT NOT NULL CHECK (tipo IN ('KIT', 'INDIVIDUAL')),
    kit_id UUID REFERENCES public.kits(id),
    area_origen TEXT NOT NULL, -- Área que solicita: 'SOP', 'EMERGENCIA', etc.
    doctor_id UUID REFERENCES public.doctores(id),
    paciente_nombre TEXT NOT NULL,
    diagnostico_motivo TEXT,
    prioridad TEXT NOT NULL DEFAULT 'NORMAL' CHECK (prioridad IN ('NORMAL', 'URGENTE')),
    estado TEXT NOT NULL DEFAULT 'SOLICITADO' CHECK (estado IN (
        'SOLICITADO',
        'EN_PREPARACION',
        'LISTO_PARA_RECOJO',
        'ENTREGADO',
        'CANCELADO'
    )),
    foto_salida_url TEXT,
    solicitado_por UUID REFERENCES public.profiles(id),
    entregado_por UUID REFERENCES public.profiles(id),
    recibido_por TEXT, -- Nombre de la enfermera/técnico que recoge
    observaciones TEXT,
    fecha_creacion TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    fecha_entrega TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.dispensacion_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    dispensacion_id UUID NOT NULL REFERENCES public.dispensaciones(id) ON DELETE CASCADE,
    medicamento_id UUID NOT NULL REFERENCES public.medicamentos(id),
    cantidad_solicitada INT NOT NULL CHECK (cantidad_solicitada > 0),
    cantidad_entregada INT NOT NULL DEFAULT 0 CHECK (cantidad_entregada >= 0)
);

-- 11. TABLA DE TRAZABILIDAD Y AUDITORÍA INMUTABLE (Nivel Hospitalario)
CREATE TABLE IF NOT EXISTS public.auditoria_trazabilidad (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tipo_evento TEXT NOT NULL, -- 'INGRESO_ALMACEN', 'TRANSFERENCIA_FARMACIA', 'DISPENSACION_AREA', 'AJUSTE_STOCK', 'CREACION_PEDIDO'
    
    -- Trazabilidad de Entidad (¿En qué documento exacto pasó esto?)
    entidad_referencia_id UUID, -- Ej: el ID de pedidos_abastecimiento, dispensaciones, etc.
    tabla_referencia TEXT,      -- Ej: 'pedidos_abastecimiento'
    
    medicamento_id UUID REFERENCES public.medicamentos(id),
    lote_id UUID REFERENCES public.lotes(id),
    usuario_id UUID REFERENCES public.profiles(id),
    
    area_origen TEXT REFERENCES public.areas(codigo) ON DELETE SET NULL,
    area_destino TEXT REFERENCES public.areas(codigo) ON DELETE SET NULL,
    
    -- Magnitud del movimiento
    cantidad INT,
    
    -- Snapshots de Estado (El Antes y el Después para comprobación matemática)
    estado_anterior JSONB,
    estado_nuevo JSONB,
    
    descripcion TEXT,
    detalles_extra JSONB DEFAULT '{}'::jsonb,
    
    fecha TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_auditoria_fecha ON public.auditoria_trazabilidad(fecha DESC);

-- ============================================================================
-- 12. TRIGGERS Y FUNCIONES AUTOMÁTICAS
-- ============================================================================

-- Trigger para crear automáticamente el perfil al registrarse un usuario en auth.users
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    -- Misma regla de HU-002 desde el inicio: el email y la metadata no asignan roles.
    -- La sección de usuarios de demostración asigna sus permisos explícitamente.
    INSERT INTO public.profiles(id, email, nombre, rol, areas_asignadas, activo)
    VALUES (NEW.id, NEW.email,
      COALESCE(NULLIF(btrim(NEW.raw_user_meta_data->>'nombre'), ''), split_part(NEW.email, '@', 1)),
      'ENFERMERIA', '{}'::TEXT[], false)
    ON CONFLICT (id) DO NOTHING;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Trigger para actualizar updated_at automáticamente
CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = timezone('utc'::text, now());
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS set_profiles_updated_at ON public.profiles;
CREATE TRIGGER set_profiles_updated_at
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- ============================================================================
-- 13. POLÍTICAS DE SEGURIDAD ROW LEVEL SECURITY (RLS)
-- ============================================================================
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.areas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.doctores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.medicamentos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventario_stock ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pedidos_abastecimiento ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pedidos_abastecimiento_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kit_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dispensaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dispensacion_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.auditoria_trazabilidad ENABLE ROW LEVEL SECURITY;

-- Las políticas definitivas y los privilegios se instalan en la sección HU-002
-- al final del setup, después de crear el detalle por lote y la función de pedidos.
-- No se crean políticas abiertas FOR ALL para usuarios autenticados.

-- ============================================================================
-- 14. DATOS INICIALES (SEED DATA PARA PRUEBAS)
-- ============================================================================

-- Áreas clínicas de la Clínica La Luz
INSERT INTO public.areas (codigo, nombre, descripcion, stock_minimo_alerta) VALUES
('ALMACEN', 'Almacén General', 'Recepción de proveedores y custodia principal', 20),
('FARMACIA', 'Farmacia Central', 'Dispensación interna a pisos y pacientes', 15),
('SOP', 'Sala de Operaciones (Quirófano)', 'Procedimientos quirúrgicos programados y de urgencia', 5),
('EMERGENCIA', 'Servicio de Emergencias', 'Atención crítica continua 24 horas', 10),
('HOSPITALIZACION', 'Pabellón de Hospitalización', 'Habitaciones y camas de reposo clínico', 8),
('COCHE_PAROS', 'Coche de Paros / Reanimación', 'Medicamentos de soporte vital y emergencia extrema', 3)
ON CONFLICT (codigo) DO NOTHING;

-- Doctores de la clínica
INSERT INTO public.doctores (nombre, colegiatura, especialidad) VALUES
('Dr. Roberto Chávez Morales', 'CMP-34120', 'Cirugía General'),
('Dra. Vanessa Ortiz Paredes', 'CMP-42901', 'Anestesiología'),
('Dr. Marco Antonio Vega', 'CMP-28754', 'Traumatología y Ortopedia'),
('Dra. Sofía Benavides Ríos', 'CMP-51209', 'Medicina de Emergencia')
ON CONFLICT DO NOTHING;

-- Medicamentos maestros
INSERT INTO public.medicamentos (gtin, cod_art, nombre_comercial, principio_activo, presentacion, registro_sanitario, unidad_presentacion, cantidad_por_presentacion, requiere_cadena_frio, precio_kairos) VALUES
('7750215001234', 'ART-001', 'Amoxicilina 500mg', 'Amoxicilina', 'Cápsula', 'RS-EE-04812', 'cápsulas', 100, false, 25.50),
('7750215005678', 'ART-002', 'Paracetamol 1g Inyectable', 'Paracetamol', 'Ampolla', 'RS-EN-01294', 'ampollas', 1, false, 5.00),
('7750215009012', 'ART-003', 'Fentanilo 0.5mg/10ml', 'Citrato de Fentanilo', 'Ampolla', 'RS-EE-09312', 'ampollas', 5, false, 80.00),
('7750215003456', 'ART-004', 'Insulina NPH Humana 100 UI/ml', 'Insulina Humana', 'Frasco', 'RS-BE-01582', 'frascos', 1, true, 45.00),
('7750215007890', 'ART-005', 'Adrenalina 1mg/ml', 'Epinefrina', 'Ampolla', 'RS-EN-03481', 'ampollas', 10, false, 15.00),
('7750215006543', 'ART-006', 'Ceftriaxona 1g', 'Ceftriaxona Sódica', 'Frasco Ampolla', 'RS-EE-07821', 'viales', 1, false, 12.00)
ON CONFLICT (gtin) DO NOTHING;

-- Lotes iniciales para demostración (con fechas de vencimiento para alertas FEFO)
DO $$
DECLARE
    med_amox UUID;
    med_parac UUID;
    med_fenta UUID;
    med_insu UUID;
    med_adren UUID;
    lote_amox_id UUID;
    lote_parac_id UUID;
    lote_fenta_id UUID;
    lote_insu_id UUID;
BEGIN
    SELECT id INTO med_amox FROM public.medicamentos WHERE gtin = '7750215001234' LIMIT 1;
    SELECT id INTO med_parac FROM public.medicamentos WHERE gtin = '7750215005678' LIMIT 1;
    SELECT id INTO med_fenta FROM public.medicamentos WHERE gtin = '7750215009012' LIMIT 1;
    SELECT id INTO med_insu FROM public.medicamentos WHERE gtin = '7750215003456' LIMIT 1;

    IF med_amox IS NOT NULL THEN
        INSERT INTO public.lotes (medicamento_id, numero_lote, fecha_vencimiento, proveedor, precio_compra, precio_venta, num_boleta, justificacion)
        VALUES (med_amox, 'L2026-A15', CURRENT_DATE + INTERVAL '180 days', 'Distribuidora Médica Sur', 18.00, 22.00, 'BOL-001', 'Compra')
        ON CONFLICT (medicamento_id, numero_lote) DO NOTHING
        RETURNING id INTO lote_amox_id;

        IF lote_amox_id IS NOT NULL THEN
            INSERT INTO public.inventario_stock (lote_id, area_codigo, cantidad)
            VALUES (lote_amox_id, 'ALMACEN', 120), (lote_amox_id, 'FARMACIA', 40)
            ON CONFLICT (lote_id, area_codigo) DO UPDATE SET cantidad = EXCLUDED.cantidad;
        END IF;
    END IF;

    IF med_parac IS NOT NULL THEN
        -- Lote próximo a vencer (alerta preventiva en semáforo)
        INSERT INTO public.lotes (medicamento_id, numero_lote, fecha_vencimiento, proveedor, justificacion)
        VALUES (med_parac, 'L2025-P02', CURRENT_DATE + INTERVAL '20 days', 'Laboratorios Roche / Perú', 'Donacion')
        ON CONFLICT (medicamento_id, numero_lote) DO NOTHING
        RETURNING id INTO lote_parac_id;

        IF lote_parac_id IS NOT NULL THEN
            INSERT INTO public.inventario_stock (lote_id, area_codigo, cantidad)
            VALUES (lote_parac_id, 'FARMACIA', 25)
            ON CONFLICT (lote_id, area_codigo) DO UPDATE SET cantidad = EXCLUDED.cantidad;
        END IF;
    END IF;

    IF med_insu IS NOT NULL THEN
        INSERT INTO public.lotes (medicamento_id, numero_lote, fecha_vencimiento, proveedor, precio_compra, precio_venta, num_boleta, justificacion)
        VALUES (med_insu, 'L2027-INS8', CURRENT_DATE + INTERVAL '300 days', 'Novo Nordisk', 35.00, 42.00, 'FAC-002', 'Compra')
        ON CONFLICT (medicamento_id, numero_lote) DO NOTHING
        RETURNING id INTO lote_insu_id;

        IF lote_insu_id IS NOT NULL THEN
            INSERT INTO public.inventario_stock (lote_id, area_codigo, cantidad)
            VALUES (lote_insu_id, 'ALMACEN', 30), (lote_insu_id, 'FARMACIA', 10)
            ON CONFLICT (lote_id, area_codigo) DO UPDATE SET cantidad = EXCLUDED.cantidad;
        END IF;
    END IF;
END $$;

-- Kits prearmados de demostración
INSERT INTO public.kits (nombre, descripcion, area_destino) VALUES
('Kit Cirugía General Estándar', 'Insumos y anestésicos para intervenciones de quirófano general', 'SOP'),
('Kit Reanimación Cardiopulmonar (RCP)', 'Medicamentos de primera línea para parada cardiorrespiratoria', 'COCHE_PAROS'),
('Kit Sutura y Urgencias Menores', 'Anestésicos locales y antibióticos profilácticos', 'EMERGENCIA')
ON CONFLICT DO NOTHING;

-- ============================================================================
-- 15. USUARIOS OFICIALES DEL SISTEMA (5 ROLES CLÍNICOS)
-- ============================================================================
DO $$
DECLARE
    uid_admin UUID := COALESCE((SELECT id FROM auth.users WHERE lower(email) = 'admin@sitraluz.pe' LIMIT 1), 'a0000000-0000-0000-0000-000000000001');
    uid_jefe UUID := COALESCE((SELECT id FROM auth.users WHERE lower(email) = 'jefatura@sitraluz.pe' LIMIT 1), 'a0000000-0000-0000-0000-000000000002');
    uid_farma UUID := COALESCE((SELECT id FROM auth.users WHERE lower(email) = 'farmacia@sitraluz.pe' LIMIT 1), 'a0000000-0000-0000-0000-000000000003');
    uid_almacen UUID := COALESCE((SELECT id FROM auth.users WHERE lower(email) = 'almacen@sitraluz.pe' LIMIT 1), 'a0000000-0000-0000-0000-000000000004');
    uid_enferm UUID := COALESCE((SELECT id FROM auth.users WHERE lower(email) = 'enfermeria@sitraluz.pe' LIMIT 1), 'a0000000-0000-0000-0000-000000000005');
BEGIN
    -- 1. Administrador (admin123)
    INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, role, aud)
    VALUES (uid_admin, '00000000-0000-0000-0000-000000000000', 'admin@sitraluz.pe', crypt('admin123', gen_salt('bf')), now(), '', '', '', '', '{"provider":"email","providers":["email"]}', '{"nombre":"Ing. Carlos Mendoza","rol":"ADMINISTRADOR","areas":"Sistemas,Auditoría"}', now(), now(), 'authenticated', 'authenticated')
    ON CONFLICT (id) DO UPDATE SET
      encrypted_password = crypt('admin123', gen_salt('bf')),
      email_confirmed_at = COALESCE(auth.users.email_confirmed_at, now()),
      confirmation_token = COALESCE(auth.users.confirmation_token, ''),
      recovery_token = COALESCE(auth.users.recovery_token, ''),
      email_change_token_new = COALESCE(auth.users.email_change_token_new, ''),
      email_change = COALESCE(auth.users.email_change, ''),
      updated_at = now();

    -- 2. Jefatura de Farmacia (jefe123)
    INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, role, aud)
    VALUES (uid_jefe, '00000000-0000-0000-0000-000000000000', 'jefatura@sitraluz.pe', crypt('jefe123', gen_salt('bf')), now(), '', '', '', '', '{"provider":"email","providers":["email"]}', '{"nombre":"Dra. Elena Ramos","rol":"JEFATURA_FARMACIA","areas":"FARMACIA"}', now(), now(), 'authenticated', 'authenticated')
    ON CONFLICT (id) DO UPDATE SET
      encrypted_password = crypt('jefe123', gen_salt('bf')),
      email_confirmed_at = COALESCE(auth.users.email_confirmed_at, now()),
      confirmation_token = COALESCE(auth.users.confirmation_token, ''),
      recovery_token = COALESCE(auth.users.recovery_token, ''),
      email_change_token_new = COALESCE(auth.users.email_change_token_new, ''),
      email_change = COALESCE(auth.users.email_change, ''),
      updated_at = now();

    -- 3. Farmacia (farma123)
    INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, role, aud)
    VALUES (uid_farma, '00000000-0000-0000-0000-000000000000', 'farmacia@sitraluz.pe', crypt('farma123', gen_salt('bf')), now(), '', '', '', '', '{"provider":"email","providers":["email"]}', '{"nombre":"Q.F. Manuel Flores","rol":"FARMACIA","areas":"FARMACIA"}', now(), now(), 'authenticated', 'authenticated')
    ON CONFLICT (id) DO UPDATE SET
      encrypted_password = crypt('farma123', gen_salt('bf')),
      email_confirmed_at = COALESCE(auth.users.email_confirmed_at, now()),
      confirmation_token = COALESCE(auth.users.confirmation_token, ''),
      recovery_token = COALESCE(auth.users.recovery_token, ''),
      email_change_token_new = COALESCE(auth.users.email_change_token_new, ''),
      email_change = COALESCE(auth.users.email_change, ''),
      updated_at = now();

    -- 4. Almacén General (almacen123)
    INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, role, aud)
    VALUES (uid_almacen, '00000000-0000-0000-0000-000000000000', 'almacen@sitraluz.pe', crypt('almacen123', gen_salt('bf')), now(), '', '', '', '', '{"provider":"email","providers":["email"]}', '{"nombre":"Sr. Roberto Paredes","rol":"ALMACEN","areas":"ALMACEN"}', now(), now(), 'authenticated', 'authenticated')
    ON CONFLICT (id) DO UPDATE SET
      encrypted_password = crypt('almacen123', gen_salt('bf')),
      email_confirmed_at = COALESCE(auth.users.email_confirmed_at, now()),
      confirmation_token = COALESCE(auth.users.confirmation_token, ''),
      recovery_token = COALESCE(auth.users.recovery_token, ''),
      email_change_token_new = COALESCE(auth.users.email_change_token_new, ''),
      email_change = COALESCE(auth.users.email_change, ''),
      updated_at = now();

    -- 5. Enfermería / Técnico (enfermera123)
    INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, role, aud)
    VALUES (uid_enferm, '00000000-0000-0000-0000-000000000000', 'enfermeria@sitraluz.pe', crypt('enfermera123', gen_salt('bf')), now(), '', '', '', '', '{"provider":"email","providers":["email"]}', '{"nombre":"Lic. Ana Morales","rol":"ENFERMERIA","areas":"SOP,EMERGENCIA"}', now(), now(), 'authenticated', 'authenticated')
    ON CONFLICT (id) DO UPDATE SET
      encrypted_password = crypt('enfermera123', gen_salt('bf')),
      email_confirmed_at = COALESCE(auth.users.email_confirmed_at, now()),
      confirmation_token = COALESCE(auth.users.confirmation_token, ''),
      recovery_token = COALESCE(auth.users.recovery_token, ''),
      email_change_token_new = COALESCE(auth.users.email_change_token_new, ''),
      email_change = COALESCE(auth.users.email_change, ''),
      updated_at = now();

    -- Asegurar identidades en auth.identities para GoTrue
    INSERT INTO auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    SELECT u.id, u.id, u.id::text, jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true), 'email', now(), now(), now()
    FROM auth.users u
    WHERE lower(u.email) IN ('admin@sitraluz.pe', 'jefatura@sitraluz.pe', 'farmacia@sitraluz.pe', 'almacen@sitraluz.pe', 'enfermeria@sitraluz.pe')
    ON CONFLICT (provider_id, provider) DO NOTHING;
END $$;

-- Asegurar actualización de perfiles con roles específicos
UPDATE public.profiles SET rol = 'ADMINISTRADOR', nombre = 'Ing. Carlos Mendoza', areas_asignadas = ARRAY['FARMACIA', 'ALMACEN'], activo = true WHERE email ILIKE '%admin@sitraluz.pe%';
UPDATE public.profiles SET rol = 'JEFATURA_FARMACIA', nombre = 'Dra. Elena Ramos', areas_asignadas = ARRAY['FARMACIA'], activo = true WHERE email ILIKE '%jefatura@sitraluz.pe%';
UPDATE public.profiles SET rol = 'FARMACIA', nombre = 'Q.F. Manuel Flores', areas_asignadas = ARRAY['FARMACIA'], activo = true WHERE email ILIKE '%farmacia@sitraluz.pe%';
UPDATE public.profiles SET rol = 'ALMACEN', nombre = 'Sr. Roberto Paredes', areas_asignadas = ARRAY['ALMACEN'], activo = true WHERE email ILIKE '%almacen@sitraluz.pe%';
UPDATE public.profiles SET rol = 'ENFERMERIA', nombre = 'Lic. Ana Morales', areas_asignadas = ARRAY['SOP', 'EMERGENCIA'], activo = true WHERE email ILIKE '%enfermeria@sitraluz.pe%';

-- ============================================================================
-- 16. FLUJO TRANSACCIONAL DE PEDIDOS Y RECEPCIÓN
-- Se mantiene sincronizado con migracion_recepcion_pedidos_2026_10_12.sql.
-- ============================================================================
BEGIN;

ALTER TABLE public.pedidos_abastecimiento
  ADD COLUMN IF NOT EXISTS motivo_cancelacion TEXT,
  ADD COLUMN IF NOT EXISTS fecha_cancelacion TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS motivo_rechazo TEXT,
  ADD COLUMN IF NOT EXISTS fecha_rechazo TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS cancelado_por UUID REFERENCES public.profiles(id),
  ADD COLUMN IF NOT EXISTS rechazado_por UUID REFERENCES public.profiles(id),
  ADD COLUMN IF NOT EXISTS observacion_recepcion TEXT,
  ADD COLUMN IF NOT EXISTS modalidad_entrega TEXT CHECK (modalidad_entrega IN ('ENTREGA', 'RECOJO')),
  ADD COLUMN IF NOT EXISTS confirmado_almacen BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS confirmado_farmacia BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS responsable_almacen_id UUID REFERENCES public.profiles(id),
  ADD COLUMN IF NOT EXISTS responsable_farmacia_id UUID REFERENCES public.profiles(id),
  ADD COLUMN IF NOT EXISTS fecha_toma TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS fecha_listo TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS fecha_despacho TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS fecha_confirmacion_almacen TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS fecha_confirmacion_farmacia TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS fecha_completado TIMESTAMPTZ;

ALTER TABLE public.pedidos_abastecimiento
  DROP CONSTRAINT IF EXISTS pedidos_abastecimiento_estado_check;
ALTER TABLE public.pedidos_abastecimiento
  ADD CONSTRAINT pedidos_abastecimiento_estado_check CHECK (estado IN (
    'PENDIENTE', 'EN_PREPARACION', 'LISTO', 'COMPLETADO', 'CANCELADO', 'RECHAZADO'
  ));

ALTER TABLE public.pedidos_abastecimiento_items
  ADD COLUMN IF NOT EXISTS cantidad_despachada INTEGER NOT NULL DEFAULT 0 CHECK (cantidad_despachada >= 0),
  ADD COLUMN IF NOT EXISTS lote_id UUID REFERENCES public.lotes(id),
  ADD COLUMN IF NOT EXISTS cantidad_recibida INTEGER;

ALTER TABLE public.pedidos_abastecimiento_items
  DROP CONSTRAINT IF EXISTS pedido_cantidad_recibida_check;
ALTER TABLE public.pedidos_abastecimiento_items
  ADD CONSTRAINT pedido_cantidad_recibida_check CHECK (
    cantidad_recibida IS NULL OR
    (cantidad_recibida >= 0 AND cantidad_recibida <= cantidad_despachada)
  );

-- Un medicamento puede salir de varios lotes FEFO. Conserva cada despacho
-- original y su devolución sin reemplazar las cantidades emitidas.
CREATE TABLE IF NOT EXISTS public.pedido_abastecimiento_despachos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  item_id UUID NOT NULL REFERENCES public.pedidos_abastecimiento_items(id),
  lote_id UUID NOT NULL REFERENCES public.lotes(id),
  cantidad INTEGER NOT NULL CHECK (cantidad > 0),
  cantidad_devuelta INTEGER NOT NULL DEFAULT 0 CHECK (cantidad_devuelta >= 0 AND cantidad_devuelta <= cantidad),
  UNIQUE (item_id, lote_id)
);
ALTER TABLE public.pedido_abastecimiento_despachos ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Lectura de despachos autenticados" ON public.pedido_abastecimiento_despachos;
CREATE POLICY "Lectura de despachos autenticados"
  ON public.pedido_abastecimiento_despachos FOR SELECT TO authenticated USING (true);
GRANT SELECT ON public.pedido_abastecimiento_despachos TO authenticated;

-- SECURITY DEFINER con search_path fijo: solo esta función escribe el detalle
-- por lotes; exige identidad real, perfil activo, rol y transición permitida.
CREATE OR REPLACE FUNCTION public.procesar_pedido_abastecimiento(
  p_pedido_id UUID,
  p_accion TEXT,
  p_motivo TEXT DEFAULT NULL,
  p_cantidades JSONB DEFAULT '{}'::jsonb,
  p_modalidad TEXT DEFAULT NULL,
  p_notas TEXT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT;
  v_pedido public.pedidos_abastecimiento%ROWTYPE;
  v_item RECORD;
  v_stock RECORD;
  v_despacho RECORD;
  v_cantidad INTEGER;
  v_restante INTEGER;
  v_movimiento INTEGER;
  v_total INTEGER := 0;
  v_devolucion INTEGER;
  v_evento TEXT;
  v_nuevo TEXT;
BEGIN
  SELECT rol INTO v_rol FROM public.profiles WHERE id = v_usuario AND activo;
  IF v_usuario IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Inicie sesión con un usuario activo para realizar esta acción.';
  END IF;
  IF p_accion IS NULL OR p_accion NOT IN ('TOMAR', 'CANCELAR', 'RECHAZAR', 'DESPACHAR', 'RECIBIR') THEN
    RAISE EXCEPTION 'Acción de pedido no válida.';
  END IF;
  IF p_accion IN ('CANCELAR', 'RECIBIR') AND v_rol <> 'FARMACIA'
     OR p_accion IN ('TOMAR', 'RECHAZAR', 'DESPACHAR') AND v_rol <> 'ALMACEN' THEN
    RAISE EXCEPTION 'Su rol no puede realizar esta acción.';
  END IF;

  SELECT * INTO v_pedido FROM public.pedidos_abastecimiento WHERE id = p_pedido_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El pedido no existe.'; END IF;
  IF v_pedido.area_origen <> 'FARMACIA' OR v_pedido.area_destino <> 'ALMACEN' THEN
    RAISE EXCEPTION 'Esta operación solo admite pedidos de Farmacia a Almacén.';
  END IF;
  IF p_accion = 'CANCELAR' AND v_pedido.estado <> 'PENDIENTE' THEN
    RAISE EXCEPTION 'El pedido ya no está pendiente. Comuníquese físicamente con Almacén si requiere cancelarlo.';
  END IF;
  IF p_accion = 'TOMAR' AND v_pedido.estado <> 'PENDIENTE'
     OR p_accion = 'RECHAZAR' AND v_pedido.estado NOT IN ('PENDIENTE', 'EN_PREPARACION')
     OR p_accion = 'DESPACHAR' AND v_pedido.estado <> 'EN_PREPARACION'
     OR p_accion = 'RECIBIR' AND (v_pedido.estado <> 'LISTO' OR NOT COALESCE(v_pedido.confirmado_almacen, false)) THEN
    RAISE EXCEPTION 'El pedido cambió de estado. Actualice la lista antes de continuar.';
  END IF;
  IF p_accion IN ('CANCELAR', 'RECHAZAR') AND NULLIF(btrim(p_motivo), '') IS NULL THEN
    RAISE EXCEPTION 'Debe indicar un motivo.';
  END IF;

  IF p_accion IN ('DESPACHAR', 'RECIBIR') THEN
    IF p_cantidades IS NULL OR jsonb_typeof(p_cantidades) <> 'object' THEN
      RAISE EXCEPTION 'Las cantidades no son válidas.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM jsonb_each(p_cantidades) x
      WHERE jsonb_typeof(x.value) <> 'number' OR x.value::TEXT !~ '^[0-9]+$'
        OR NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i
                       WHERE i.pedido_id = p_pedido_id AND i.id::TEXT = x.key)
    ) THEN RAISE EXCEPTION 'Indique cantidades enteras de los ítems de este pedido.'; END IF;
    PERFORM id FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El pedido no contiene ítems.'; END IF;
    -- Orden fijo de bloqueo para evitar pérdidas por movimientos concurrentes.
    PERFORM s.id FROM public.inventario_stock s JOIN public.lotes l ON l.id = s.lote_id
      WHERE s.area_codigo IN ('ALMACEN', 'FARMACIA') AND l.medicamento_id IN (
        SELECT medicamento_id FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id
      ) ORDER BY s.id FOR UPDATE OF s;
  END IF;

  CASE p_accion
  WHEN 'TOMAR' THEN
    v_nuevo := 'EN_PREPARACION'; v_evento := 'TOMA_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      responsable_almacen_id = v_usuario, fecha_toma = now() WHERE id = p_pedido_id;
  WHEN 'CANCELAR' THEN
    v_nuevo := 'CANCELADO'; v_evento := 'CANCELACION_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      motivo_cancelacion = btrim(p_motivo), fecha_cancelacion = now(), cancelado_por = v_usuario
      WHERE id = p_pedido_id;
  WHEN 'RECHAZAR' THEN
    v_nuevo := 'RECHAZADO'; v_evento := 'RECHAZO_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      motivo_rechazo = btrim(p_motivo), fecha_rechazo = now(), rechazado_por = v_usuario
      WHERE id = p_pedido_id;
  WHEN 'DESPACHAR' THEN
    IF p_modalidad IS NULL OR p_modalidad NOT IN ('ENTREGA', 'RECOJO') THEN
      RAISE EXCEPTION 'Seleccione si Almacén entrega o Farmacia recoge.';
    END IF;
    FOR v_item IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id LOOP
      v_cantidad := COALESCE((p_cantidades->>v_item.id::TEXT)::INTEGER, 0);
      v_restante := v_cantidad;
      FOR v_stock IN
        SELECT s.*, l.fecha_vencimiento FROM public.inventario_stock s
        JOIN public.lotes l ON l.id = s.lote_id
        WHERE s.area_codigo = 'ALMACEN' AND l.medicamento_id = v_item.medicamento_id
          AND l.activo AND l.fecha_vencimiento > CURRENT_DATE AND s.cantidad > 0
        ORDER BY l.fecha_vencimiento, l.id
      LOOP
        EXIT WHEN v_restante = 0;
        v_movimiento := LEAST(v_restante, v_stock.cantidad);
        UPDATE public.inventario_stock SET cantidad = cantidad - v_movimiento, updated_at = now() WHERE id = v_stock.id;
        INSERT INTO public.inventario_stock(lote_id, area_codigo, cantidad)
          VALUES(v_stock.lote_id, 'FARMACIA', v_movimiento)
          ON CONFLICT (lote_id, area_codigo) DO UPDATE
          SET cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad, updated_at = now();
        INSERT INTO public.pedido_abastecimiento_despachos(item_id, lote_id, cantidad)
          VALUES(v_item.id, v_stock.lote_id, v_movimiento);
        INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
          usuario_id, medicamento_id, lote_id, area_origen, area_destino, cantidad, descripcion)
          VALUES('TRANSFERENCIA_FARMACIA', p_pedido_id, 'pedidos_abastecimiento', v_usuario,
            v_item.medicamento_id, v_stock.lote_id, 'ALMACEN', 'FARMACIA', v_movimiento, 'Despacho de pedido ' || v_pedido.codigo);
        v_restante := v_restante - v_movimiento;
      END LOOP;
      IF v_restante > 0 THEN RAISE EXCEPTION 'Stock disponible insuficiente. Actualice las cantidades antes de despachar.'; END IF;
      UPDATE public.pedidos_abastecimiento_items SET cantidad_despachada = v_cantidad WHERE id = v_item.id;
      v_total := v_total + v_cantidad;
    END LOOP;
    IF v_total = 0 THEN RAISE EXCEPTION 'No se puede despachar un pedido vacío. Utilice Rechazar Solicitud.'; END IF;
    v_nuevo := 'LISTO'; v_evento := 'DESPACHO_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo, modalidad_entrega = p_modalidad,
      confirmado_almacen = true, responsable_almacen_id = v_usuario,
      fecha_listo = now(), fecha_despacho = now(), fecha_confirmacion_almacen = now(),
      notas_almacen = NULLIF(btrim(p_notas), '') WHERE id = p_pedido_id;
  WHEN 'RECIBIR' THEN
    FOR v_item IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id LOOP
      v_cantidad := COALESCE((p_cantidades->>v_item.id::TEXT)::INTEGER, v_item.cantidad_despachada);
      IF v_cantidad < 0 OR v_cantidad > v_item.cantidad_despachada THEN
        RAISE EXCEPTION 'La cantidad aceptada debe estar entre cero y lo despachado.';
      END IF;
      v_devolucion := v_item.cantidad_despachada - v_cantidad;
      IF v_devolucion > 0 THEN
        IF NULLIF(btrim(p_motivo), '') IS NULL THEN RAISE EXCEPTION 'Indique el motivo de la devolución.'; END IF;
        -- Compatibilidad con despachos anteriores que guardaban un único lote.
        IF NOT EXISTS (SELECT 1 FROM public.pedido_abastecimiento_despachos WHERE item_id = v_item.id) THEN
          IF v_item.lote_id IS NULL THEN
            RAISE EXCEPTION 'El despacho anterior no tiene lote trazable. Revise el movimiento antes de devolver.';
          END IF;
          INSERT INTO public.pedido_abastecimiento_despachos(item_id, lote_id, cantidad)
            VALUES(v_item.id, v_item.lote_id, v_item.cantidad_despachada);
        END IF;
        v_restante := v_devolucion;
        -- Retorna primero los lotes con vencimiento posterior; conserva FEFO en lo aceptado.
        FOR v_despacho IN SELECT d.* FROM public.pedido_abastecimiento_despachos d
          JOIN public.lotes l ON l.id = d.lote_id WHERE d.item_id = v_item.id
          ORDER BY l.fecha_vencimiento DESC, l.id DESC FOR UPDATE OF d
        LOOP
          EXIT WHEN v_restante = 0;
          v_movimiento := LEAST(v_restante, v_despacho.cantidad - v_despacho.cantidad_devuelta);
          IF v_movimiento = 0 THEN CONTINUE; END IF;
          UPDATE public.inventario_stock SET cantidad = cantidad - v_movimiento, updated_at = now()
            WHERE lote_id = v_despacho.lote_id AND area_codigo = 'FARMACIA' AND cantidad >= v_movimiento;
          IF NOT FOUND THEN RAISE EXCEPTION 'Stock de Farmacia insuficiente para devolver el lote. Revise el inventario.'; END IF;
          INSERT INTO public.inventario_stock(lote_id, area_codigo, cantidad)
            VALUES(v_despacho.lote_id, 'ALMACEN', v_movimiento)
            ON CONFLICT (lote_id, area_codigo) DO UPDATE
            SET cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad, updated_at = now();
          UPDATE public.pedido_abastecimiento_despachos SET cantidad_devuelta = cantidad_devuelta + v_movimiento WHERE id = v_despacho.id;
          INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
            usuario_id, medicamento_id, lote_id, area_origen, area_destino, cantidad, descripcion, detalles_extra)
            VALUES('DEVOLUCION_EN_RECEPCION', p_pedido_id, 'pedidos_abastecimiento', v_usuario,
              v_item.medicamento_id, v_despacho.lote_id, 'FARMACIA', 'ALMACEN', v_movimiento,
              btrim(p_motivo), jsonb_build_object('item_id', v_item.id, 'despachado', v_item.cantidad_despachada, 'aceptado', v_cantidad));
          v_restante := v_restante - v_movimiento;
        END LOOP;
        IF v_restante > 0 THEN RAISE EXCEPTION 'El detalle de lotes no cubre la devolución. Revise el despacho.'; END IF;
      END IF;
      UPDATE public.pedidos_abastecimiento_items SET cantidad_recibida = v_cantidad WHERE id = v_item.id;
      v_total := v_total + v_devolucion;
    END LOOP;
    v_nuevo := 'COMPLETADO'; v_evento := 'RECEPCION_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo, confirmado_farmacia = true,
      responsable_farmacia_id = v_usuario, fecha_confirmacion_farmacia = now(), fecha_completado = now(),
      observacion_recepcion = CASE WHEN v_total > 0 THEN btrim(p_motivo) ELSE NULL END WHERE id = p_pedido_id;
  END CASE;

  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_anterior, estado_nuevo, descripcion, detalles_extra)
    VALUES(v_evento, p_pedido_id, 'pedidos_abastecimiento', v_usuario,
      jsonb_build_object('estado', v_pedido.estado), jsonb_build_object('estado', v_nuevo),
      p_accion || ' pedido ' || v_pedido.codigo,
      jsonb_build_object('motivo', p_motivo, 'modalidad', p_modalidad, 'cantidades', p_cantidades));
END;
$$;

REVOKE ALL ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;


-- ============================================================================
-- 17. HU-002: SESION Y PERMISOS POR ROL
-- Sincronizado con migracion_hu002_permisos_sesion_2026_10_13.sql.
-- ============================================================================
-- HU-002: ejecutar después de migracion_recepcion_pedidos_2026_10_12.sql.
-- Sustituye las políticas del sistema; no elimina tablas, usuarios ni registros.
-- Las fichas y kits quedan preparados para sus futuros sprints, sin implementar sus flujos.
BEGIN;

-- Consulta el perfil de la sesión, nunca el rol enviado por el cliente.
-- SECURITY DEFINER evita recursión al consultar profiles desde sus propias políticas.
CREATE OR REPLACE FUNCTION public.sitra_rol_actual()
RETURNS TEXT LANGUAGE SQL STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT p.rol FROM public.profiles p WHERE p.id = auth.uid() AND p.activo = true;
$$;

-- Consulta auxiliar de RLS: devuelve si el perfil autenticado y activo tiene
-- asignada el área consultada. No exige que el área siga habilitada, porque
-- las asignaciones anteriores deben conservar acceso a su información histórica.
CREATE OR REPLACE FUNCTION public.sitra_tiene_area(p_area TEXT)
RETURNS BOOLEAN LANGUAGE SQL STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    JOIN public.areas a ON a.codigo = p_area OR lower(btrim(a.nombre)) = lower(btrim(p_area))
    CROSS JOIN LATERAL unnest(p.areas_asignadas) AS asignada(valor)
    WHERE p.id = auth.uid() AND p.activo = true
      AND (upper(btrim(asignada.valor)) = upper(a.codigo)
           OR lower(btrim(asignada.valor)) = lower(btrim(a.nombre)))
  );
$$;
REVOKE ALL ON FUNCTION public.sitra_rol_actual() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.sitra_tiene_area(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sitra_rol_actual() TO authenticated;
GRANT EXECUTE ON FUNCTION public.sitra_tiene_area(TEXT) TO authenticated;

-- El usuario únicamente puede sincronizar su propio FCM token. Rol, activo,
-- áreas y datos de perfil se administran por Administrador o servicio autorizado.
CREATE OR REPLACE FUNCTION public.sitra_proteger_perfil()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF current_user IN ('postgres', 'service_role', 'supabase_admin') THEN RETURN NEW; END IF;
  IF public.sitra_rol_actual() = 'ADMINISTRADOR' THEN RETURN NEW; END IF;
  IF OLD.id IS DISTINCT FROM auth.uid() OR public.sitra_rol_actual() IS NULL
     OR (to_jsonb(NEW) - 'fcm_token' - 'updated_at')
        IS DISTINCT FROM (to_jsonb(OLD) - 'fcm_token' - 'updated_at') THEN
    RAISE EXCEPTION 'Solo el administrador puede modificar el perfil, rol, áreas o estado.' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.sitra_proteger_perfil() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS hu002_proteger_perfil ON public.profiles;
CREATE TRIGGER hu002_proteger_perfil BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.sitra_proteger_perfil();

-- Registrarse o usar un email que contenga "admin" no concede privilegios.
-- Los nuevos perfiles requieren activación y asignación por Administración.
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO public.profiles(id, email, nombre, rol, areas_asignadas, activo)
  VALUES (NEW.id, NEW.email,
    COALESCE(NULLIF(btrim(NEW.raw_user_meta_data->>'nombre'), ''), split_part(NEW.email, '@', 1)),
    'ENFERMERIA', '{}'::TEXT[], false)
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

-- Elimina las políticas anteriores de estas tablas para que ninguna política
-- permisiva residual pueda abrir de nuevo el acceso (las políticas SELECT se suman).
DO $$
DECLARE v_tabla TEXT; v_politica RECORD;
BEGIN
  FOREACH v_tabla IN ARRAY ARRAY[
    'profiles', 'areas', 'doctores', 'medicamentos', 'lotes', 'inventario_stock',
    'pedidos_abastecimiento', 'pedidos_abastecimiento_items', 'pedido_abastecimiento_despachos',
    'kits', 'kit_items', 'dispensaciones', 'dispensacion_items', 'auditoria_trazabilidad'
  ] LOOP
    IF to_regclass(format('public.%I', v_tabla)) IS NULL THEN
      RAISE EXCEPTION 'Falta la tabla %. Ejecuta primero la migración de recepción de pedidos.', v_tabla;
    END IF;
    FOR v_politica IN SELECT policyname FROM pg_policies WHERE schemaname = 'public' AND tablename = v_tabla LOOP
      EXECUTE format('DROP POLICY %I ON public.%I', v_politica.policyname, v_tabla);
    END LOOP;
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', v_tabla);
    EXECUTE format('REVOKE ALL ON TABLE public.%I FROM anon, authenticated', v_tabla);
    EXECUTE format('GRANT SELECT ON TABLE public.%I TO authenticated', v_tabla);
  END LOOP;
END;
$$;

GRANT UPDATE ON public.profiles TO authenticated;
GRANT INSERT, UPDATE ON public.areas, public.doctores, public.medicamentos,
  public.lotes, public.inventario_stock, public.kits, public.kit_items TO authenticated;
GRANT INSERT ON public.pedidos_abastecimiento, public.pedidos_abastecimiento_items,
  public.dispensaciones, public.dispensacion_items, public.auditoria_trazabilidad TO authenticated;
-- No se concede DELETE. Los pedidos emitidos y sus despachos solo cambian vía RPC.

CREATE POLICY hu002_perfiles_lectura ON public.profiles FOR SELECT TO authenticated USING (
  id = auth.uid() OR public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
  OR (public.sitra_rol_actual() = 'ENFERMERIA' AND rol = 'ENFERMERIA'
      AND EXISTS (SELECT 1 FROM unnest(areas_asignadas) AS area(valor) WHERE public.sitra_tiene_area(area.valor)))
);
CREATE POLICY hu002_perfiles_actualizacion ON public.profiles FOR UPDATE TO authenticated
  USING (public.sitra_rol_actual() = 'ADMINISTRADOR' OR (id = auth.uid() AND public.sitra_rol_actual() IS NOT NULL))
  WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR' OR (id = auth.uid() AND public.sitra_rol_actual() IS NOT NULL));

CREATE POLICY hu002_areas_lectura ON public.areas FOR SELECT TO authenticated USING (public.sitra_rol_actual() IS NOT NULL);
CREATE POLICY hu002_areas_creacion ON public.areas FOR INSERT TO authenticated WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');
CREATE POLICY hu002_areas_actualizacion ON public.areas FOR UPDATE TO authenticated USING (public.sitra_rol_actual() = 'ADMINISTRADOR') WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');
CREATE POLICY hu002_doctores_lectura ON public.doctores FOR SELECT TO authenticated USING (public.sitra_rol_actual() IS NOT NULL);
CREATE POLICY hu002_doctores_creacion ON public.doctores FOR INSERT TO authenticated WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');
CREATE POLICY hu002_doctores_actualizacion ON public.doctores FOR UPDATE TO authenticated USING (public.sitra_rol_actual() = 'ADMINISTRADOR') WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');

CREATE POLICY hu002_medicamentos_lectura ON public.medicamentos FOR SELECT TO authenticated USING (public.sitra_rol_actual() IS NOT NULL);
CREATE POLICY hu002_medicamentos_creacion ON public.medicamentos FOR INSERT TO authenticated WITH CHECK (public.sitra_rol_actual() IN ('ADMINISTRADOR', 'ALMACEN'));
CREATE POLICY hu002_medicamentos_actualizacion ON public.medicamentos FOR UPDATE TO authenticated USING (public.sitra_rol_actual() IN ('ADMINISTRADOR', 'ALMACEN')) WITH CHECK (public.sitra_rol_actual() IN ('ADMINISTRADOR', 'ALMACEN'));
CREATE POLICY hu002_lotes_lectura ON public.lotes FOR SELECT TO authenticated USING (public.sitra_rol_actual() IS NOT NULL);
CREATE POLICY hu002_lotes_creacion ON public.lotes FOR INSERT TO authenticated WITH CHECK (public.sitra_rol_actual() IN ('ADMINISTRADOR', 'ALMACEN'));
CREATE POLICY hu002_lotes_actualizacion ON public.lotes FOR UPDATE TO authenticated USING (public.sitra_rol_actual() IN ('ADMINISTRADOR', 'ALMACEN')) WITH CHECK (public.sitra_rol_actual() IN ('ADMINISTRADOR', 'ALMACEN'));

CREATE POLICY hu002_inventario_lectura ON public.inventario_stock FOR SELECT TO authenticated USING (
  public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'ALMACEN', 'FARMACIA')
  OR (public.sitra_rol_actual() = 'ENFERMERIA'
      AND (area_codigo IN ('FARMACIA', 'ALMACEN') OR public.sitra_tiene_area(area_codigo)))
);
CREATE POLICY hu002_inventario_creacion ON public.inventario_stock FOR INSERT TO authenticated WITH CHECK (
  public.sitra_rol_actual() = 'ADMINISTRADOR'
  OR (public.sitra_rol_actual() = 'ALMACEN' AND area_codigo IN ('ALMACEN', 'FARMACIA'))
);
CREATE POLICY hu002_inventario_actualizacion ON public.inventario_stock FOR UPDATE TO authenticated USING (
  public.sitra_rol_actual() = 'ADMINISTRADOR'
  OR (public.sitra_rol_actual() = 'ALMACEN' AND area_codigo IN ('ALMACEN', 'FARMACIA'))
) WITH CHECK (
  public.sitra_rol_actual() = 'ADMINISTRADOR'
  OR (public.sitra_rol_actual() = 'ALMACEN' AND area_codigo IN ('ALMACEN', 'FARMACIA'))
);

CREATE POLICY hu002_pedidos_lectura ON public.pedidos_abastecimiento FOR SELECT TO authenticated USING (
  public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
);
CREATE POLICY hu002_pedidos_creacion ON public.pedidos_abastecimiento FOR INSERT TO authenticated WITH CHECK (
  public.sitra_rol_actual() IN ('FARMACIA', 'ADMINISTRADOR') AND solicitante_id = auth.uid()
  AND area_origen = 'FARMACIA' AND area_destino = 'ALMACEN' AND estado = 'PENDIENTE'
  AND NOT confirmado_almacen AND NOT confirmado_farmacia
  AND responsable_almacen_id IS NULL AND responsable_farmacia_id IS NULL
  AND cancelado_por IS NULL AND rechazado_por IS NULL
);
CREATE POLICY hu002_pedido_items_lectura ON public.pedidos_abastecimiento_items FOR SELECT TO authenticated USING (
  EXISTS (SELECT 1 FROM public.pedidos_abastecimiento p WHERE p.id = pedido_id)
);
CREATE POLICY hu002_pedido_items_creacion ON public.pedidos_abastecimiento_items FOR INSERT TO authenticated WITH CHECK (
  public.sitra_rol_actual() IN ('FARMACIA', 'ADMINISTRADOR') AND cantidad_despachada = 0
  AND cantidad_recibida IS NULL AND lote_id IS NULL
  AND EXISTS (SELECT 1 FROM public.pedidos_abastecimiento p WHERE p.id = pedido_id
              AND p.solicitante_id = auth.uid() AND p.estado = 'PENDIENTE')
);
CREATE POLICY hu002_despachos_lectura ON public.pedido_abastecimiento_despachos FOR SELECT TO authenticated USING (
  EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i WHERE i.id = item_id)
);

CREATE POLICY hu002_kits_lectura ON public.kits FOR SELECT TO authenticated USING (
  public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
  OR (public.sitra_rol_actual() = 'ENFERMERIA' AND public.sitra_tiene_area(area_destino))
);
CREATE POLICY hu002_kits_creacion ON public.kits FOR INSERT TO authenticated WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');
CREATE POLICY hu002_kits_actualizacion ON public.kits FOR UPDATE TO authenticated USING (public.sitra_rol_actual() = 'ADMINISTRADOR') WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');
CREATE POLICY hu002_kit_items_lectura ON public.kit_items FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.kits k WHERE k.id = kit_id));
CREATE POLICY hu002_kit_items_creacion ON public.kit_items FOR INSERT TO authenticated WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');
CREATE POLICY hu002_kit_items_actualizacion ON public.kit_items FOR UPDATE TO authenticated USING (public.sitra_rol_actual() = 'ADMINISTRADOR') WITH CHECK (public.sitra_rol_actual() = 'ADMINISTRADOR');

CREATE POLICY hu002_fichas_lectura ON public.dispensaciones FOR SELECT TO authenticated USING (
  public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA')
  OR (public.sitra_rol_actual() = 'ENFERMERIA' AND public.sitra_tiene_area(area_origen))
);
CREATE POLICY hu002_fichas_creacion ON public.dispensaciones FOR INSERT TO authenticated WITH CHECK (
  solicitado_por = auth.uid() AND estado = 'SOLICITADO' AND entregado_por IS NULL AND fecha_entrega IS NULL
  AND (public.sitra_rol_actual() = 'ADMINISTRADOR'
       OR (public.sitra_rol_actual() = 'ENFERMERIA' AND public.sitra_tiene_area(area_origen)))
);
CREATE POLICY hu002_ficha_items_lectura ON public.dispensacion_items FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.dispensaciones d WHERE d.id = dispensacion_id));
CREATE POLICY hu002_ficha_items_creacion ON public.dispensacion_items FOR INSERT TO authenticated WITH CHECK (
  cantidad_entregada = 0 AND public.sitra_rol_actual() IN ('ADMINISTRADOR', 'ENFERMERIA')
  AND EXISTS (SELECT 1 FROM public.dispensaciones d WHERE d.id = dispensacion_id
              AND d.solicitado_por = auth.uid() AND d.estado = 'SOLICITADO')
);
-- La preparación, entrega y anulación de fichas se incorporarán con RPC en sus HU.

CREATE POLICY hu002_auditoria_lectura ON public.auditoria_trazabilidad FOR SELECT TO authenticated USING (
  public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA')
  OR (public.sitra_rol_actual() = 'ALMACEN' AND (
    usuario_id = auth.uid() OR area_origen = 'ALMACEN' OR area_destino = 'ALMACEN'
    OR (tabla_referencia = 'pedidos_abastecimiento' AND EXISTS (
      SELECT 1 FROM public.pedidos_abastecimiento p WHERE p.id = entidad_referencia_id))
  ))
  OR (public.sitra_rol_actual() = 'ENFERMERIA' AND (
    usuario_id = auth.uid() OR public.sitra_tiene_area(area_origen) OR public.sitra_tiene_area(area_destino)
  ))
);
CREATE POLICY hu002_auditoria_creacion ON public.auditoria_trazabilidad FOR INSERT TO authenticated WITH CHECK (
  usuario_id = auth.uid() AND public.sitra_rol_actual() IN ('ADMINISTRADOR', 'FARMACIA', 'ALMACEN')
);
-- Ningún rol de la aplicación recibe UPDATE/DELETE sobre auditoría.

-- Extiende únicamente el control de rol de la RPC existente: Administración
-- puede operar los módulos, pero conserva las mismas reglas de estado y stock.
DO $$
DECLARE v_funcion TEXT;
  v_anterior TEXT := $viejo$IF p_accion IN ('CANCELAR', 'RECIBIR') AND v_rol <> 'FARMACIA'
     OR p_accion IN ('TOMAR', 'RECHAZAR', 'DESPACHAR') AND v_rol <> 'ALMACEN' THEN$viejo$;
  v_nuevo TEXT := $nuevo$IF v_rol <> 'ADMINISTRADOR' AND (
     p_accion IN ('CANCELAR', 'RECIBIR') AND v_rol <> 'FARMACIA'
     OR p_accion IN ('TOMAR', 'RECHAZAR', 'DESPACHAR') AND v_rol <> 'ALMACEN') THEN$nuevo$;
BEGIN
  SELECT pg_get_functiondef(to_regprocedure('public.procesar_pedido_abastecimiento(uuid,text,text,jsonb,text,text)')) INTO v_funcion;
  IF v_funcion IS NULL THEN RAISE EXCEPTION 'Falta la función de pedidos. Ejecuta primero la migración de recepción.'; END IF;
  IF position(v_anterior IN v_funcion) > 0 THEN
    EXECUTE replace(v_funcion, v_anterior, v_nuevo);
  ELSIF position(v_nuevo IN v_funcion) = 0 THEN
    RAISE EXCEPTION 'La función de pedidos tiene otra versión. Revísala antes de aplicar HU-002.';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ============================================================================
-- 18. HU-012: CATÁLOGOS ADMINISTRATIVOS Y CONTRATO PARA HU-020
-- Sincronizado con migracion_hu012_catalogos_2026_10_15.sql.
-- ============================================================================
-- HU-012: Áreas, seguros y convenios. Ejecutar DESPUÉS de HU-002.
-- No modifica importes de fichas históricas ni implementa HU-020/021/022.
-- El código visible AREA-001 es editable. areas.codigo se conserva como alias
-- operativo para no romper el flujo existente FARMACIA/ALMACEN.
BEGIN;

CREATE SEQUENCE IF NOT EXISTS public.areas_codigo_interno_seq;
ALTER TABLE public.areas
  ADD COLUMN IF NOT EXISTS codigo_interno TEXT,
  ADD COLUMN IF NOT EXISTS administra_stock BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();
DO $$
DECLARE v_id UUID; v_numero TEXT; v_codigo TEXT;
BEGIN
  FOR v_id IN SELECT id FROM public.areas WHERE codigo_interno IS NULL ORDER BY created_at,id LOOP
    LOOP
      v_numero:=nextval('public.areas_codigo_interno_seq')::TEXT;
      v_codigo:='AREA-'||lpad(v_numero,greatest(3,length(v_numero)),'0');
      EXIT WHEN NOT EXISTS (SELECT 1 FROM public.areas WHERE upper(codigo_interno)=v_codigo);
    END LOOP;
    UPDATE public.areas SET codigo_interno=v_codigo WHERE id=v_id;
  END LOOP;
END;
$$;
ALTER TABLE public.areas ALTER COLUMN codigo_interno SET NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_areas_codigo_interno ON public.areas (upper(btrim(codigo_interno)));
UPDATE public.areas a SET administra_stock = true
WHERE a.codigo IN ('ALMACEN','FARMACIA') OR EXISTS (
  SELECT 1 FROM public.inventario_stock s WHERE s.area_codigo = a.codigo AND s.cantidad > 0);

-- Campos solicitados para la próxima gestión de usuarios. No altera sus roles.
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS cargo TEXT,
  ADD COLUMN IF NOT EXISTS correo_drive TEXT;

-- Referencias estables por UUID para nuevas asignaciones. Se conserva el array
-- existente por compatibilidad; el trigger lo sincroniza al guardar perfiles.
CREATE TABLE IF NOT EXISTS public.profile_areas (
  profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  area_id UUID NOT NULL REFERENCES public.areas(id) ON DELETE RESTRICT,
  PRIMARY KEY (profile_id, area_id)
);
INSERT INTO public.profile_areas(profile_id, area_id)
SELECT DISTINCT p.id, a.id FROM public.profiles p
CROSS JOIN LATERAL unnest(p.areas_asignadas) x(valor)
JOIN public.areas a ON upper(btrim(x.valor)) = upper(a.codigo)
  OR lower(btrim(x.valor)) = lower(btrim(a.nombre))
  OR upper(btrim(x.valor)) = upper(a.codigo_interno)
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS public.financiamientos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nombre TEXT NOT NULL CHECK (length(btrim(nombre)) > 0),
  descripcion TEXT,
  tipo TEXT NOT NULL CHECK (tipo IN ('SEGURO','CONVENIO')),
  porcentaje_descuento NUMERIC(5,2) NOT NULL DEFAULT 0 CHECK (porcentaje_descuento BETWEEN 0 AND 100),
  activo BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_financiamientos_tipo_nombre
  ON public.financiamientos(tipo, lower(btrim(nombre)));
CREATE TABLE IF NOT EXISTS public.financiamiento_medicamentos (
  financiamiento_id UUID NOT NULL REFERENCES public.financiamientos(id) ON DELETE CASCADE,
  medicamento_id UUID NOT NULL REFERENCES public.medicamentos(id) ON DELETE RESTRICT,
  PRIMARY KEY (financiamiento_id, medicamento_id)
);

-- Preparación de la ficha para HU-003: Particular no es una tercera fila del catálogo.
ALTER TABLE public.dispensaciones
  ADD COLUMN IF NOT EXISTS tipo_atencion TEXT NOT NULL DEFAULT 'PARTICULAR'
    CHECK (tipo_atencion IN ('PARTICULAR','SEGURO','CONVENIO')),
  ADD COLUMN IF NOT EXISTS financiamiento_id UUID REFERENCES public.financiamientos(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS financiamiento_nombre_aplicado TEXT;
-- Se completarán al registrar/entregar ítems en HU-003/HU-010; NULL significa
-- histórico sin valoración registrada, nunca costo o precio cero.
ALTER TABLE public.dispensacion_items
  ADD COLUMN IF NOT EXISTS precio_kairos_aplicado NUMERIC(10,2) CHECK (precio_kairos_aplicado >= 0),
  ADD COLUMN IF NOT EXISTS porcentaje_descuento_aplicado NUMERIC(5,2) CHECK (porcentaje_descuento_aplicado BETWEEN 0 AND 100),
  ADD COLUMN IF NOT EXISTS precio_unitario_aplicado NUMERIC(10,2) CHECK (precio_unitario_aplicado >= 0);
ALTER TABLE public.dispensaciones DROP CONSTRAINT IF EXISTS hu012_ficha_financiamiento_check;
ALTER TABLE public.dispensaciones ADD CONSTRAINT hu012_ficha_financiamiento_check CHECK (
  (tipo_atencion = 'PARTICULAR' AND financiamiento_id IS NULL)
  OR (tipo_atencion IN ('SEGURO','CONVENIO') AND financiamiento_id IS NOT NULL));

-- Trigger de fichas: valida un área habilitada al crear/cambiar el área y un
-- seguro/convenio habilitado del tipo seleccionado al crear/cambiar cobertura.
-- Guarda el nombre aplicado; no vuelve a validar una selección histórica sin cambios.
CREATE OR REPLACE FUNCTION public.hu012_validar_ficha()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_area public.areas%ROWTYPE; v_fin public.financiamientos%ROWTYPE;
BEGIN
  IF TG_OP = 'INSERT' OR NEW.area_origen IS DISTINCT FROM OLD.area_origen THEN
    SELECT * INTO v_area FROM public.areas WHERE codigo = NEW.area_origen FOR SHARE;
    IF NOT FOUND OR NOT v_area.activo THEN RAISE EXCEPTION 'Selecciona un área habilitada.'; END IF;
  END IF;
  IF NEW.financiamiento_id IS NOT NULL AND (TG_OP = 'INSERT'
     OR NEW.financiamiento_id IS DISTINCT FROM OLD.financiamiento_id
     OR NEW.tipo_atencion IS DISTINCT FROM OLD.tipo_atencion) THEN
    SELECT * INTO v_fin FROM public.financiamientos WHERE id = NEW.financiamiento_id FOR SHARE;
    IF NOT FOUND OR NOT v_fin.activo OR v_fin.tipo <> NEW.tipo_atencion THEN
      RAISE EXCEPTION 'El seguro/convenio debe estar habilitado y coincidir con el tipo de atención.';
    END IF;
    NEW.financiamiento_nombre_aplicado:=v_fin.nombre;
  ELSIF NEW.financiamiento_id IS NULL THEN
    NEW.financiamiento_nombre_aplicado:=NULL;
  END IF;
  RETURN NEW;
END;
$$;

-- Contrato para futuras fichas: calcula Kairos sin descuento si no hay cobertura.
-- No factura ni escribe ítems; HU-003/HU-010 guardarán el resultado como snapshot.
-- Consulta de valoración para futuras fichas: recibe medicamento y financiamiento
-- opcional, lee Kairos y verifica si ese medicamento pertenece a la cobertura.
-- Devuelve un JSON con base, porcentaje efectivo y precio redondeado, sin escribir
-- ni cobrar. Sin cobertura/Particular el porcentaje es cero; Kairos ausente se rechaza.
CREATE OR REPLACE FUNCTION public.cotizar_medicamento_hu012(p_medicamento_id UUID,p_financiamiento_id UUID DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_base NUMERIC; v_porcentaje NUMERIC:=0; v_fin public.financiamientos%ROWTYPE;
BEGIN
  IF public.sitra_rol_actual() IS NULL THEN RAISE EXCEPTION 'Inicia sesión para consultar precios.' USING ERRCODE='42501'; END IF;
  SELECT precio_kairos INTO v_base FROM public.medicamentos WHERE id=p_medicamento_id AND activo;
  IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no está disponible.'; END IF;
  IF v_base IS NULL OR v_base<0 THEN RAISE EXCEPTION 'Registra un precio Kairos válido antes de valorizar el medicamento.'; END IF;
  IF p_financiamiento_id IS NOT NULL THEN
    SELECT * INTO v_fin FROM public.financiamientos WHERE id=p_financiamiento_id AND activo;
    IF NOT FOUND THEN RAISE EXCEPTION 'Selecciona un seguro/convenio habilitado.'; END IF;
    IF EXISTS (SELECT 1 FROM public.financiamiento_medicamentos WHERE financiamiento_id=p_financiamiento_id AND medicamento_id=p_medicamento_id) THEN
      v_porcentaje:=v_fin.porcentaje_descuento;
    END IF;
  END IF;
  RETURN jsonb_build_object('precio_kairos_aplicado',v_base,'porcentaje_descuento_aplicado',v_porcentaje,
    'precio_unitario_aplicado',round(v_base*(1-v_porcentaje/100),2));
END;
$$;
DROP TRIGGER IF EXISTS hu012_validar_ficha ON public.dispensaciones;
CREATE TRIGGER hu012_validar_ficha BEFORE INSERT OR UPDATE ON public.dispensaciones
FOR EACH ROW EXECUTE FUNCTION public.hu012_validar_ficha();

-- Trigger de pedidos/kits: consulta las áreas y bloquea nuevas selecciones de
-- áreas deshabilitadas. Actualizaciones sin cambio de área pueden continuar,
-- para que deshabilitar no interrumpa pedidos anteriores.
CREATE OR REPLACE FUNCTION public.hu012_validar_area_nueva()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_codigo TEXT; v_anterior TEXT;
BEGIN
  IF TG_TABLE_NAME = 'pedidos_abastecimiento' THEN
    IF TG_OP = 'INSERT' OR NEW.area_origen IS DISTINCT FROM OLD.area_origen
      OR NEW.area_destino IS DISTINCT FROM OLD.area_destino THEN
      PERFORM id FROM public.areas WHERE codigo IN (NEW.area_origen,NEW.area_destino) ORDER BY id FOR SHARE;
      IF (SELECT count(*) FROM public.areas WHERE codigo IN (NEW.area_origen,NEW.area_destino) AND activo) <> 2 THEN
        RAISE EXCEPTION 'Las áreas del nuevo pedido deben estar habilitadas.';
      END IF;
    END IF;
  ELSE
    v_codigo := NEW.area_destino;
    IF TG_OP = 'UPDATE' THEN v_anterior := OLD.area_destino; END IF;
    IF TG_OP = 'INSERT' OR v_codigo IS DISTINCT FROM v_anterior THEN
      PERFORM id FROM public.areas WHERE codigo = v_codigo AND activo FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'El área destino debe estar habilitada.'; END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS hu012_area_pedido ON public.pedidos_abastecimiento;
CREATE TRIGGER hu012_area_pedido BEFORE INSERT OR UPDATE ON public.pedidos_abastecimiento
FOR EACH ROW EXECUTE FUNCTION public.hu012_validar_area_nueva();
DROP TRIGGER IF EXISTS hu012_area_kit ON public.kits;
CREATE TRIGGER hu012_area_kit BEFORE INSERT OR UPDATE ON public.kits
FOR EACH ROW EXECUTE FUNCTION public.hu012_validar_area_nueva();

-- Un ingreso directo nuevo no utiliza un área deshabilitada. Las RPC de
-- pedidos, que ya validan su transición, pueden cerrar operaciones anteriores.
-- Trigger de inventario: comprueba el área en ingresos/asignaciones directas de
-- usuarios autenticados. Las RPC autorizadas pueden finalizar operaciones previas.
-- No borra stock ni modifica cantidades; devuelve NEW o rechaza la operación.
CREATE OR REPLACE FUNCTION public.hu012_validar_stock_area()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF current_user = 'authenticated' AND (TG_OP='INSERT'
    OR NEW.area_codigo IS DISTINCT FROM OLD.area_codigo OR NEW.cantidad>OLD.cantidad) THEN
    PERFORM id FROM public.areas WHERE codigo=NEW.area_codigo AND activo;
    IF NOT FOUND THEN RAISE EXCEPTION 'No se admiten ingresos nuevos en un área deshabilitada.'; END IF;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS hu012_stock_area ON public.inventario_stock;
CREATE TRIGGER hu012_stock_area BEFORE INSERT OR UPDATE ON public.inventario_stock
FOR EACH ROW EXECUTE FUNCTION public.hu012_validar_stock_area();

-- Trigger de perfiles: resuelve áreas por alias, código visible o nombre;
-- rechaza nuevas asignaciones desconocidas/deshabilitadas y sincroniza la tabla
-- profile_areas por UUID. Conserva asignaciones anteriores para no perder historial.
CREATE OR REPLACE FUNCTION public.hu012_sincronizar_areas_perfil()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_token TEXT; v_area public.areas%ROWTYPE; v_previas TEXT[] := '{}';
BEGIN
  IF TG_OP = 'UPDATE' THEN v_previas := COALESCE(OLD.areas_asignadas,'{}'); END IF;
  FOR v_token IN SELECT unnest(COALESCE(NEW.areas_asignadas,'{}')) LOOP
    SELECT * INTO v_area FROM public.areas
      WHERE upper(codigo) = upper(btrim(v_token)) OR upper(codigo_interno) = upper(btrim(v_token))
        OR lower(nombre) = lower(btrim(v_token)) ORDER BY id LIMIT 1 FOR SHARE;
    IF NOT FOUND THEN
      IF NOT (v_token = ANY(v_previas)) THEN RAISE EXCEPTION 'Área desconocida: %', v_token; END IF;
    ELSE
      IF NOT v_area.activo AND NOT EXISTS (
        SELECT 1 FROM public.profile_areas WHERE profile_id = NEW.id AND area_id = v_area.id)
        AND NOT (v_token = ANY(v_previas)) THEN
        RAISE EXCEPTION 'No se puede asignar un área deshabilitada: %', v_area.nombre;
      END IF;
    END IF;
  END LOOP;
  DELETE FROM public.profile_areas WHERE profile_id = NEW.id;
  INSERT INTO public.profile_areas(profile_id,area_id)
  SELECT DISTINCT NEW.id,a.id FROM unnest(COALESCE(NEW.areas_asignadas,'{}')) x(valor)
  JOIN public.areas a ON upper(btrim(x.valor)) = upper(a.codigo)
    OR upper(btrim(x.valor)) = upper(a.codigo_interno) OR lower(btrim(x.valor)) = lower(a.nombre)
  ON CONFLICT DO NOTHING;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS hu012_areas_perfil ON public.profiles;
CREATE TRIGGER hu012_areas_perfil AFTER INSERT OR UPDATE OF areas_asignadas ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.hu012_sincronizar_areas_perfil();

-- Consulta auxiliar de RLS: devuelve si el perfil autenticado y activo tiene
-- asignada el área consultada. No exige que el área siga habilitada, porque
-- las asignaciones anteriores deben conservar acceso a su información histórica.
CREATE OR REPLACE FUNCTION public.sitra_tiene_area(p_area TEXT)
RETURNS BOOLEAN LANGUAGE SQL STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.profiles p JOIN public.profile_areas pa ON pa.profile_id=p.id
    JOIN public.areas a ON a.id=pa.area_id WHERE p.id=auth.uid() AND p.activo
    AND (a.codigo=p_area OR a.codigo_interno=p_area OR lower(a.nombre)=lower(btrim(p_area))))
  OR EXISTS (SELECT 1 FROM public.profiles p CROSS JOIN LATERAL unnest(p.areas_asignadas) x(valor)
    WHERE p.id=auth.uid() AND p.activo AND lower(btrim(x.valor))=lower(btrim(p_area)));
$$;

-- Todas las escrituras de HU-012 pasan por esta operación atómica y auditada.
-- RPC de escritura: recibe entidad (AREA/FINANCIAMIENTO), acción, ID opcional y
-- JSON de campos. Exige Administrador activo, serializa cambios, valida unicidad
-- y comprueba asociaciones antes de eliminar. Guarda cobertura y auditoría en la
-- misma transacción; devuelve el UUID afectado o lanza una excepción.
CREATE OR REPLACE FUNCTION public.administrar_catalogo_hu012(
  p_entidad TEXT, p_accion TEXT, p_id UUID DEFAULT NULL, p_datos JSONB DEFAULT '{}'::JSONB
) RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id UUID := p_id; v_area public.areas%ROWTYPE; v_fin public.financiamientos%ROWTYPE;
  v_antes JSONB; v_despues JSONB; v_codigo TEXT; v_nombre TEXT; v_tipo TEXT;
  v_porcentaje NUMERIC; v_meds JSONB; v_cobertura JSONB; v_numero TEXT;
BEGIN
  IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
    RAISE EXCEPTION 'Solo Administrador puede gestionar estos catálogos.' USING ERRCODE='42501';
  END IF;
  IF p_entidad NOT IN ('AREA','FINANCIAMIENTO') OR p_entidad IS NULL
    OR p_accion NOT IN ('GUARDAR','ESTADO','ELIMINAR') OR p_accion IS NULL THEN
    RAISE EXCEPTION 'Operación de catálogo inválida.';
  END IF;
  -- Serializa cambios del catálogo y evita renombres duplicados concurrentes.
  PERFORM pg_advisory_xact_lock(12012,1);
  IF p_entidad='AREA' THEN
    IF p_id IS NOT NULL THEN
      SELECT * INTO v_area FROM public.areas WHERE id=p_id FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'El área ya no existe.'; END IF;
      v_antes:=to_jsonb(v_area);
    ELSIF p_accion<>'GUARDAR' THEN RAISE EXCEPTION 'Selecciona un área.';
    END IF;
    IF p_accion='ELIMINAR' THEN
      IF v_area.codigo IN ('FARMACIA','ALMACEN')
        OR EXISTS (SELECT 1 FROM public.inventario_stock WHERE area_codigo=v_area.codigo)
        OR EXISTS (SELECT 1 FROM public.pedidos_abastecimiento WHERE area_origen=v_area.codigo OR area_destino=v_area.codigo)
        OR EXISTS (SELECT 1 FROM public.dispensaciones WHERE area_origen=v_area.codigo)
        OR EXISTS (SELECT 1 FROM public.kits WHERE area_destino=v_area.codigo)
        OR EXISTS (SELECT 1 FROM public.auditoria_trazabilidad WHERE area_origen=v_area.codigo OR area_destino=v_area.codigo)
        OR EXISTS (SELECT 1 FROM public.profile_areas WHERE area_id=p_id)
        OR EXISTS (SELECT 1 FROM public.profiles p, unnest(p.areas_asignadas) x(valor)
          WHERE lower(btrim(x.valor)) IN (lower(v_area.codigo),lower(v_area.codigo_interno),lower(v_area.nombre))) THEN
        RAISE EXCEPTION 'El área tiene asociaciones o es necesaria para abastecimiento. Puedes deshabilitarla conservando su historial.';
      END IF;
      DELETE FROM public.areas WHERE id=p_id;
    ELSIF p_accion='ESTADO' THEN
      IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Estado inválido.'; END IF;
      UPDATE public.areas SET activo=(p_datos->>'activo')::BOOLEAN, updated_at=now() WHERE id=p_id RETURNING to_jsonb(areas.*) INTO v_despues;
    ELSE
      v_nombre:=btrim(p_datos->>'nombre');
      IF v_nombre IS NULL OR v_nombre='' THEN RAISE EXCEPTION 'Escribe el nombre del área.'; END IF;
      v_codigo:=upper(btrim(COALESCE(p_datos->>'codigo_interno','')));
      IF v_codigo='' AND p_id IS NULL THEN
        LOOP
          v_numero:=nextval('public.areas_codigo_interno_seq')::TEXT;
          v_codigo:='AREA-'||lpad(v_numero,greatest(3,length(v_numero)),'0');
          EXIT WHEN NOT EXISTS (SELECT 1 FROM public.areas WHERE upper(codigo_interno)=v_codigo);
        END LOOP;
      END IF;
      IF v_codigo !~ '^AREA-[0-9]{3,}$' THEN RAISE EXCEPTION 'Usa un código como AREA-001.'; END IF;
      IF EXISTS (SELECT 1 FROM public.areas WHERE upper(codigo_interno)=v_codigo AND id IS DISTINCT FROM p_id) THEN
        RAISE EXCEPTION 'Ese código interno ya está registrado.';
      END IF;
      IF EXISTS (SELECT 1 FROM public.areas WHERE lower(btrim(nombre))=lower(v_nombre) AND id IS DISTINCT FROM p_id) THEN
        RAISE EXCEPTION 'Ya existe un área con ese nombre.';
      END IF;
      IF p_id IS NULL THEN
        v_id:=gen_random_uuid();
        INSERT INTO public.areas(id,codigo,codigo_interno,nombre,descripcion,administra_stock)
          VALUES(v_id,'AREA_'||replace(v_id::TEXT,'-',''),v_codigo,v_nombre,NULLIF(btrim(p_datos->>'descripcion'),''),COALESCE((p_datos->>'administra_stock')::BOOLEAN,false))
          RETURNING to_jsonb(areas.*) INTO v_despues;
      ELSE
        UPDATE public.areas SET codigo_interno=v_codigo,nombre=v_nombre,
          descripcion=NULLIF(btrim(p_datos->>'descripcion'),''),
          administra_stock=COALESCE((p_datos->>'administra_stock')::BOOLEAN,administra_stock),updated_at=now()
          WHERE id=p_id RETURNING to_jsonb(areas.*) INTO v_despues;
        -- Cambiar el nombre/código visible no pierde asignaciones históricas.
        UPDATE public.profiles p SET areas_asignadas=ARRAY(
          SELECT CASE WHEN lower(btrim(x)) IN (lower(v_area.nombre),lower(v_area.codigo_interno)) THEN v_area.codigo ELSE x END
          FROM unnest(p.areas_asignadas) x)
        WHERE EXISTS (SELECT 1 FROM unnest(p.areas_asignadas) x WHERE lower(btrim(x)) IN (lower(v_area.nombre),lower(v_area.codigo_interno)));
      END IF;
    END IF;
  ELSE
    IF p_id IS NOT NULL THEN
      SELECT * INTO v_fin FROM public.financiamientos WHERE id=p_id FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'El seguro/convenio ya no existe.'; END IF;
      SELECT COALESCE(jsonb_agg(medicamento_id ORDER BY medicamento_id),'[]'::JSONB) INTO v_cobertura
        FROM public.financiamiento_medicamentos WHERE financiamiento_id=p_id;
      v_antes:=to_jsonb(v_fin)||jsonb_build_object('medicamentos',v_cobertura);
    ELSIF p_accion<>'GUARDAR' THEN RAISE EXCEPTION 'Selecciona un seguro/convenio.';
    END IF;
    IF p_accion='ELIMINAR' THEN
      IF EXISTS (SELECT 1 FROM public.dispensaciones WHERE financiamiento_id=p_id) THEN
        RAISE EXCEPTION 'Tiene fichas asociadas. Deshabilítalo para conservar el historial.';
      END IF;
      DELETE FROM public.financiamientos WHERE id=p_id;
    ELSIF p_accion='ESTADO' THEN
      IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Estado inválido.'; END IF;
      UPDATE public.financiamientos SET activo=(p_datos->>'activo')::BOOLEAN,updated_at=now() WHERE id=p_id
        RETURNING to_jsonb(financiamientos.*) INTO v_despues;
      v_despues:=v_despues||jsonb_build_object('medicamentos',v_cobertura);
    ELSE
      v_nombre:=btrim(p_datos->>'nombre'); v_tipo:=p_datos->>'tipo';
      v_porcentaje:=(p_datos->>'porcentaje_descuento')::NUMERIC;
      v_meds:=p_datos->'medicamentos';
      IF v_nombre IS NULL OR v_nombre='' OR v_tipo IS NULL OR v_tipo NOT IN ('SEGURO','CONVENIO')
        OR v_porcentaje IS NULL OR v_porcentaje<0 OR v_porcentaje>100
        OR jsonb_typeof(v_meds) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Revisa nombre, tipo, descuento y cobertura.'; END IF;
      IF EXISTS (SELECT 1 FROM public.financiamientos WHERE tipo=v_tipo AND lower(btrim(nombre))=lower(v_nombre) AND id IS DISTINCT FROM p_id) THEN
        RAISE EXCEPTION 'Ya existe ese nombre en el tipo seleccionado.';
      END IF;
      IF EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_meds) x(id)
        WHERE NOT EXISTS (SELECT 1 FROM public.medicamentos m WHERE m.id=x.id::UUID)) THEN RAISE EXCEPTION 'Hay medicamentos que ya no existen.'; END IF;
      IF p_id IS NULL THEN
        INSERT INTO public.financiamientos(nombre,descripcion,tipo,porcentaje_descuento)
        VALUES(v_nombre,NULLIF(btrim(p_datos->>'descripcion'),''),v_tipo,round(v_porcentaje,2)) RETURNING id INTO v_id;
      ELSE
        UPDATE public.financiamientos SET nombre=v_nombre,descripcion=NULLIF(btrim(p_datos->>'descripcion'),''),
          tipo=v_tipo,porcentaje_descuento=round(v_porcentaje,2),updated_at=now() WHERE id=p_id;
      END IF;
      DELETE FROM public.financiamiento_medicamentos WHERE financiamiento_id=v_id;
      INSERT INTO public.financiamiento_medicamentos(financiamiento_id,medicamento_id)
        SELECT DISTINCT v_id,x.id::UUID FROM jsonb_array_elements_text(v_meds) x(id);
      SELECT to_jsonb(f.*)||jsonb_build_object('medicamentos',v_meds) INTO v_despues FROM public.financiamientos f WHERE id=v_id;
    END IF;
  END IF;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_anterior,estado_nuevo,descripcion)
    VALUES('CATALOGO_'||p_accion,v_id,CASE WHEN p_entidad='AREA' THEN 'areas' ELSE 'financiamientos' END,
      auth.uid(),v_antes,v_despues,'Administración de catálogo: '||p_entidad);
  RETURN v_id;
END;
$$;

ALTER TABLE public.profile_areas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.financiamientos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.financiamiento_medicamentos ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS hu012_asignaciones_lectura ON public.profile_areas;
CREATE POLICY hu012_asignaciones_lectura ON public.profile_areas FOR SELECT TO authenticated
  USING (profile_id=auth.uid() OR public.sitra_rol_actual()='ADMINISTRADOR');
DROP POLICY IF EXISTS hu012_financiamientos_lectura ON public.financiamientos;
CREATE POLICY hu012_financiamientos_lectura ON public.financiamientos FOR SELECT TO authenticated
  USING (public.sitra_rol_actual() IS NOT NULL);
DROP POLICY IF EXISTS hu012_cobertura_lectura ON public.financiamiento_medicamentos;
CREATE POLICY hu012_cobertura_lectura ON public.financiamiento_medicamentos FOR SELECT TO authenticated
  USING (public.sitra_rol_actual() IS NOT NULL);
REVOKE ALL ON public.profile_areas,public.financiamientos,public.financiamiento_medicamentos FROM anon,authenticated;
GRANT SELECT ON public.profile_areas,public.financiamientos,public.financiamiento_medicamentos TO authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.areas FROM authenticated;
REVOKE ALL ON SEQUENCE public.areas_codigo_interno_seq FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.administrar_catalogo_hu012(TEXT,TEXT,UUID,JSONB) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.administrar_catalogo_hu012(TEXT,TEXT,UUID,JSONB) TO authenticated;
REVOKE ALL ON FUNCTION public.cotizar_medicamento_hu012(UUID,UUID) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.cotizar_medicamento_hu012(UUID,UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.hu012_validar_ficha(), public.hu012_validar_area_nueva(),public.hu012_sincronizar_areas_perfil() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.hu012_validar_stock_area() FROM PUBLIC,anon,authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- ============================================================================
-- 19. HU-020: ESTRUCTURA Y CONSULTA DE USUARIOS (la habilitacion, alta y edicion estan en la seccion 20)
-- Sincronizado con migracion_hu020_estructura_usuarios_2026_10_15.sql.
-- ============================================================================
-- HU-020: estructura y consulta administrativa de usuarios.
-- Ejecutar después de migracion_hu012_catalogos_2026_10_15.sql.
-- No crea cuentas ni cambia credenciales. Supabase Auth conserva las contraseñas.
BEGIN;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS nombre_usuario TEXT,
  ADD COLUMN IF NOT EXISTS nombres TEXT,
  ADD COLUMN IF NOT EXISTS apellidos TEXT;

-- Conserva nombre (nombre completo actual) sin intentar adivinar apellidos.
-- Asigna identificadores únicos a perfiles anteriores a esta estructura.
DO $$
DECLARE v_perfil RECORD; v_base TEXT; v_candidato TEXT; v_intento INTEGER;
BEGIN
  FOR v_perfil IN SELECT id,email FROM public.profiles WHERE nombre_usuario IS NULL ORDER BY created_at,id LOOP
    v_base:=left(regexp_replace(lower(split_part(COALESCE(v_perfil.email,''),'@',1)), '[^a-z0-9_.-]','','g'),24);
    IF length(v_base)<3 THEN v_base:='usuario'; END IF;
    v_candidato:=v_base; v_intento:=0;
    WHILE EXISTS (SELECT 1 FROM public.profiles WHERE lower(nombre_usuario)=v_candidato AND id<>v_perfil.id) LOOP
      v_intento:=v_intento+1;
      v_candidato:=left(v_base,24)||'_'||v_intento::TEXT;
    END LOOP;
    UPDATE public.profiles SET nombre_usuario=v_candidato WHERE id=v_perfil.id;
  END LOOP;
END;
$$;
CREATE UNIQUE INDEX IF NOT EXISTS uq_profiles_nombre_usuario
  ON public.profiles(lower(btrim(nombre_usuario))) WHERE nombre_usuario IS NOT NULL;
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS hu020_nombre_usuario_check;
ALTER TABLE public.profiles ADD CONSTRAINT hu020_nombre_usuario_check
  -- Conserva nombres históricos; exige al menos una letra en altas/actualizaciones.
  CHECK (nombre_usuario IS NULL OR (
    nombre_usuario ~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,31}$'
    AND nombre_usuario ~ '[A-Za-z]'
  )) NOT VALID;

-- Selección explícita: nunca devuelve fcm_token, auth.users ni contraseñas.
-- RPC de solo lectura para Administrador activo: recibe desplazamiento y tamaño
-- de página, valida sus límites y devuelve los campos públicos del perfil.
-- Ordena por nombre/UUID para paginar de forma estable; no devuelve contraseñas,
-- tokens FCM ni información de auth.users.
CREATE OR REPLACE FUNCTION public.listar_usuarios_hu020(p_desde INTEGER DEFAULT 0,p_limite INTEGER DEFAULT 200)
RETURNS TABLE(id UUID,nombre_usuario TEXT,nombres TEXT,apellidos TEXT,nombre TEXT,email TEXT,
  cargo TEXT,correo_drive TEXT,rol TEXT,areas_asignadas TEXT[],activo BOOLEAN,
  created_at TIMESTAMPTZ,updated_at TIMESTAMPTZ)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
    RAISE EXCEPTION 'Solo Administrador puede consultar la gestión de usuarios.' USING ERRCODE='42501';
  END IF;
  IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite<1 OR p_limite>500 THEN
    RAISE EXCEPTION 'Paginación inválida.';
  END IF;
  RETURN QUERY SELECT p.id,p.nombre_usuario,p.nombres,p.apellidos,p.nombre,p.email,
    p.cargo,p.correo_drive,p.rol,p.areas_asignadas,p.activo,p.created_at,p.updated_at
    FROM public.profiles p ORDER BY lower(p.nombre),p.id OFFSET p_desde LIMIT p_limite;
END;
$$;
REVOKE ALL ON FUNCTION public.listar_usuarios_hu020(INTEGER,INTEGER) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.listar_usuarios_hu020(INTEGER,INTEGER) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;



-- ============================================================================
-- 20. HU-020/HU-021/HU-022: HABILITACION, ALTA Y EDICION DE USUARIOS
-- Sincronizado con migracion_hu021_hu022_gestion_usuarios_2026_10_22.sql.
-- La Edge Function crear-usuario (supabase/functions) se despliega aparte.
-- ============================================================================
-- HU-020 (habilitación), HU-021 (crear usuario) y HU-022 (editar usuario).
-- Ejecutar después de migracion_hu020_estructura_usuarios_2026_10_15.sql.
-- No crea cuentas de Supabase Auth: eso lo hace la Edge Function `crear-usuario`,
-- que usa la clave service-role en el servidor (nunca dentro de Flutter).
BEGIN;

-- Validación y normalización ÚNICA de los datos de perfil. La reutilizan la
-- edición (administrar_usuario_hu020) y el alta (registrar_perfil_usuario_hu021),
-- de modo que ambas operaciones aplican exactamente las mismas reglas.
-- Recibe el JSON enviado por la app y, opcionalmente, el UUID del perfil que se
-- edita (para excluirlo de las comprobaciones de unicidad). Devuelve el JSON
-- normalizado o lanza una excepción con un mensaje apto para mostrar al usuario.
CREATE OR REPLACE FUNCTION public.hu021_normalizar_perfil(p_datos JSONB, p_id UUID DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  v_nombres TEXT; v_apellidos TEXT; v_usuario TEXT; v_cargo TEXT; v_drive TEXT; v_rol TEXT;
  v_token TEXT; v_codigo TEXT; v_areas TEXT[] := '{}';
BEGIN
  IF p_datos IS NULL OR jsonb_typeof(p_datos) <> 'object' THEN
    RAISE EXCEPTION 'Datos de usuario inválidos.';
  END IF;

  v_nombres   := regexp_replace(btrim(COALESCE(p_datos->>'nombres', '')), '\s+', ' ', 'g');
  v_apellidos := regexp_replace(btrim(COALESCE(p_datos->>'apellidos', '')), '\s+', ' ', 'g');
  IF length(v_nombres) < 2 OR length(v_nombres) > 80 THEN
    RAISE EXCEPTION 'Escribe los nombres (2 a 80 caracteres).';
  END IF;
  IF length(v_apellidos) < 2 OR length(v_apellidos) > 80 THEN
    RAISE EXCEPTION 'Escribe los apellidos (2 a 80 caracteres).';
  END IF;

  v_usuario := btrim(COALESCE(p_datos->>'nombre_usuario', ''));
  IF v_usuario !~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,31}$' OR v_usuario !~ '[A-Za-z]' THEN
    RAISE EXCEPTION 'El nombre de usuario debe tener 3 a 32 caracteres e incluir al menos una letra. Se permiten letras, números, punto, guion o guion bajo.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles
             WHERE lower(btrim(nombre_usuario)) = lower(v_usuario) AND id IS DISTINCT FROM p_id) THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END IF;

  v_cargo := NULLIF(btrim(COALESCE(p_datos->>'cargo', '')), '');
  IF v_cargo IS NOT NULL AND length(v_cargo) > 80 THEN
    RAISE EXCEPTION 'El cargo no puede superar 80 caracteres.';
  END IF;

  v_drive := NULLIF(lower(btrim(COALESCE(p_datos->>'correo_drive', ''))), '');
  IF v_drive IS NOT NULL AND v_drive !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
    RAISE EXCEPTION 'El correo de Drive no tiene un formato válido.';
  END IF;

  v_rol := p_datos->>'rol';
  IF v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','JEFATURA_FARMACIA','FARMACIA','ALMACEN','ENFERMERIA') THEN
    RAISE EXCEPTION 'Selecciona un rol válido.';
  END IF;

  IF jsonb_typeof(p_datos->'areas') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Las áreas asignadas deben enviarse como una lista.';
  END IF;
  -- Cada área se guarda con su alias operativo (areas.codigo). Una asignación
  -- histórica desconocida solo se conserva si el usuario ya la tenía.
  FOR v_token IN SELECT DISTINCT btrim(x) FROM jsonb_array_elements_text(p_datos->'areas') AS t(x) LOOP
    v_codigo := NULL;
    SELECT a.codigo INTO v_codigo FROM public.areas a
      WHERE upper(a.codigo) = upper(v_token) OR upper(a.codigo_interno) = upper(v_token)
         OR lower(a.nombre) = lower(v_token)
      ORDER BY a.id LIMIT 1;
    IF v_codigo IS NOT NULL THEN
      v_areas := v_areas || v_codigo;
    ELSIF EXISTS (SELECT 1 FROM public.profiles WHERE id = p_id AND v_token = ANY(areas_asignadas)) THEN
      v_areas := v_areas || v_token;
    ELSE
      RAISE EXCEPTION 'Área desconocida: %', v_token;
    END IF;
  END LOOP;

  -- Regla de asignación: solo Enfermería/Técnico selecciona áreas clínicas.
  v_areas := ARRAY(SELECT DISTINCT unnest(v_areas) ORDER BY 1);
  IF v_rol = 'ENFERMERIA' THEN
    IF EXISTS (
      SELECT 1 FROM unnest(v_areas) AS asignada(codigo)
      LEFT JOIN public.areas a ON a.codigo = asignada.codigo
      WHERE upper(translate(btrim(asignada.codigo),'ÁÉÍÓÚáéíóú','AEIOUaeiou'))
              ~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
         OR upper(translate(btrim(COALESCE(a.nombre,'')),'ÁÉÍÓÚáéíóú','AEIOUaeiou'))
              ~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
    ) THEN
      RAISE EXCEPTION 'Enfermería/Técnico solo puede asignarse a áreas clínicas, no a Farmacia, Almacén o Jefatura.';
    END IF;
  ELSIF v_rol = 'ADMINISTRADOR' THEN
    IF cardinality(v_areas) <> 0 THEN
      RAISE EXCEPTION 'Administrador tiene acceso global por su rol y no requiere áreas asignadas.';
    END IF;
  ELSE
    v_codigo := CASE WHEN v_rol = 'ALMACEN' THEN 'ALMACEN' ELSE 'FARMACIA' END;
    IF cardinality(v_areas) <> 1 OR v_areas[1] IS DISTINCT FROM v_codigo THEN
      RAISE EXCEPTION 'El rol % debe estar asignado únicamente al área %.', v_rol, v_codigo;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'nombres', v_nombres, 'apellidos', v_apellidos,
    'nombre', v_nombres || ' ' || v_apellidos,
    'nombre_usuario', v_usuario, 'cargo', v_cargo, 'correo_drive', v_drive,
    'rol', v_rol, 'areas', to_jsonb(ARRAY(SELECT DISTINCT unnest(v_areas) ORDER BY 1)));
END;
$$;
REVOKE ALL ON FUNCTION public.hu021_normalizar_perfil(JSONB, UUID) FROM PUBLIC, anon, authenticated;

-- Edición y habilitación de usuarios (HU-020 / HU-022). Solo Administrador activo.
-- p_accion: EDITAR (usa p_datos con los campos del perfil) o ESTADO (p_datos.activo).
-- Reglas de seguridad: no se puede deshabilitar ni quitar el rol a la propia cuenta
-- y siempre debe quedar al menos un Administrador activo. El correo no se edita aquí
-- porque pertenece a Supabase Auth. Registra el antes/después sin tokens FCM.
CREATE OR REPLACE FUNCTION public.administrar_usuario_hu020(
  p_accion TEXT, p_id UUID, p_datos JSONB DEFAULT '{}'::JSONB
) RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_antes public.profiles%ROWTYPE; v_normal JSONB; v_despues JSONB; v_activo BOOLEAN;
  v_pierde_admin BOOLEAN;
BEGIN
  IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
    RAISE EXCEPTION 'Solo Administrador puede gestionar usuarios.' USING ERRCODE = '42501';
  END IF;
  IF p_accion IS NULL OR p_accion NOT IN ('EDITAR','ESTADO') OR p_id IS NULL THEN
    RAISE EXCEPTION 'Operación de usuario inválida.';
  END IF;
  -- Serializa los cambios para que dos administradores no dejen el sistema sin ninguno activo.
  PERFORM pg_advisory_xact_lock(12020, 2);
  SELECT * INTO v_antes FROM public.profiles WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El usuario ya no existe.'; END IF;

  IF p_accion = 'ESTADO' THEN
    IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN
      RAISE EXCEPTION 'Estado inválido.';
    END IF;
    v_activo := (p_datos->>'activo')::BOOLEAN;
    v_pierde_admin := NOT v_activo;
  ELSE
    v_normal := public.hu021_normalizar_perfil(p_datos, p_id);
    v_pierde_admin := (v_normal->>'rol') <> 'ADMINISTRADOR';
    IF p_id = auth.uid() AND (v_normal->>'rol') <> v_antes.rol THEN
      RAISE EXCEPTION 'No puedes cambiar el rol de tu propia cuenta.';
    END IF;
  END IF;

  IF p_accion = 'ESTADO' AND NOT v_activo AND p_id = auth.uid() THEN
    RAISE EXCEPTION 'No puedes deshabilitar tu propia cuenta.';
  END IF;
  IF v_pierde_admin AND v_antes.rol = 'ADMINISTRADOR' AND v_antes.activo AND NOT EXISTS (
       SELECT 1 FROM public.profiles WHERE rol = 'ADMINISTRADOR' AND activo AND id <> p_id) THEN
    RAISE EXCEPTION 'Debe quedar al menos un Administrador activo.';
  END IF;

  BEGIN
    IF p_accion = 'ESTADO' THEN
      UPDATE public.profiles SET activo = v_activo, updated_at = now() WHERE id = p_id;
    ELSE
      UPDATE public.profiles SET
        nombres = v_normal->>'nombres', apellidos = v_normal->>'apellidos',
        nombre = v_normal->>'nombre', nombre_usuario = v_normal->>'nombre_usuario',
        cargo = v_normal->>'cargo', correo_drive = v_normal->>'correo_drive',
        rol = v_normal->>'rol',
        areas_asignadas = ARRAY(SELECT jsonb_array_elements_text(v_normal->'areas')),
        updated_at = now()
      WHERE id = p_id;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END;

  SELECT to_jsonb(p.*) - 'fcm_token' INTO v_despues FROM public.profiles p WHERE p.id = p_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_anterior, estado_nuevo, descripcion)
  VALUES('USUARIO_' || p_accion, p_id, 'profiles', auth.uid(),
    to_jsonb(v_antes) - 'fcm_token', v_despues, 'Administración de usuario: ' || p_accion);
  RETURN p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.administrar_usuario_hu020(TEXT, UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.administrar_usuario_hu020(TEXT, UUID, JSONB) TO authenticated;

-- Completa y activa el perfil de una cuenta recién creada en Supabase Auth (HU-021).
-- SOLO la Edge Function `crear-usuario` puede llamarla (rol service_role): la función
-- recibe el UUID del administrador que solicita el alta y lo vuelve a validar.
-- El perfil lo crea handle_new_user con activo = false; esta función solo acepta
-- perfiles en ese estado para que no pueda reutilizarse sobre usuarios existentes.
CREATE OR REPLACE FUNCTION public.registrar_perfil_usuario_hu021(
  p_admin_id UUID, p_id UUID, p_datos JSONB
) RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_normal JSONB; v_despues JSONB;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles
                 WHERE id = p_admin_id AND rol = 'ADMINISTRADOR' AND activo) THEN
    RAISE EXCEPTION 'Solo Administrador puede crear usuarios.' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(12020, 2);
  v_normal := public.hu021_normalizar_perfil(p_datos, p_id);
  BEGIN
    UPDATE public.profiles SET
      nombres = v_normal->>'nombres', apellidos = v_normal->>'apellidos',
      nombre = v_normal->>'nombre', nombre_usuario = v_normal->>'nombre_usuario',
      cargo = v_normal->>'cargo', correo_drive = v_normal->>'correo_drive',
      rol = v_normal->>'rol',
      areas_asignadas = ARRAY(SELECT jsonb_array_elements_text(v_normal->'areas')),
      activo = true, updated_at = now()
    WHERE id = p_id AND activo = false;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró el perfil pendiente de la nueva cuenta.'; END IF;

  SELECT to_jsonb(p.*) - 'fcm_token' INTO v_despues FROM public.profiles p WHERE p.id = p_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_nuevo, descripcion)
  VALUES('USUARIO_CREAR', p_id, 'profiles', p_admin_id, v_despues, 'Alta de usuario');
  RETURN p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.registrar_perfil_usuario_hu021(UUID, UUID, JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_perfil_usuario_hu021(UUID, UUID, JSONB) TO service_role;

-- ============================================================================
-- SPRINT 5 · SEMANA 2: KITS QUIRÚRGICOS Y PLANTILLAS CLÍNICAS (HU-017, HU-018, HU-019)
-- Responsable: David Anampa
-- ============================================================================
ALTER TABLE public.kits 
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now());

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint 
        WHERE conname = 'uq_kit_medicamento' AND conrelid = 'public.kit_items'::regclass
    ) THEN
        ALTER TABLE public.kit_items 
            ADD CONSTRAINT uq_kit_medicamento UNIQUE (kit_id, medicamento_id);
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_kits_area_destino ON public.kits(area_destino);
CREATE INDEX IF NOT EXISTS idx_kits_activo ON public.kits(activo);
CREATE INDEX IF NOT EXISTS idx_kit_items_kit_id ON public.kit_items(kit_id);
CREATE INDEX IF NOT EXISTS idx_kit_items_medicamento_id ON public.kit_items(medicamento_id);

CREATE OR REPLACE FUNCTION public.listar_kits_hu017(
    p_area TEXT DEFAULT NULL,
    p_solo_activos BOOLEAN DEFAULT NULL
)
RETURNS TABLE (
    id UUID,
    nombre TEXT,
    descripcion TEXT,
    area_destino TEXT,
    area_nombre TEXT,
    area_codigo_interno TEXT,
    activo BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    total_items BIGINT,
    items JSONB
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_rol TEXT;
    v_areas_usuario TEXT[];
BEGIN
    v_rol := public.sitra_rol_actual();
    IF v_rol IS NULL THEN
        RAISE EXCEPTION 'Usuario no autenticado o sin rol asignado.' USING ERRCODE = '42501';
    END IF;

    IF v_rol = 'ENFERMERIA' THEN
        SELECT COALESCE(p.areas_asignadas, '{}') INTO v_areas_usuario
        FROM public.profiles p WHERE p.id = auth.uid();
    END IF;

    RETURN QUERY
    SELECT 
        k.id,
        k.nombre,
        k.descripcion,
        k.area_destino,
        COALESCE(a.nombre, k.area_destino) AS area_nombre,
        COALESCE(a.codigo_interno, k.area_destino) AS area_codigo_interno,
        k.activo,
        k.created_at,
        k.updated_at,
        COUNT(ki.id)::BIGINT AS total_items,
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', ki.id,
                    'medicamento_id', ki.medicamento_id,
                    'nombre_comercial', m.nombre_comercial,
                    'principio_activo', m.principio_activo,
                    'presentacion', m.presentacion,
                    'laboratorio', m.laboratorio,
                    'cantidad', ki.cantidad
                ) ORDER BY m.nombre_comercial ASC
            ) FILTER (WHERE ki.id IS NOT NULL),
            '[]'::JSONB
        ) AS items
    FROM public.kits k
    LEFT JOIN public.areas a ON (a.codigo = k.area_destino)
    LEFT JOIN public.kit_items ki ON (ki.kit_id = k.id)
    LEFT JOIN public.medicamentos m ON (m.id = ki.medicamento_id)
    WHERE 
        (p_area IS NULL OR k.area_destino = p_area OR a.codigo_interno = p_area)
        AND (p_solo_activos IS NULL OR k.activo = p_solo_activos)
        AND (
            v_rol IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
            OR (v_rol = 'ENFERMERIA' AND k.area_destino = ANY(v_areas_usuario))
        )
    GROUP BY k.id, k.nombre, k.descripcion, k.area_destino, a.nombre, a.codigo_interno, k.activo, k.created_at, k.updated_at
    ORDER BY k.activo DESC, k.nombre ASC;
END;
$$;

REVOKE ALL ON FUNCTION public.listar_kits_hu017(TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.listar_kits_hu017(TEXT, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.administrar_kit_hu018(
    p_accion TEXT,
    p_id UUID DEFAULT NULL,
    p_datos JSONB DEFAULT '{}'::JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_rol TEXT;
    v_uid UUID;
    v_id UUID := p_id;
    v_nombre TEXT;
    v_descripcion TEXT;
    v_area TEXT;
    v_activo BOOLEAN;
    v_items JSONB;
    v_item JSONB;
    v_med_id UUID;
    v_cantidad INT;
    v_med_ids UUID[] := '{}';
    v_antes JSONB := NULL;
    v_despues JSONB := NULL;
    v_kit_actual public.kits%ROWTYPE;
BEGIN
    v_rol := public.sitra_rol_actual();
    v_uid := auth.uid();

    IF v_rol NOT IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA') THEN
        RAISE EXCEPTION 'No tienes permisos para administrar plantillas de kits (Rol: %).', COALESCE(v_rol, 'Sin Rol')
            USING ERRCODE = '42501';
    END IF;

    IF p_accion IS NULL OR p_accion NOT IN ('GUARDAR', 'ESTADO', 'ELIMINAR') THEN
        RAISE EXCEPTION 'Acción no válida: %. Use GUARDAR, ESTADO o ELIMINAR.', p_accion;
    END IF;

    IF p_accion = 'ESTADO' THEN
        IF p_id IS NULL THEN
            RAISE EXCEPTION 'Se requiere el ID del kit para cambiar su estado.';
        END IF;

        IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN
            RAISE EXCEPTION 'El estado activo debe ser un valor booleano.';
        END IF;

        v_activo := (p_datos->>'activo')::BOOLEAN;

        SELECT * INTO v_kit_actual FROM public.kits WHERE id = p_id FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'El kit indicado no existe.';
        END IF;

        v_antes := to_jsonb(v_kit_actual);

        UPDATE public.kits
        SET activo = v_activo,
            updated_at = timezone('utc'::text, now())
        WHERE id = p_id
        RETURNING to_jsonb(kits.*) INTO v_despues;

        INSERT INTO public.auditoria_trazabilidad(
            tipo_evento, entidad_referencia_id, tabla_referencia, usuario_id,
            estado_anterior, estado_nuevo, descripcion
        ) VALUES (
            'KIT_ESTADO', p_id, 'kits', v_uid,
            v_antes, v_despues,
            CASE WHEN v_activo THEN 'Kit habilitado para dispensación: ' || v_kit_actual.nombre
                 ELSE 'Kit deshabilitado para dispensación (conserva historial): ' || v_kit_actual.nombre
            END
        );

        RETURN p_id;
    END IF;

    IF p_accion = 'ELIMINAR' THEN
        IF p_id IS NULL THEN
            RAISE EXCEPTION 'Se requiere el ID del kit para eliminar.';
        END IF;

        SELECT * INTO v_kit_actual FROM public.kits WHERE id = p_id FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'El kit indicado no existe.';
        END IF;

        IF EXISTS (SELECT 1 FROM public.dispensaciones WHERE kit_id = p_id) THEN
            RAISE EXCEPTION 'El kit tiene fichas y dispensaciones históricas asociadas. No se puede eliminar físicamente; desactívalo para conservarlo en el historial clínico.';
        END IF;

        v_antes := to_jsonb(v_kit_actual);

        DELETE FROM public.kits WHERE id = p_id;

        INSERT INTO public.auditoria_trazabilidad(
            tipo_evento, entidad_referencia_id, tabla_referencia, usuario_id,
            estado_anterior, estado_nuevo, descripcion
        ) VALUES (
            'KIT_ELIMINADO', p_id, 'kits', v_uid,
            v_antes, NULL,
            'Kit borrador eliminado sin usos históricos: ' || v_kit_actual.nombre
        );

        RETURN p_id;
    END IF;

    IF p_accion = 'GUARDAR' THEN
        v_nombre := regexp_replace(btrim(COALESCE(p_datos->>'nombre', '')), '\s+', ' ', 'g');
        IF length(v_nombre) < 3 OR length(v_nombre) > 120 THEN
            RAISE EXCEPTION 'El nombre del kit debe tener entre 3 y 120 caracteres.';
        END IF;

        v_descripcion := NULLIF(btrim(COALESCE(p_datos->>'descripcion', '')), '');
        IF v_descripcion IS NOT NULL AND length(v_descripcion) > 300 THEN
            RAISE EXCEPTION 'La descripción no puede exceder los 300 caracteres.';
        END IF;

        v_area := upper(btrim(COALESCE(p_datos->>'area_destino', '')));
        IF v_area = '' THEN
            RAISE EXCEPTION 'Debe seleccionar el área de destino para el kit.';
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM public.areas 
            WHERE (codigo = v_area OR codigo_interno = v_area) AND activo = true
        ) THEN
            RAISE EXCEPTION 'El área destino % no existe o se encuentra inactiva.', v_area;
        END IF;

        SELECT codigo INTO v_area FROM public.areas 
        WHERE (codigo = v_area OR codigo_interno = v_area) LIMIT 1;

        IF EXISTS (
            SELECT 1 FROM public.kits 
            WHERE lower(btrim(nombre)) = lower(v_nombre)
              AND area_destino = v_area
              AND id IS DISTINCT FROM p_id
        ) THEN
            RAISE EXCEPTION 'Ya existe un kit con el nombre "%" registrado para el área %.', v_nombre, v_area;
        END IF;

        v_items := p_datos->'items';
        IF v_items IS NULL OR jsonb_typeof(v_items) IS DISTINCT FROM 'array' OR jsonb_array_length(v_items) = 0 THEN
            RAISE EXCEPTION 'El kit debe contener al menos un medicamento o insumo con su cantidad.';
        END IF;

        FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
            v_med_id := (v_item->>'medicamento_id')::UUID;
            v_cantidad := COALESCE((v_item->>'cantidad')::INT, 0);

            IF v_med_id IS NULL THEN
                RAISE EXCEPTION 'Cada ítem del kit debe especificar un medicamento válido.';
            END IF;

            IF v_cantidad <= 0 THEN
                RAISE EXCEPTION 'La cantidad para cada insumo del kit debe ser mayor a 0.';
            END IF;

            IF NOT EXISTS (SELECT 1 FROM public.medicamentos WHERE id = v_med_id AND activo = true) THEN
                RAISE EXCEPTION 'Uno de los medicamentos seleccionados no existe o está inactivo en el catálogo maestro.';
            END IF;

            IF v_med_id = ANY(v_med_ids) THEN
                RAISE EXCEPTION 'No se puede repetir el mismo medicamento más de una vez en el kit. Ajuste la cantidad en una sola fila.';
            END IF;

            v_med_ids := v_med_ids || v_med_id;
        END LOOP;

        IF p_id IS NULL THEN
            v_id := gen_random_uuid();
            INSERT INTO public.kits (id, nombre, descripcion, area_destino, activo, created_at, updated_at)
            VALUES (v_id, v_nombre, v_descripcion, v_area, true, timezone('utc'::text, now()), timezone('utc'::text, now()))
            RETURNING to_jsonb(kits.*) INTO v_despues;

            FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
                INSERT INTO public.kit_items (kit_id, medicamento_id, cantidad)
                VALUES (v_id, (v_item->>'medicamento_id')::UUID, (v_item->>'cantidad')::INT);
            END LOOP;

            INSERT INTO public.auditoria_trazabilidad(
                tipo_evento, entidad_referencia_id, tabla_referencia, usuario_id,
                estado_anterior, estado_nuevo, descripcion
            ) VALUES (
                'KIT_CREADO', v_id, 'kits', v_uid,
                NULL, v_despues || jsonb_build_object('items', v_items),
                'Creación de kit prearmado: ' || v_nombre || ' para ' || v_area
            );

        ELSE
            SELECT * INTO v_kit_actual FROM public.kits WHERE id = p_id FOR UPDATE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'El kit que intenta editar no existe.';
            END IF;

            SELECT to_jsonb(v_kit_actual) || jsonb_build_object(
                'items', (SELECT COALESCE(jsonb_agg(to_jsonb(ki.*)), '[]'::JSONB) FROM public.kit_items ki WHERE ki.kit_id = p_id)
            ) INTO v_antes;

            UPDATE public.kits
            SET nombre = v_nombre,
                descripcion = v_descripcion,
                area_destino = v_area,
                updated_at = timezone('utc'::text, now())
            WHERE id = p_id
            RETURNING to_jsonb(kits.*) INTO v_despues;

            DELETE FROM public.kit_items WHERE kit_id = p_id;

            FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
                INSERT INTO public.kit_items (kit_id, medicamento_id, cantidad)
                VALUES (p_id, (v_item->>'medicamento_id')::UUID, (v_item->>'cantidad')::INT);
            END LOOP;

            INSERT INTO public.auditoria_trazabilidad(
                tipo_evento, entidad_referencia_id, tabla_referencia, usuario_id,
                estado_anterior, estado_nuevo, descripcion
            ) VALUES (
                'KIT_ACTUALIZADO', p_id, 'kits', v_uid,
                v_antes, v_despues || jsonb_build_object('items', v_items),
                'Actualización de plantilla de kit: ' || v_nombre || ' (preserva historial de fichas)'
            );
        END IF;

        RETURN v_id;
    END IF;

    RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.administrar_kit_hu018(TEXT, UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.administrar_kit_hu018(TEXT, UUID, JSONB) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- 22. Correo único de usuarios (25 de octubre de 2026).
-- HU-020/HU-021/HU-022: un único correo para acceso y futura vinculación con Drive.
-- Aplicar DESPUÉS de las migraciones HU-020 y HU-021/HU-022 del 15 y 22 de octubre.
-- No modifica correos de Auth. Conserva correo_drive como columna heredada sin
-- utilizarla ni borrar sus valores; la aplicación usa exclusivamente profiles.email.
-- La autorización de Google y la carpeta de destino corresponden a HU-027.
-- HU-020 (habilitación), HU-021 (crear usuario) y HU-022 (editar usuario).
-- Ejecutar después de migracion_hu020_estructura_usuarios_2026_10_15.sql.
-- No crea cuentas de Supabase Auth: eso lo hace la Edge Function `crear-usuario`,
-- que usa la clave service-role en el servidor (nunca dentro de Flutter).
BEGIN;

-- Cambia el contrato de lectura; DROP sin CASCADE conserva la seguridad ante dependencias.
DROP FUNCTION IF EXISTS public.listar_usuarios_hu020(INTEGER,INTEGER);
CREATE OR REPLACE FUNCTION public.listar_usuarios_hu020(p_desde INTEGER DEFAULT 0,p_limite INTEGER DEFAULT 200)
RETURNS TABLE(id UUID,nombre_usuario TEXT,nombres TEXT,apellidos TEXT,nombre TEXT,email TEXT,
  cargo TEXT,rol TEXT,areas_asignadas TEXT[],activo BOOLEAN,
  created_at TIMESTAMPTZ,updated_at TIMESTAMPTZ)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
    RAISE EXCEPTION 'Solo Administrador puede consultar la gestión de usuarios.' USING ERRCODE='42501';
  END IF;
  IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite<1 OR p_limite>500 THEN
    RAISE EXCEPTION 'Paginación inválida.';
  END IF;
  RETURN QUERY SELECT p.id,p.nombre_usuario,p.nombres,p.apellidos,p.nombre,p.email,
    p.cargo,p.rol,p.areas_asignadas,p.activo,p.created_at,p.updated_at
    FROM public.profiles p ORDER BY lower(p.nombre),p.id OFFSET p_desde LIMIT p_limite;
END;
$$;
REVOKE ALL ON FUNCTION public.listar_usuarios_hu020(INTEGER,INTEGER) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.listar_usuarios_hu020(INTEGER,INTEGER) TO authenticated;



-- Validación y normalización ÚNICA de los datos de perfil. La reutilizan la
-- edición (administrar_usuario_hu020) y el alta (registrar_perfil_usuario_hu021),
-- de modo que ambas operaciones aplican exactamente las mismas reglas.
-- Recibe el JSON enviado por la app y, opcionalmente, el UUID del perfil que se
-- edita (para excluirlo de las comprobaciones de unicidad). Devuelve el JSON
-- normalizado o lanza una excepción con un mensaje apto para mostrar al usuario.
CREATE OR REPLACE FUNCTION public.hu021_normalizar_perfil(p_datos JSONB, p_id UUID DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  v_nombres TEXT; v_apellidos TEXT; v_usuario TEXT; v_cargo TEXT; v_rol TEXT;
  v_token TEXT; v_codigo TEXT; v_areas TEXT[] := '{}';
BEGIN
  IF p_datos IS NULL OR jsonb_typeof(p_datos) <> 'object' THEN
    RAISE EXCEPTION 'Datos de usuario inválidos.';
  END IF;

  v_nombres   := regexp_replace(btrim(COALESCE(p_datos->>'nombres', '')), '\s+', ' ', 'g');
  v_apellidos := regexp_replace(btrim(COALESCE(p_datos->>'apellidos', '')), '\s+', ' ', 'g');
  IF length(v_nombres) < 2 OR length(v_nombres) > 80 THEN
    RAISE EXCEPTION 'Escribe los nombres (2 a 80 caracteres).';
  END IF;
  IF length(v_apellidos) < 2 OR length(v_apellidos) > 80 THEN
    RAISE EXCEPTION 'Escribe los apellidos (2 a 80 caracteres).';
  END IF;

  v_usuario := btrim(COALESCE(p_datos->>'nombre_usuario', ''));
  IF v_usuario !~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,31}$' OR v_usuario !~ '[A-Za-z]' THEN
    RAISE EXCEPTION 'El nombre de usuario debe tener 3 a 32 caracteres e incluir al menos una letra. Se permiten letras, números, punto, guion o guion bajo.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles
             WHERE lower(btrim(nombre_usuario)) = lower(v_usuario) AND id IS DISTINCT FROM p_id) THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END IF;

  v_cargo := NULLIF(btrim(COALESCE(p_datos->>'cargo', '')), '');
  IF v_cargo IS NOT NULL AND length(v_cargo) > 80 THEN
    RAISE EXCEPTION 'El cargo no puede superar 80 caracteres.';
  END IF;

  v_rol := p_datos->>'rol';
  IF v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','JEFATURA_FARMACIA','FARMACIA','ALMACEN','ENFERMERIA') THEN
    RAISE EXCEPTION 'Selecciona un rol válido.';
  END IF;

  IF jsonb_typeof(p_datos->'areas') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Las áreas asignadas deben enviarse como una lista.';
  END IF;
  -- Cada área se guarda con su alias operativo (areas.codigo). Una asignación
  -- histórica desconocida solo se conserva si el usuario ya la tenía.
  FOR v_token IN SELECT DISTINCT btrim(x) FROM jsonb_array_elements_text(p_datos->'areas') AS t(x) LOOP
    v_codigo := NULL;
    SELECT a.codigo INTO v_codigo FROM public.areas a
      WHERE upper(a.codigo) = upper(v_token) OR upper(a.codigo_interno) = upper(v_token)
         OR lower(a.nombre) = lower(v_token)
      ORDER BY a.id LIMIT 1;
    IF v_codigo IS NOT NULL THEN
      v_areas := v_areas || v_codigo;
    ELSIF EXISTS (SELECT 1 FROM public.profiles WHERE id = p_id AND v_token = ANY(areas_asignadas)) THEN
      v_areas := v_areas || v_token;
    ELSE
      RAISE EXCEPTION 'Área desconocida: %', v_token;
    END IF;
  END LOOP;

  -- Regla de asignación: solo Enfermería/Técnico selecciona áreas clínicas.
  v_areas := ARRAY(SELECT DISTINCT unnest(v_areas) ORDER BY 1);
  IF v_rol = 'ENFERMERIA' THEN
    IF EXISTS (
      SELECT 1 FROM unnest(v_areas) AS asignada(codigo)
      LEFT JOIN public.areas a ON a.codigo = asignada.codigo
      WHERE upper(translate(btrim(asignada.codigo),'ÁÉÍÓÚáéíóú','AEIOUaeiou'))
              ~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
         OR upper(translate(btrim(COALESCE(a.nombre,'')),'ÁÉÍÓÚáéíóú','AEIOUaeiou'))
              ~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
    ) THEN
      RAISE EXCEPTION 'Enfermería/Técnico solo puede asignarse a áreas clínicas, no a Farmacia, Almacén o Jefatura.';
    END IF;
  ELSIF v_rol = 'ADMINISTRADOR' THEN
    IF cardinality(v_areas) <> 0 THEN
      RAISE EXCEPTION 'Administrador tiene acceso global por su rol y no requiere áreas asignadas.';
    END IF;
  ELSE
    v_codigo := CASE WHEN v_rol = 'ALMACEN' THEN 'ALMACEN' ELSE 'FARMACIA' END;
    IF cardinality(v_areas) <> 1 OR v_areas[1] IS DISTINCT FROM v_codigo THEN
      RAISE EXCEPTION 'El rol % debe estar asignado únicamente al área %.', v_rol, v_codigo;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'nombres', v_nombres, 'apellidos', v_apellidos,
    'nombre', v_nombres || ' ' || v_apellidos,
    'nombre_usuario', v_usuario, 'cargo', v_cargo,
    'rol', v_rol, 'areas', to_jsonb(ARRAY(SELECT DISTINCT unnest(v_areas) ORDER BY 1)));
END;
$$;
REVOKE ALL ON FUNCTION public.hu021_normalizar_perfil(JSONB, UUID) FROM PUBLIC, anon, authenticated;

-- Edición y habilitación de usuarios (HU-020 / HU-022). Solo Administrador activo.
-- p_accion: EDITAR (usa p_datos con los campos del perfil) o ESTADO (p_datos.activo).
-- Reglas de seguridad: no se puede deshabilitar ni quitar el rol a la propia cuenta
-- y siempre debe quedar al menos un Administrador activo. El correo no se edita aquí
-- porque pertenece a Supabase Auth. Registra el antes/después sin tokens FCM.
CREATE OR REPLACE FUNCTION public.administrar_usuario_hu020(
  p_accion TEXT, p_id UUID, p_datos JSONB DEFAULT '{}'::JSONB
) RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_antes public.profiles%ROWTYPE; v_normal JSONB; v_despues JSONB; v_activo BOOLEAN;
  v_pierde_admin BOOLEAN;
BEGIN
  IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
    RAISE EXCEPTION 'Solo Administrador puede gestionar usuarios.' USING ERRCODE = '42501';
  END IF;
  IF p_accion IS NULL OR p_accion NOT IN ('EDITAR','ESTADO') OR p_id IS NULL THEN
    RAISE EXCEPTION 'Operación de usuario inválida.';
  END IF;
  -- Serializa los cambios para que dos administradores no dejen el sistema sin ninguno activo.
  PERFORM pg_advisory_xact_lock(12020, 2);
  SELECT * INTO v_antes FROM public.profiles WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El usuario ya no existe.'; END IF;

  IF p_accion = 'ESTADO' THEN
    IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN
      RAISE EXCEPTION 'Estado inválido.';
    END IF;
    v_activo := (p_datos->>'activo')::BOOLEAN;
    v_pierde_admin := NOT v_activo;
  ELSE
    v_normal := public.hu021_normalizar_perfil(p_datos, p_id);
    v_pierde_admin := (v_normal->>'rol') <> 'ADMINISTRADOR';
    IF p_id = auth.uid() AND (v_normal->>'rol') <> v_antes.rol THEN
      RAISE EXCEPTION 'No puedes cambiar el rol de tu propia cuenta.';
    END IF;
  END IF;

  IF p_accion = 'ESTADO' AND NOT v_activo AND p_id = auth.uid() THEN
    RAISE EXCEPTION 'No puedes deshabilitar tu propia cuenta.';
  END IF;
  IF v_pierde_admin AND v_antes.rol = 'ADMINISTRADOR' AND v_antes.activo AND NOT EXISTS (
       SELECT 1 FROM public.profiles WHERE rol = 'ADMINISTRADOR' AND activo AND id <> p_id) THEN
    RAISE EXCEPTION 'Debe quedar al menos un Administrador activo.';
  END IF;

  BEGIN
    IF p_accion = 'ESTADO' THEN
      UPDATE public.profiles SET activo = v_activo, updated_at = now() WHERE id = p_id;
    ELSE
      UPDATE public.profiles SET
        nombres = v_normal->>'nombres', apellidos = v_normal->>'apellidos',
        nombre = v_normal->>'nombre', nombre_usuario = v_normal->>'nombre_usuario',
        cargo = v_normal->>'cargo',
        rol = v_normal->>'rol',
        areas_asignadas = ARRAY(SELECT jsonb_array_elements_text(v_normal->'areas')),
        updated_at = now()
      WHERE id = p_id;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END;

  SELECT to_jsonb(p.*) - 'fcm_token' - 'correo_drive' INTO v_despues FROM public.profiles p WHERE p.id = p_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_anterior, estado_nuevo, descripcion)
  VALUES('USUARIO_' || p_accion, p_id, 'profiles', auth.uid(),
    to_jsonb(v_antes) - 'fcm_token' - 'correo_drive', v_despues, 'Administración de usuario: ' || p_accion);
  RETURN p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.administrar_usuario_hu020(TEXT, UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.administrar_usuario_hu020(TEXT, UUID, JSONB) TO authenticated;

-- Completa y activa el perfil de una cuenta recién creada en Supabase Auth (HU-021).
-- SOLO la Edge Function `crear-usuario` puede llamarla (rol service_role): la función
-- recibe el UUID del administrador que solicita el alta y lo vuelve a validar.
-- El perfil lo crea handle_new_user con activo = false; esta función solo acepta
-- perfiles en ese estado para que no pueda reutilizarse sobre usuarios existentes.
CREATE OR REPLACE FUNCTION public.registrar_perfil_usuario_hu021(
  p_admin_id UUID, p_id UUID, p_datos JSONB
) RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_normal JSONB; v_despues JSONB;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles
                 WHERE id = p_admin_id AND rol = 'ADMINISTRADOR' AND activo) THEN
    RAISE EXCEPTION 'Solo Administrador puede crear usuarios.' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(12020, 2);
  v_normal := public.hu021_normalizar_perfil(p_datos, p_id);
  BEGIN
    UPDATE public.profiles SET
      nombres = v_normal->>'nombres', apellidos = v_normal->>'apellidos',
      nombre = v_normal->>'nombre', nombre_usuario = v_normal->>'nombre_usuario',
      cargo = v_normal->>'cargo',
      rol = v_normal->>'rol',
      areas_asignadas = ARRAY(SELECT jsonb_array_elements_text(v_normal->'areas')),
      activo = true, updated_at = now()
    WHERE id = p_id AND activo = false;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró el perfil pendiente de la nueva cuenta.'; END IF;

  SELECT to_jsonb(p.*) - 'fcm_token' - 'correo_drive' INTO v_despues FROM public.profiles p WHERE p.id = p_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_nuevo, descripcion)
  VALUES('USUARIO_CREAR', p_id, 'profiles', p_admin_id, v_despues, 'Alta de usuario');
  RETURN p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.registrar_perfil_usuario_hu021(UUID, UUID, JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_perfil_usuario_hu021(UUID, UUID, JSONB) TO service_role;

NOTIFY pgrst, 'reload schema';
COMMIT;


-- 23. Catálogos profesionales peruanos (25 de octubre de 2026).
-- Catálogos profesionales peruanos y datos opcionales del perfil.
-- 25/10/2026. Independiente de las migraciones HU-020/HU-021 aún pendientes.
-- No crea cuentas, no cambia roles, no agrega profesión ni consejos regionales.
-- Fuentes por fila. Selección de cobertura hospitalaria; no es un padrón de
-- profesionales habilitados ni una certificación de especialidad/colegiatura.
BEGIN;

CREATE TABLE IF NOT EXISTS public.colegios_profesionales (
  codigo TEXT PRIMARY KEY,
  nombre TEXT NOT NULL,
  fuente_url TEXT NOT NULL,
  activo BOOLEAN NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS public.especialidades_profesionales (
  codigo TEXT PRIMARY KEY,
  colegio_codigo TEXT NOT NULL REFERENCES public.colegios_profesionales(codigo) ON DELETE RESTRICT,
  nombre TEXT NOT NULL,
  tipo TEXT NOT NULL CHECK (tipo IN ('ESPECIALIDAD','SUBESPECIALIDAD','AREA_PROFESIONAL')),
  fuente_url TEXT NOT NULL,
  activo BOOLEAN NOT NULL DEFAULT true,
  UNIQUE(codigo,colegio_codigo),
  UNIQUE(colegio_codigo,nombre)
);

INSERT INTO public.colegios_profesionales(codigo,nombre,fuente_url) VALUES
('CMP','Colegio Médico del Perú','https://portal.cmp.org.pe/'),
('CEP','Colegio de Enfermeros del Perú','https://www.cep.org.pe/'),
('CQFP','Colegio Químico Farmacéutico del Perú','https://cqfp.pe/transparencia/'),
('CTMP','Colegio de Tecnólogos Médicos del Perú','https://ctmperu.org.pe/')
ON CONFLICT(codigo) DO NOTHING;

INSERT INTO public.especialidades_profesionales(codigo,colegio_codigo,nombre,tipo,fuente_url) VALUES
('MED-001','CMP','Anestesiología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-002','CMP','Cardiología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-003','CMP','Cirugía de Cabeza, Cuello y Maxilofacial','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-004','CMP','Cirugía General','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-005','CMP','Cirugía Oncológica','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-006','CMP','Cirugía Pediátrica','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-007','CMP','Cirugía Plástica','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-008','CMP','Dermatología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-009','CMP','Endocrinología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-010','CMP','Gastroenterología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-011','CMP','Geriatría','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-012','CMP','Ginecología y Obstetricia','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-013','CMP','Hematología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-014','CMP','Medicina de Emergencias y Desastres','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-015','CMP','Medicina de Enfermedades Infecciosas y Tropicales','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-016','CMP','Medicina Familiar y Comunitaria','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-017','CMP','Medicina Física y de Rehabilitación','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-018','CMP','Medicina Intensiva','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-019','CMP','Medicina Interna','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-020','CMP','Medicina Oncológica','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-021','CMP','Nefrología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-022','CMP','Neonatología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-023','CMP','Neumología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-024','CMP','Neurocirugía','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-025','CMP','Neurología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-026','CMP','Oftalmología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-027','CMP','Ortopedia y Traumatología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-028','CMP','Otorrinolaringología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-029','CMP','Patología Clínica','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-030','CMP','Pediatría','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-031','CMP','Psiquiatría','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-032','CMP','Radiología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-033','CMP','Reumatología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-034','CMP','Urología','ESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-001','CMP','Anestesiología Cardiovascular','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-002','CMP','Cirugía de Retina y Vítreo','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-003','CMP','Cirugía de Tórax Oncológica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-004','CMP','Cirugía Plástica y Reconstructiva','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-005','CMP','Ginecología Oncológica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-006','CMP','Hematología Pediátrica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-007','CMP','Medicina Intensiva Pediátrica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-008','CMP','Neumología Pediátrica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-009','CMP','Neurología Pediátrica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-010','CMP','Oncología Pediátrica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-011','CMP','Radiología Intervencionista','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('MED-SUB-012','CMP','Urología Oncológica','SUBESPECIALIDAD','https://medicina.usmp.edu.pe/posgrado/segunda-especialidad/programas-curriculares-2025/'),
('ENF-001','CEP','Enfermería en Centro Quirúrgico','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('ENF-002','CEP','Enfermería en Salud Mental y Psiquiatría','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('ENF-003','CEP','Enfermería en Emergencia y Desastres','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('ENF-004','CEP','Enfermería en Neonatología','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('ENF-005','CEP','Enfermería en Cardiología','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('ENF-006','CEP','Enfermería en Cirugía Cardiovascular','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('ENF-007','CEP','Enfermería en Cuidados Intensivos','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('ENF-008','CEP','Enfermería en Pediatría','ESPECIALIDAD','https://www.essalud.gob.pe/wp-content/uploads/disp_compl_residet_enfermeria_2023.pdf'),
('FAR-001','CQFP','Farmacia Clínica','ESPECIALIDAD','https://farmacia.unmsm.edu.pe/formacion-academica/posgrado'),
('FAR-002','CQFP','Farmacia Hospitalaria','ESPECIALIDAD','https://farmacia.unmsm.edu.pe/formacion-academica/posgrado'),
('TM-001','CTMP','Radiología','AREA_PROFESIONAL','https://ctmperu.org.pe/areas/'),
('TM-002','CTMP','Optometría','AREA_PROFESIONAL','https://ctmperu.org.pe/areas/'),
('TM-003','CTMP','Terapia de Lenguaje','AREA_PROFESIONAL','https://ctmperu.org.pe/areas/'),
('TM-004','CTMP','Terapia Ocupacional','AREA_PROFESIONAL','https://ctmperu.org.pe/areas/'),
('TM-005','CTMP','Terapia Física y Rehabilitación','AREA_PROFESIONAL','https://ctmperu.org.pe/areas/'),
('TM-006','CTMP','Laboratorio Clínico y Anatomía Patológica','AREA_PROFESIONAL','https://ctmperu.org.pe/areas/'),
('MED-035','CMP','Cirugía de Tórax y Cardiovascular','ESPECIALIDAD','https://www.conareme.org.pe/web/proceso-de-admision-2026.php'),
('MED-036','CMP','Cirugía Cardiovascular','ESPECIALIDAD','https://www.conareme.org.pe/web/proceso-de-admision-2026.php')
ON CONFLICT DO NOTHING;

-- Datos adicionales, sin inferir profesiones o colegiaturas de perfiles existentes.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS colegio_codigo TEXT REFERENCES public.colegios_profesionales(codigo) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS numero_colegiatura TEXT,
  ADD COLUMN IF NOT EXISTS especialidad_codigo TEXT;

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS perfil_colegiatura_completa;
ALTER TABLE public.profiles ADD CONSTRAINT perfil_colegiatura_completa CHECK (
  (colegio_codigo IS NULL AND numero_colegiatura IS NULL AND especialidad_codigo IS NULL)
  OR (colegio_codigo IS NOT NULL AND numero_colegiatura IS NOT NULL
      AND numero_colegiatura ~ '^[0-9]{1,20}$')
);
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS perfil_especialidad_colegio_fkey;
ALTER TABLE public.profiles ADD CONSTRAINT perfil_especialidad_colegio_fkey
  FOREIGN KEY(especialidad_codigo,colegio_codigo)
  REFERENCES public.especialidades_profesionales(codigo,colegio_codigo) ON DELETE RESTRICT;

-- Permite conservar una referencia histórica deshabilitada; rechaza nuevas asignaciones.
CREATE OR REPLACE FUNCTION public.validar_referencias_profesionales()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF NEW.colegio_codigo IS NOT NULL AND
     (TG_OP='INSERT' OR NEW.colegio_codigo IS DISTINCT FROM OLD.colegio_codigo) AND NOT EXISTS (
       SELECT 1 FROM public.colegios_profesionales WHERE codigo=NEW.colegio_codigo AND activo
     ) THEN RAISE EXCEPTION 'El colegio profesional no está habilitado.'; END IF;
  IF NEW.especialidad_codigo IS NOT NULL AND
     (TG_OP='INSERT' OR NEW.especialidad_codigo IS DISTINCT FROM OLD.especialidad_codigo
        OR NEW.colegio_codigo IS DISTINCT FROM OLD.colegio_codigo) AND NOT EXISTS (
       SELECT 1 FROM public.especialidades_profesionales
       WHERE codigo=NEW.especialidad_codigo AND colegio_codigo=NEW.colegio_codigo AND activo
     ) THEN RAISE EXCEPTION 'La especialidad no corresponde al colegio o no está habilitada.'; END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.validar_referencias_profesionales() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS perfil_referencias_profesionales ON public.profiles;
CREATE TRIGGER perfil_referencias_profesionales BEFORE INSERT OR UPDATE OF colegio_codigo,numero_colegiatura,especialidad_codigo
ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.validar_referencias_profesionales();

ALTER TABLE public.colegios_profesionales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.especialidades_profesionales ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS colegios_profesionales_lectura ON public.colegios_profesionales;
CREATE POLICY colegios_profesionales_lectura ON public.colegios_profesionales FOR SELECT TO authenticated
USING (public.sitra_rol_actual() IS NOT NULL);
DROP POLICY IF EXISTS especialidades_profesionales_lectura ON public.especialidades_profesionales;
CREATE POLICY especialidades_profesionales_lectura ON public.especialidades_profesionales FOR SELECT TO authenticated
USING (public.sitra_rol_actual() IS NOT NULL);
REVOKE ALL ON public.colegios_profesionales,public.especialidades_profesionales FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.colegios_profesionales,public.especialidades_profesionales TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- 24. Colegiatura y especialidad en gestión de usuarios.
-- Integra colegiatura y especialidad con HU-020/HU-021/HU-022.
-- Aplicar después de HU-020, HU-021/HU-022, correo único y catálogos profesionales.
-- Mantiene roles, permisos, auditoría y protecciones del último Administrador.
BEGIN;

-- Cambia el contrato de lectura; DROP sin CASCADE conserva la seguridad ante dependencias.
DROP FUNCTION IF EXISTS public.listar_usuarios_hu020(INTEGER,INTEGER);
CREATE OR REPLACE FUNCTION public.listar_usuarios_hu020(p_desde INTEGER DEFAULT 0,p_limite INTEGER DEFAULT 200)
RETURNS TABLE(id UUID,nombre_usuario TEXT,nombres TEXT,apellidos TEXT,nombre TEXT,email TEXT,
  cargo TEXT,rol TEXT,areas_asignadas TEXT[],activo BOOLEAN,
  colegio_codigo TEXT,numero_colegiatura TEXT,especialidad_codigo TEXT,
  colegio_nombre TEXT,especialidad_nombre TEXT,
  created_at TIMESTAMPTZ,updated_at TIMESTAMPTZ)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
    RAISE EXCEPTION 'Solo Administrador puede consultar la gestión de usuarios.' USING ERRCODE='42501';
  END IF;
  IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite<1 OR p_limite>500 THEN
    RAISE EXCEPTION 'Paginación inválida.';
  END IF;
  RETURN QUERY SELECT p.id,p.nombre_usuario,p.nombres,p.apellidos,p.nombre,p.email,
    p.cargo,p.rol,p.areas_asignadas,p.activo,
    p.colegio_codigo,p.numero_colegiatura,p.especialidad_codigo,c.nombre,e.nombre,
    p.created_at,p.updated_at
    FROM public.profiles p
    LEFT JOIN public.colegios_profesionales c ON c.codigo=p.colegio_codigo
    LEFT JOIN public.especialidades_profesionales e ON e.codigo=p.especialidad_codigo
    ORDER BY lower(p.nombre),p.id OFFSET p_desde LIMIT p_limite;
END;
$$;
REVOKE ALL ON FUNCTION public.listar_usuarios_hu020(INTEGER,INTEGER) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.listar_usuarios_hu020(INTEGER,INTEGER) TO authenticated;



-- Validación y normalización ÚNICA de los datos de perfil. La reutilizan la
-- edición (administrar_usuario_hu020) y el alta (registrar_perfil_usuario_hu021),
-- de modo que ambas operaciones aplican exactamente las mismas reglas.
-- Recibe el JSON enviado por la app y, opcionalmente, el UUID del perfil que se
-- edita (para excluirlo de las comprobaciones de unicidad). Devuelve el JSON
-- normalizado o lanza una excepción con un mensaje apto para mostrar al usuario.
CREATE OR REPLACE FUNCTION public.hu021_normalizar_perfil(p_datos JSONB, p_id UUID DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  v_nombres TEXT; v_apellidos TEXT; v_usuario TEXT; v_cargo TEXT; v_rol TEXT;
  v_colegio TEXT; v_numero TEXT; v_especialidad TEXT;
  v_token TEXT; v_codigo TEXT; v_areas TEXT[] := '{}';
BEGIN
  IF p_datos IS NULL OR jsonb_typeof(p_datos) <> 'object' THEN
    RAISE EXCEPTION 'Datos de usuario inválidos.';
  END IF;

  v_nombres   := regexp_replace(btrim(COALESCE(p_datos->>'nombres', '')), '\s+', ' ', 'g');
  v_apellidos := regexp_replace(btrim(COALESCE(p_datos->>'apellidos', '')), '\s+', ' ', 'g');
  IF length(v_nombres) < 2 OR length(v_nombres) > 80 THEN
    RAISE EXCEPTION 'Escribe los nombres (2 a 80 caracteres).';
  END IF;
  IF length(v_apellidos) < 2 OR length(v_apellidos) > 80 THEN
    RAISE EXCEPTION 'Escribe los apellidos (2 a 80 caracteres).';
  END IF;

  v_usuario := btrim(COALESCE(p_datos->>'nombre_usuario', ''));
  IF v_usuario !~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,31}$' OR v_usuario !~ '[A-Za-z]' THEN
    RAISE EXCEPTION 'El nombre de usuario debe tener 3 a 32 caracteres e incluir al menos una letra. Se permiten letras, números, punto, guion o guion bajo.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles
             WHERE lower(btrim(nombre_usuario)) = lower(v_usuario) AND id IS DISTINCT FROM p_id) THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END IF;

  v_cargo := NULLIF(btrim(COALESCE(p_datos->>'cargo', '')), '');
  IF v_cargo IS NOT NULL AND length(v_cargo) > 80 THEN
    RAISE EXCEPTION 'El cargo no puede superar 80 caracteres.';
  END IF;

  -- Datos opcionales: colegio y número se completan juntos.
  -- Conservar ceros iniciales no equivale a verificar habilitación profesional.
  v_colegio := NULLIF(upper(btrim(COALESCE(p_datos->>'colegio_codigo',''))),'');
  v_numero := NULLIF(btrim(COALESCE(p_datos->>'numero_colegiatura','')),'');
  v_especialidad := NULLIF(btrim(COALESCE(p_datos->>'especialidad_codigo','')),'');
  IF v_colegio IS NULL THEN
    IF v_numero IS NOT NULL OR v_especialidad IS NOT NULL THEN
      RAISE EXCEPTION 'Selecciona el colegio profesional de la colegiatura o especialidad.';
    END IF;
  ELSE
    IF v_numero IS NULL OR v_numero !~ '^[0-9]{1,20}$' THEN
      RAISE EXCEPTION 'Ingresa el número de colegiatura (solo dígitos, máximo 20).';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.colegios_profesionales WHERE codigo=v_colegio) THEN
      RAISE EXCEPTION 'Colegio profesional desconocido.';
    END IF;
    IF v_especialidad IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.especialidades_profesionales
      WHERE codigo=v_especialidad AND colegio_codigo=v_colegio
    ) THEN RAISE EXCEPTION 'La especialidad no corresponde al colegio profesional.'; END IF;
  END IF;

  v_rol := p_datos->>'rol';
  IF v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','JEFATURA_FARMACIA','FARMACIA','ALMACEN','ENFERMERIA') THEN
    RAISE EXCEPTION 'Selecciona un rol válido.';
  END IF;

  IF jsonb_typeof(p_datos->'areas') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Las áreas asignadas deben enviarse como una lista.';
  END IF;
  -- Cada área se guarda con su alias operativo (areas.codigo). Una asignación
  -- histórica desconocida solo se conserva si el usuario ya la tenía.
  FOR v_token IN SELECT DISTINCT btrim(x) FROM jsonb_array_elements_text(p_datos->'areas') AS t(x) LOOP
    v_codigo := NULL;
    SELECT a.codigo INTO v_codigo FROM public.areas a
      WHERE upper(a.codigo) = upper(v_token) OR upper(a.codigo_interno) = upper(v_token)
         OR lower(a.nombre) = lower(v_token)
      ORDER BY a.id LIMIT 1;
    IF v_codigo IS NOT NULL THEN
      v_areas := v_areas || v_codigo;
    ELSIF EXISTS (SELECT 1 FROM public.profiles WHERE id = p_id AND v_token = ANY(areas_asignadas)) THEN
      v_areas := v_areas || v_token;
    ELSE
      RAISE EXCEPTION 'Área desconocida: %', v_token;
    END IF;
  END LOOP;

  -- Regla de asignación: solo Enfermería/Técnico selecciona áreas clínicas.
  v_areas := ARRAY(SELECT DISTINCT unnest(v_areas) ORDER BY 1);
  IF v_rol = 'ENFERMERIA' THEN
    IF EXISTS (
      SELECT 1 FROM unnest(v_areas) AS asignada(codigo)
      LEFT JOIN public.areas a ON a.codigo = asignada.codigo
      WHERE upper(translate(btrim(asignada.codigo),'ÁÉÍÓÚáéíóú','AEIOUaeiou'))
              ~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
         OR upper(translate(btrim(COALESCE(a.nombre,'')),'ÁÉÍÓÚáéíóú','AEIOUaeiou'))
              ~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
    ) THEN
      RAISE EXCEPTION 'Enfermería/Técnico solo puede asignarse a áreas clínicas, no a Farmacia, Almacén o Jefatura.';
    END IF;
  ELSIF v_rol = 'ADMINISTRADOR' THEN
    IF cardinality(v_areas) <> 0 THEN
      RAISE EXCEPTION 'Administrador tiene acceso global por su rol y no requiere áreas asignadas.';
    END IF;
  ELSE
    v_codigo := CASE WHEN v_rol = 'ALMACEN' THEN 'ALMACEN' ELSE 'FARMACIA' END;
    IF cardinality(v_areas) <> 1 OR v_areas[1] IS DISTINCT FROM v_codigo THEN
      RAISE EXCEPTION 'El rol % debe estar asignado únicamente al área %.', v_rol, v_codigo;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'nombres', v_nombres, 'apellidos', v_apellidos,
    'nombre', v_nombres || ' ' || v_apellidos,
    'nombre_usuario', v_usuario, 'cargo', v_cargo,
    'colegio_codigo',v_colegio,'numero_colegiatura',v_numero,'especialidad_codigo',v_especialidad,
    'rol', v_rol, 'areas', to_jsonb(ARRAY(SELECT DISTINCT unnest(v_areas) ORDER BY 1)));
END;
$$;
REVOKE ALL ON FUNCTION public.hu021_normalizar_perfil(JSONB, UUID) FROM PUBLIC, anon, authenticated;

-- Edición y habilitación de usuarios (HU-020 / HU-022). Solo Administrador activo.
-- p_accion: EDITAR (usa p_datos con los campos del perfil) o ESTADO (p_datos.activo).
-- Reglas de seguridad: no se puede deshabilitar ni quitar el rol a la propia cuenta
-- y siempre debe quedar al menos un Administrador activo. El correo no se edita aquí
-- porque pertenece a Supabase Auth. Registra el antes/después sin tokens FCM.
CREATE OR REPLACE FUNCTION public.administrar_usuario_hu020(
  p_accion TEXT, p_id UUID, p_datos JSONB DEFAULT '{}'::JSONB
) RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_antes public.profiles%ROWTYPE; v_normal JSONB; v_despues JSONB; v_activo BOOLEAN;
  v_pierde_admin BOOLEAN;
BEGIN
  IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
    RAISE EXCEPTION 'Solo Administrador puede gestionar usuarios.' USING ERRCODE = '42501';
  END IF;
  IF p_accion IS NULL OR p_accion NOT IN ('EDITAR','ESTADO') OR p_id IS NULL THEN
    RAISE EXCEPTION 'Operación de usuario inválida.';
  END IF;
  -- Serializa los cambios para que dos administradores no dejen el sistema sin ninguno activo.
  PERFORM pg_advisory_xact_lock(12020, 2);
  SELECT * INTO v_antes FROM public.profiles WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El usuario ya no existe.'; END IF;

  IF p_accion = 'ESTADO' THEN
    IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN
      RAISE EXCEPTION 'Estado inválido.';
    END IF;
    v_activo := (p_datos->>'activo')::BOOLEAN;
    v_pierde_admin := NOT v_activo;
  ELSE
    v_normal := public.hu021_normalizar_perfil(p_datos, p_id);
    v_pierde_admin := (v_normal->>'rol') <> 'ADMINISTRADOR';
    IF p_id = auth.uid() AND (v_normal->>'rol') <> v_antes.rol THEN
      RAISE EXCEPTION 'No puedes cambiar el rol de tu propia cuenta.';
    END IF;
  END IF;

  IF p_accion = 'ESTADO' AND NOT v_activo AND p_id = auth.uid() THEN
    RAISE EXCEPTION 'No puedes deshabilitar tu propia cuenta.';
  END IF;
  IF v_pierde_admin AND v_antes.rol = 'ADMINISTRADOR' AND v_antes.activo AND NOT EXISTS (
       SELECT 1 FROM public.profiles WHERE rol = 'ADMINISTRADOR' AND activo AND id <> p_id) THEN
    RAISE EXCEPTION 'Debe quedar al menos un Administrador activo.';
  END IF;

  BEGIN
    IF p_accion = 'ESTADO' THEN
      UPDATE public.profiles SET activo = v_activo, updated_at = now() WHERE id = p_id;
    ELSE
      UPDATE public.profiles SET
        nombres = v_normal->>'nombres', apellidos = v_normal->>'apellidos',
        nombre = v_normal->>'nombre', nombre_usuario = v_normal->>'nombre_usuario',
        cargo = v_normal->>'cargo',
        rol = v_normal->>'rol',
        colegio_codigo = v_normal->>'colegio_codigo',
        numero_colegiatura = v_normal->>'numero_colegiatura',
        especialidad_codigo = v_normal->>'especialidad_codigo',
        areas_asignadas = ARRAY(SELECT jsonb_array_elements_text(v_normal->'areas')),
        updated_at = now()
      WHERE id = p_id;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END;

  SELECT to_jsonb(p.*) - 'fcm_token' - 'correo_drive' INTO v_despues FROM public.profiles p WHERE p.id = p_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_anterior, estado_nuevo, descripcion)
  VALUES('USUARIO_' || p_accion, p_id, 'profiles', auth.uid(),
    to_jsonb(v_antes) - 'fcm_token' - 'correo_drive', v_despues, 'Administración de usuario: ' || p_accion);
  RETURN p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.administrar_usuario_hu020(TEXT, UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.administrar_usuario_hu020(TEXT, UUID, JSONB) TO authenticated;

-- Completa y activa el perfil de una cuenta recién creada en Supabase Auth (HU-021).
-- SOLO la Edge Function `crear-usuario` puede llamarla (rol service_role): la función
-- recibe el UUID del administrador que solicita el alta y lo vuelve a validar.
-- El perfil lo crea handle_new_user con activo = false; esta función solo acepta
-- perfiles en ese estado para que no pueda reutilizarse sobre usuarios existentes.
CREATE OR REPLACE FUNCTION public.registrar_perfil_usuario_hu021(
  p_admin_id UUID, p_id UUID, p_datos JSONB
) RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_normal JSONB; v_despues JSONB;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles
                 WHERE id = p_admin_id AND rol = 'ADMINISTRADOR' AND activo) THEN
    RAISE EXCEPTION 'Solo Administrador puede crear usuarios.' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(12020, 2);
  v_normal := public.hu021_normalizar_perfil(p_datos, p_id);
  BEGIN
    UPDATE public.profiles SET
      nombres = v_normal->>'nombres', apellidos = v_normal->>'apellidos',
      nombre = v_normal->>'nombre', nombre_usuario = v_normal->>'nombre_usuario',
      cargo = v_normal->>'cargo',
      rol = v_normal->>'rol',
        colegio_codigo = v_normal->>'colegio_codigo',
        numero_colegiatura = v_normal->>'numero_colegiatura',
        especialidad_codigo = v_normal->>'especialidad_codigo',
      areas_asignadas = ARRAY(SELECT jsonb_array_elements_text(v_normal->'areas')),
      activo = true, updated_at = now()
    WHERE id = p_id AND activo = false;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
  END;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró el perfil pendiente de la nueva cuenta.'; END IF;

  SELECT to_jsonb(p.*) - 'fcm_token' - 'correo_drive' INTO v_despues FROM public.profiles p WHERE p.id = p_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_nuevo, descripcion)
  VALUES('USUARIO_CREAR', p_id, 'profiles', p_admin_id, v_despues, 'Alta de usuario');
  RETURN p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.registrar_perfil_usuario_hu021(UUID, UUID, JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_perfil_usuario_hu021(UUID, UUID, JSONB) TO service_role;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- 25. Abastecimiento atómico HU-029/HU-030 y reintentos seguros.
-- HU-029/HU-030: creación atómica y reintentos sin duplicar stock ni auditoría.
-- Requiere recepción, HU-002 y HU-012. No reconstruye ni siembra la base existente.
BEGIN;

ALTER TABLE public.pedidos_abastecimiento
  ADD COLUMN IF NOT EXISTS solicitud_id UUID,
  ADD COLUMN IF NOT EXISTS solicitud_datos JSONB;
CREATE UNIQUE INDEX IF NOT EXISTS uq_pedido_solicitud_usuario
  ON public.pedidos_abastecimiento(solicitante_id,solicitud_id) WHERE solicitud_id IS NOT NULL;
CREATE SEQUENCE IF NOT EXISTS public.pedido_abastecimiento_codigo_seq;
REVOKE ALL ON SEQUENCE public.pedido_abastecimiento_codigo_seq FROM PUBLIC,anon,authenticated;

-- El solicitante sale de auth.uid(); no se acepta un actor ni estado del cliente.
-- La firma JSON conserva los datos originales, aunque luego cambie el estado.
CREATE OR REPLACE FUNCTION public.crear_pedido_abastecimiento(
  p_solicitud_id UUID, p_area_destino TEXT, p_turno TEXT, p_justificacion TEXT,
  p_notas TEXT DEFAULT NULL, p_items JSONB DEFAULT '{}'::JSONB
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT := public.sitra_rol_actual();
  v_pedido public.pedidos_abastecimiento%ROWTYPE;
  v_datos JSONB;
  v_items JSONB;
  v_numero BIGINT;
BEGIN
  IF v_usuario IS NULL OR v_rol IS NULL OR v_rol NOT IN ('FARMACIA','ADMINISTRADOR') THEN
    RAISE EXCEPTION 'Solo Farmacia o Administración pueden crear solicitudes.' USING ERRCODE='42501';
  END IF;
  IF p_solicitud_id IS NULL OR p_area_destino IS DISTINCT FROM 'ALMACEN'
     OR p_turno IS NULL OR p_turno NOT IN ('DIA','TARDE','NOCHE')
     OR p_justificacion IS NULL OR p_justificacion NOT IN ('STOCK_CERO','RELLENAR_STOCK') THEN
    RAISE EXCEPTION 'Solicitud, destino, turno o justificación inválidos.';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items)<>'object' OR p_items='{}'::JSONB THEN
    RAISE EXCEPTION 'Agrega al menos un medicamento con cantidad mayor que cero.';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each(p_items) x
    WHERE x.key !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      OR jsonb_typeof(x.value)<>'number' OR x.value::TEXT !~ '^[1-9][0-9]*$') THEN
    RAISE EXCEPTION 'Los medicamentos y cantidades enteras deben ser válidos.';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each(p_items) x WHERE (x.value::TEXT)::NUMERIC>2147483647) THEN
    RAISE EXCEPTION 'La cantidad solicitada supera el límite permitido.';
  END IF;
  v_datos:=jsonb_build_object('destino',p_area_destino,'turno',p_turno,
    'justificacion',p_justificacion,'notas',NULLIF(btrim(p_notas),''),'items',p_items);

  -- Serializa dos envíos simultáneos con la misma clave antes de buscar el pedido.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_usuario::TEXT||':'||p_solicitud_id::TEXT,29));
  SELECT * INTO v_pedido FROM public.pedidos_abastecimiento
    WHERE solicitante_id=v_usuario AND solicitud_id=p_solicitud_id;
  IF FOUND THEN
    IF v_pedido.solicitud_datos IS DISTINCT FROM v_datos THEN
      RAISE EXCEPTION 'La clave de envío ya corresponde a otra solicitud.';
    END IF;
    SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.id),'[]'::JSONB) INTO v_items
      FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=v_pedido.id;
    RETURN to_jsonb(v_pedido)||jsonb_build_object('items',v_items);
  END IF;

  -- Comparte bloqueos con la deshabilitación del catálogo y de las áreas.
  PERFORM id FROM public.areas WHERE codigo IN ('FARMACIA','ALMACEN') ORDER BY id FOR SHARE;
  IF (SELECT count(*) FROM public.areas WHERE codigo IN ('FARMACIA','ALMACEN') AND activo)<>2 THEN
    RAISE EXCEPTION 'Farmacia y Almacén deben estar habilitados para nuevas solicitudes.';
  END IF;
  PERFORM m.id FROM public.medicamentos m JOIN jsonb_object_keys(p_items) x(id)
    ON m.id=x.id::UUID ORDER BY m.id FOR SHARE OF m;
  IF EXISTS (SELECT 1 FROM jsonb_object_keys(p_items) x(id) WHERE NOT EXISTS (
    SELECT 1 FROM public.medicamentos m WHERE m.id=x.id::UUID AND m.activo)) THEN
    RAISE EXCEPTION 'Un medicamento no existe o está deshabilitado.';
  END IF;

  v_numero:=nextval('public.pedido_abastecimiento_codigo_seq');
  INSERT INTO public.pedidos_abastecimiento(codigo,solicitante_id,area_origen,area_destino,
    turno,justificacion,notas,estado,solicitud_id,solicitud_datos)
  VALUES('REQ-'||to_char(CURRENT_DATE,'YYYYMMDD')||'-'||lpad(v_numero::TEXT,GREATEST(6,length(v_numero::TEXT)),'0'),
    v_usuario,'FARMACIA','ALMACEN',p_turno,p_justificacion,NULLIF(btrim(p_notas),''),
    'PENDIENTE',p_solicitud_id,v_datos) RETURNING * INTO v_pedido;
  INSERT INTO public.pedidos_abastecimiento_items(pedido_id,medicamento_id,cantidad_solicitada)
    SELECT v_pedido.id,x.key::UUID,(x.value::TEXT)::INTEGER FROM jsonb_each(p_items) x ORDER BY x.key;
  SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) INTO v_items
    FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=v_pedido.id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,
    usuario_id,area_origen,area_destino,estado_nuevo,descripcion,detalles_extra)
  VALUES('CREACION_PEDIDO',v_pedido.id,'pedidos_abastecimiento',v_usuario,'FARMACIA','ALMACEN',
    to_jsonb(v_pedido)||jsonb_build_object('items',v_items),'Creación de solicitud '||v_pedido.codigo,
    jsonb_build_object('solicitud_id',p_solicitud_id,'turno',p_turno,'justificacion',p_justificacion,'items',p_items));
  RETURN to_jsonb(v_pedido)||jsonb_build_object('items',v_items);
END;
$$;
REVOKE ALL ON FUNCTION public.crear_pedido_abastecimiento(UUID,TEXT,TEXT,TEXT,TEXT,JSONB) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.crear_pedido_abastecimiento(UUID,TEXT,TEXT,TEXT,TEXT,JSONB) TO authenticated;

-- Las solicitudes se escriben únicamente a través de las RPC auditadas.
REVOKE INSERT,UPDATE,DELETE ON public.pedidos_abastecimiento,public.pedidos_abastecimiento_items FROM authenticated;
DROP POLICY IF EXISTS hu002_pedidos_creacion ON public.pedidos_abastecimiento;
DROP POLICY IF EXISTS hu002_pedido_items_creacion ON public.pedidos_abastecimiento_items;
-- La ruta antigua de transferencia directa queda retirada del cliente.
-- Registrar un ingreso nuevo sigue pudiendo insertar stock en Almacén (HU-024).
REVOKE UPDATE ON public.inventario_stock FROM authenticated;

-- RPC de atención actualizada a continuación.
CREATE OR REPLACE FUNCTION public.procesar_pedido_abastecimiento(
  p_pedido_id UUID,
  p_accion TEXT,
  p_motivo TEXT DEFAULT NULL,
  p_cantidades JSONB DEFAULT '{}'::jsonb,
  p_modalidad TEXT DEFAULT NULL,
  p_notas TEXT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT;
  v_pedido public.pedidos_abastecimiento%ROWTYPE;
  v_item RECORD;
  v_stock RECORD;
  v_despacho RECORD;
  v_cantidad INTEGER;
  v_restante INTEGER;
  v_movimiento INTEGER;
  v_total INTEGER := 0;
  v_devolucion INTEGER;
  v_evento TEXT;
  v_nuevo TEXT;
BEGIN
  SELECT rol INTO v_rol FROM public.profiles WHERE id = v_usuario AND activo;
  IF v_usuario IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Inicie sesión con un usuario activo para realizar esta acción.';
  END IF;
  IF p_accion IS NULL OR p_accion NOT IN ('TOMAR', 'CANCELAR', 'RECHAZAR', 'DESPACHAR', 'RECIBIR') THEN
    RAISE EXCEPTION 'Acción de pedido no válida.';
  END IF;
  IF v_rol <> 'ADMINISTRADOR' AND (
     p_accion IN ('CANCELAR', 'RECIBIR') AND v_rol <> 'FARMACIA'
     OR p_accion IN ('TOMAR', 'RECHAZAR', 'DESPACHAR') AND v_rol <> 'ALMACEN') THEN
    RAISE EXCEPTION 'Su rol no puede realizar esta acción.';
  END IF;

  SELECT * INTO v_pedido FROM public.pedidos_abastecimiento WHERE id = p_pedido_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El pedido no existe.'; END IF;
  IF v_pedido.area_origen <> 'FARMACIA' OR v_pedido.area_destino <> 'ALMACEN' THEN
    RAISE EXCEPTION 'Esta operación solo admite pedidos de Farmacia a Almacén.';
  END IF;
  -- Validar el contenido también en un reintento de una transición completada.
  IF p_accion IN ('DESPACHAR','RECIBIR') THEN
    IF p_cantidades IS NULL OR jsonb_typeof(p_cantidades)<>'object' THEN
      RAISE EXCEPTION 'Las cantidades no son válidas.';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_each(p_cantidades) x
      WHERE jsonb_typeof(x.value)<>'number' OR x.value::TEXT !~ '^[0-9]+$'
      OR NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i
        WHERE i.pedido_id=p_pedido_id AND i.id::TEXT=x.key)) THEN
      RAISE EXCEPTION 'Indique cantidades enteras de los ítems de este pedido.';
    END IF;
  END IF;

  -- Un reintento idéntico del mismo actor devuelve éxito sin stock ni eventos nuevos.
  IF p_accion='CANCELAR' AND v_rol<>'ADMINISTRADOR'
     AND v_pedido.solicitante_id IS DISTINCT FROM v_usuario THEN
    RAISE EXCEPTION 'Solo el solicitante o Administración pueden cancelar este pedido.' USING ERRCODE='42501';
  END IF;
  IF p_accion='TOMAR' AND v_pedido.estado IN ('EN_PREPARACION','LISTO','COMPLETADO')
     AND v_pedido.responsable_almacen_id=v_usuario THEN RETURN; END IF;
  IF p_accion='CANCELAR' AND v_pedido.estado='CANCELADO' AND v_pedido.cancelado_por=v_usuario
     AND v_pedido.motivo_cancelacion IS NOT DISTINCT FROM NULLIF(btrim(p_motivo),'') THEN RETURN; END IF;
  IF p_accion='RECHAZAR' AND v_pedido.estado='RECHAZADO' AND v_pedido.rechazado_por=v_usuario
     AND v_pedido.motivo_rechazo IS NOT DISTINCT FROM NULLIF(btrim(p_motivo),'') THEN RETURN; END IF;
  IF p_accion='DESPACHAR' AND v_pedido.estado IN ('LISTO','COMPLETADO')
     AND v_pedido.responsable_almacen_id=v_usuario AND v_pedido.modalidad_entrega=p_modalidad
     AND v_pedido.notas_almacen IS NOT DISTINCT FROM NULLIF(btrim(p_notas),'')
     AND NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=p_pedido_id
       AND i.cantidad_despachada IS DISTINCT FROM COALESCE((p_cantidades->>i.id::TEXT)::INTEGER,0))
     THEN RETURN; END IF;
  IF p_accion='RECIBIR' AND v_pedido.estado='COMPLETADO'
     AND v_pedido.responsable_farmacia_id=v_usuario
     AND NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=p_pedido_id
       AND i.cantidad_recibida IS DISTINCT FROM COALESCE((p_cantidades->>i.id::TEXT)::INTEGER,i.cantidad_despachada))
     AND v_pedido.observacion_recepcion IS NOT DISTINCT FROM (
       CASE WHEN EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i
         WHERE i.pedido_id=p_pedido_id AND i.cantidad_recibida<i.cantidad_despachada)
       THEN NULLIF(btrim(p_motivo),'') ELSE NULL END)
     THEN RETURN; END IF;

  IF p_accion = 'CANCELAR' AND v_pedido.estado <> 'PENDIENTE' THEN
    RAISE EXCEPTION 'El pedido ya no está pendiente. Comuníquese físicamente con Almacén si requiere cancelarlo.';
  END IF;
  IF p_accion = 'TOMAR' AND v_pedido.estado <> 'PENDIENTE'
     OR p_accion = 'RECHAZAR' AND v_pedido.estado NOT IN ('PENDIENTE', 'EN_PREPARACION')
     OR p_accion = 'DESPACHAR' AND v_pedido.estado <> 'EN_PREPARACION'
     OR p_accion = 'RECIBIR' AND (v_pedido.estado <> 'LISTO' OR NOT COALESCE(v_pedido.confirmado_almacen, false)) THEN
    RAISE EXCEPTION 'El pedido cambió de estado. Actualice la lista antes de continuar.';
  END IF;
  IF p_accion IN ('CANCELAR', 'RECHAZAR') AND NULLIF(btrim(p_motivo), '') IS NULL THEN
    RAISE EXCEPTION 'Debe indicar un motivo.';
  END IF;

  IF p_accion IN ('DESPACHAR', 'RECIBIR') THEN
    IF p_cantidades IS NULL OR jsonb_typeof(p_cantidades) <> 'object' THEN
      RAISE EXCEPTION 'Las cantidades no son válidas.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM jsonb_each(p_cantidades) x
      WHERE jsonb_typeof(x.value) <> 'number' OR x.value::TEXT !~ '^[0-9]+$'
        OR NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i
                       WHERE i.pedido_id = p_pedido_id AND i.id::TEXT = x.key)
    ) THEN RAISE EXCEPTION 'Indique cantidades enteras de los ítems de este pedido.'; END IF;
    PERFORM id FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El pedido no contiene ítems.'; END IF;
    -- Orden fijo de bloqueo para evitar pérdidas por movimientos concurrentes.
    PERFORM s.id FROM public.inventario_stock s JOIN public.lotes l ON l.id = s.lote_id
      WHERE s.area_codigo IN ('ALMACEN', 'FARMACIA') AND l.medicamento_id IN (
        SELECT medicamento_id FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id
      ) ORDER BY s.id FOR UPDATE OF s;
  END IF;

  CASE p_accion
  WHEN 'TOMAR' THEN
    v_nuevo := 'EN_PREPARACION'; v_evento := 'TOMA_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      responsable_almacen_id = v_usuario, fecha_toma = now() WHERE id = p_pedido_id;
  WHEN 'CANCELAR' THEN
    v_nuevo := 'CANCELADO'; v_evento := 'CANCELACION_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      motivo_cancelacion = btrim(p_motivo), fecha_cancelacion = now(), cancelado_por = v_usuario
      WHERE id = p_pedido_id;
  WHEN 'RECHAZAR' THEN
    v_nuevo := 'RECHAZADO'; v_evento := 'RECHAZO_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      motivo_rechazo = btrim(p_motivo), fecha_rechazo = now(), rechazado_por = v_usuario
      WHERE id = p_pedido_id;
  WHEN 'DESPACHAR' THEN
    IF p_modalidad IS NULL OR p_modalidad NOT IN ('ENTREGA', 'RECOJO') THEN
      RAISE EXCEPTION 'Seleccione si Almacén entrega o Farmacia recoge.';
    END IF;
    FOR v_item IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id LOOP
      v_cantidad := COALESCE((p_cantidades->>v_item.id::TEXT)::INTEGER, 0);
      IF v_cantidad > v_item.cantidad_solicitada THEN
        RAISE EXCEPTION 'El despacho no puede superar la cantidad solicitada.';
      END IF;
      v_restante := v_cantidad;
      FOR v_stock IN
        SELECT s.*, l.fecha_vencimiento FROM public.inventario_stock s
        JOIN public.lotes l ON l.id = s.lote_id
        WHERE s.area_codigo = 'ALMACEN' AND l.medicamento_id = v_item.medicamento_id
          AND l.activo AND l.fecha_vencimiento > CURRENT_DATE AND s.cantidad > 0
        ORDER BY l.fecha_vencimiento, l.id
      LOOP
        EXIT WHEN v_restante = 0;
        v_movimiento := LEAST(v_restante, v_stock.cantidad);
        UPDATE public.inventario_stock SET cantidad = cantidad - v_movimiento, updated_at = now() WHERE id = v_stock.id;
        INSERT INTO public.inventario_stock(lote_id, area_codigo, cantidad)
          VALUES(v_stock.lote_id, 'FARMACIA', v_movimiento)
          ON CONFLICT (lote_id, area_codigo) DO UPDATE
          SET cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad, updated_at = now();
        INSERT INTO public.pedido_abastecimiento_despachos(item_id, lote_id, cantidad)
          VALUES(v_item.id, v_stock.lote_id, v_movimiento);
        INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
          usuario_id, medicamento_id, lote_id, area_origen, area_destino, cantidad, descripcion)
          VALUES('TRANSFERENCIA_FARMACIA', p_pedido_id, 'pedidos_abastecimiento', v_usuario,
            v_item.medicamento_id, v_stock.lote_id, 'ALMACEN', 'FARMACIA', v_movimiento, 'Despacho de pedido ' || v_pedido.codigo);
        v_restante := v_restante - v_movimiento;
      END LOOP;
      IF v_restante > 0 THEN RAISE EXCEPTION 'Stock disponible insuficiente. Actualice las cantidades antes de despachar.'; END IF;
      UPDATE public.pedidos_abastecimiento_items SET cantidad_despachada = v_cantidad WHERE id = v_item.id;
      v_total := v_total + v_cantidad;
    END LOOP;
    IF v_total = 0 THEN RAISE EXCEPTION 'No se puede despachar un pedido vacío. Utilice Rechazar Solicitud.'; END IF;
    v_nuevo := 'LISTO'; v_evento := 'DESPACHO_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo, modalidad_entrega = p_modalidad,
      confirmado_almacen = true, responsable_almacen_id = v_usuario,
      fecha_listo = now(), fecha_despacho = now(), fecha_confirmacion_almacen = now(),
      notas_almacen = NULLIF(btrim(p_notas), '') WHERE id = p_pedido_id;
  WHEN 'RECIBIR' THEN
    FOR v_item IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id LOOP
      v_cantidad := COALESCE((p_cantidades->>v_item.id::TEXT)::INTEGER, v_item.cantidad_despachada);
      IF v_cantidad < 0 OR v_cantidad > v_item.cantidad_despachada THEN
        RAISE EXCEPTION 'La cantidad aceptada debe estar entre cero y lo despachado.';
      END IF;
      v_devolucion := v_item.cantidad_despachada - v_cantidad;
      IF v_devolucion > 0 THEN
        IF NULLIF(btrim(p_motivo), '') IS NULL THEN RAISE EXCEPTION 'Indique el motivo de la devolución.'; END IF;
        -- Compatibilidad con despachos anteriores que guardaban un único lote.
        IF NOT EXISTS (SELECT 1 FROM public.pedido_abastecimiento_despachos WHERE item_id = v_item.id) THEN
          IF v_item.lote_id IS NULL THEN
            RAISE EXCEPTION 'El despacho anterior no tiene lote trazable. Revise el movimiento antes de devolver.';
          END IF;
          INSERT INTO public.pedido_abastecimiento_despachos(item_id, lote_id, cantidad)
            VALUES(v_item.id, v_item.lote_id, v_item.cantidad_despachada);
        END IF;
        v_restante := v_devolucion;
        -- Retorna primero los lotes con vencimiento posterior; conserva FEFO en lo aceptado.
        FOR v_despacho IN SELECT d.* FROM public.pedido_abastecimiento_despachos d
          JOIN public.lotes l ON l.id = d.lote_id WHERE d.item_id = v_item.id
          ORDER BY l.fecha_vencimiento DESC, l.id DESC FOR UPDATE OF d
        LOOP
          EXIT WHEN v_restante = 0;
          v_movimiento := LEAST(v_restante, v_despacho.cantidad - v_despacho.cantidad_devuelta);
          IF v_movimiento = 0 THEN CONTINUE; END IF;
          UPDATE public.inventario_stock SET cantidad = cantidad - v_movimiento, updated_at = now()
            WHERE lote_id = v_despacho.lote_id AND area_codigo = 'FARMACIA' AND cantidad >= v_movimiento;
          IF NOT FOUND THEN RAISE EXCEPTION 'Stock de Farmacia insuficiente para devolver el lote. Revise el inventario.'; END IF;
          INSERT INTO public.inventario_stock(lote_id, area_codigo, cantidad)
            VALUES(v_despacho.lote_id, 'ALMACEN', v_movimiento)
            ON CONFLICT (lote_id, area_codigo) DO UPDATE
            SET cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad, updated_at = now();
          UPDATE public.pedido_abastecimiento_despachos SET cantidad_devuelta = cantidad_devuelta + v_movimiento WHERE id = v_despacho.id;
          INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
            usuario_id, medicamento_id, lote_id, area_origen, area_destino, cantidad, descripcion, detalles_extra)
            VALUES('DEVOLUCION_EN_RECEPCION', p_pedido_id, 'pedidos_abastecimiento', v_usuario,
              v_item.medicamento_id, v_despacho.lote_id, 'FARMACIA', 'ALMACEN', v_movimiento,
              btrim(p_motivo), jsonb_build_object('item_id', v_item.id, 'despachado', v_item.cantidad_despachada, 'aceptado', v_cantidad));
          v_restante := v_restante - v_movimiento;
        END LOOP;
        IF v_restante > 0 THEN RAISE EXCEPTION 'El detalle de lotes no cubre la devolución. Revise el despacho.'; END IF;
      END IF;
      UPDATE public.pedidos_abastecimiento_items SET cantidad_recibida = v_cantidad WHERE id = v_item.id;
      v_total := v_total + v_devolucion;
    END LOOP;
    v_nuevo := 'COMPLETADO'; v_evento := 'RECEPCION_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo, confirmado_farmacia = true,
      responsable_farmacia_id = v_usuario, fecha_confirmacion_farmacia = now(), fecha_recepcion = now(), fecha_completado = now(),
      observacion_recepcion = CASE WHEN v_total > 0 THEN btrim(p_motivo) ELSE NULL END WHERE id = p_pedido_id;
  END CASE;

  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_anterior, estado_nuevo, descripcion, detalles_extra)
    VALUES(v_evento, p_pedido_id, 'pedidos_abastecimiento', v_usuario,
      jsonb_build_object('estado', v_pedido.estado), jsonb_build_object('estado', v_nuevo),
      p_accion || ' pedido ' || v_pedido.codigo,
      jsonb_build_object('motivo', p_motivo, 'modalidad', p_modalidad, 'cantidades', p_cantidades));
END;
$$;

REVOKE ALL ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) TO authenticated;

NOTIFY pgrst,'reload schema';
COMMIT;


-- INCLUIDA: migracion_stock_transito_y_envios_almacen_2026_10_25.sql
-- Stock disponible solo después del conteo y recepción física en Farmacia.
-- Requiere abastecimiento atómico 25/10/2026. No reescribe movimientos históricos.
BEGIN;
ALTER TABLE public.pedidos_abastecimiento
  ADD COLUMN IF NOT EXISTS despacho_en_transito BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS iniciativa TEXT NOT NULL DEFAULT 'SOLICITUD_FARMACIA'
    CHECK(iniciativa IN ('SOLICITUD_FARMACIA','TRASLADO_ALMACEN'));
ALTER TABLE public.pedido_abastecimiento_despachos
  ADD COLUMN IF NOT EXISTS cantidad_recibida INTEGER NOT NULL DEFAULT 0;
ALTER TABLE public.pedido_abastecimiento_despachos DROP CONSTRAINT IF EXISTS despacho_conteo_check;
ALTER TABLE public.pedido_abastecimiento_despachos ADD CONSTRAINT despacho_conteo_check
  CHECK(cantidad_recibida>=0 AND cantidad_recibida+cantidad_devuelta<=cantidad);

CREATE OR REPLACE FUNCTION public.procesar_pedido_abastecimiento(
  p_pedido_id UUID,
  p_accion TEXT,
  p_motivo TEXT DEFAULT NULL,
  p_cantidades JSONB DEFAULT '{}'::jsonb,
  p_modalidad TEXT DEFAULT NULL,
  p_notas TEXT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT;
  v_pedido public.pedidos_abastecimiento%ROWTYPE;
  v_item RECORD;
  v_stock RECORD;
  v_despacho RECORD;
  v_cantidad INTEGER;
  v_restante INTEGER;
  v_movimiento INTEGER;
  v_total INTEGER := 0;
  v_devolucion INTEGER;
  v_aceptada_lote INTEGER;
  v_evento TEXT;
  v_nuevo TEXT;
BEGIN
  SELECT rol INTO v_rol FROM public.profiles WHERE id = v_usuario AND activo;
  IF v_usuario IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Inicie sesión con un usuario activo para realizar esta acción.';
  END IF;
  IF p_accion IS NULL OR p_accion NOT IN ('TOMAR', 'CANCELAR', 'RECHAZAR', 'DESPACHAR', 'RECIBIR') THEN
    RAISE EXCEPTION 'Acción de pedido no válida.';
  END IF;
  IF v_rol <> 'ADMINISTRADOR' AND (
     p_accion IN ('CANCELAR', 'RECIBIR') AND v_rol <> 'FARMACIA'
     OR p_accion IN ('TOMAR', 'RECHAZAR', 'DESPACHAR') AND v_rol <> 'ALMACEN') THEN
    RAISE EXCEPTION 'Su rol no puede realizar esta acción.';
  END IF;

  SELECT * INTO v_pedido FROM public.pedidos_abastecimiento WHERE id = p_pedido_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El pedido no existe.'; END IF;
  IF v_pedido.area_origen <> 'FARMACIA' OR v_pedido.area_destino <> 'ALMACEN' THEN
    RAISE EXCEPTION 'Esta operación solo admite pedidos de Farmacia a Almacén.';
  END IF;
  -- Validar el contenido también en un reintento de una transición completada.
  IF p_accion IN ('DESPACHAR','RECIBIR') THEN
    IF p_cantidades IS NULL OR jsonb_typeof(p_cantidades)<>'object' THEN
      RAISE EXCEPTION 'Las cantidades no son válidas.';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_each(p_cantidades) x
      WHERE jsonb_typeof(x.value)<>'number' OR x.value::TEXT !~ '^[0-9]+$'
      OR NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i
        WHERE i.pedido_id=p_pedido_id AND i.id::TEXT=x.key)) THEN
      RAISE EXCEPTION 'Indique cantidades enteras de los ítems de este pedido.';
    END IF;
  END IF;

  -- Un reintento idéntico del mismo actor devuelve éxito sin stock ni eventos nuevos.
  IF p_accion='CANCELAR' AND v_rol<>'ADMINISTRADOR'
     AND v_pedido.solicitante_id IS DISTINCT FROM v_usuario THEN
    RAISE EXCEPTION 'Solo el solicitante o Administración pueden cancelar este pedido.' USING ERRCODE='42501';
  END IF;
  IF p_accion='TOMAR' AND v_pedido.estado IN ('EN_PREPARACION','LISTO','COMPLETADO')
     AND v_pedido.responsable_almacen_id=v_usuario THEN RETURN; END IF;
  IF p_accion='CANCELAR' AND v_pedido.estado='CANCELADO' AND v_pedido.cancelado_por=v_usuario
     AND v_pedido.motivo_cancelacion IS NOT DISTINCT FROM NULLIF(btrim(p_motivo),'') THEN RETURN; END IF;
  IF p_accion='RECHAZAR' AND v_pedido.estado='RECHAZADO' AND v_pedido.rechazado_por=v_usuario
     AND v_pedido.motivo_rechazo IS NOT DISTINCT FROM NULLIF(btrim(p_motivo),'') THEN RETURN; END IF;
  IF p_accion='DESPACHAR' AND v_pedido.estado IN ('LISTO','COMPLETADO')
     AND v_pedido.responsable_almacen_id=v_usuario AND v_pedido.modalidad_entrega=p_modalidad
     AND v_pedido.notas_almacen IS NOT DISTINCT FROM NULLIF(btrim(p_notas),'')
     AND NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=p_pedido_id
       AND i.cantidad_despachada IS DISTINCT FROM COALESCE((p_cantidades->>i.id::TEXT)::INTEGER,0))
     THEN RETURN; END IF;
  IF p_accion='RECIBIR' AND v_pedido.estado='COMPLETADO'
     AND v_pedido.responsable_farmacia_id=v_usuario
     AND NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=p_pedido_id
       AND i.cantidad_recibida IS DISTINCT FROM COALESCE((p_cantidades->>i.id::TEXT)::INTEGER,i.cantidad_despachada))
     AND v_pedido.observacion_recepcion IS NOT DISTINCT FROM (
       CASE WHEN EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i
         WHERE i.pedido_id=p_pedido_id AND i.cantidad_recibida<i.cantidad_despachada)
       THEN NULLIF(btrim(p_motivo),'') ELSE NULL END)
     THEN RETURN; END IF;

  IF p_accion = 'CANCELAR' AND v_pedido.estado <> 'PENDIENTE' THEN
    RAISE EXCEPTION 'El pedido ya no está pendiente. Comuníquese físicamente con Almacén si requiere cancelarlo.';
  END IF;
  IF p_accion = 'TOMAR' AND v_pedido.estado <> 'PENDIENTE'
     OR p_accion = 'RECHAZAR' AND v_pedido.estado NOT IN ('PENDIENTE', 'EN_PREPARACION')
     OR p_accion = 'DESPACHAR' AND v_pedido.estado <> 'EN_PREPARACION'
     OR p_accion = 'RECIBIR' AND (v_pedido.estado <> 'LISTO' OR NOT COALESCE(v_pedido.confirmado_almacen, false)) THEN
    RAISE EXCEPTION 'El pedido cambió de estado. Actualice la lista antes de continuar.';
  END IF;
  IF p_accion IN ('CANCELAR', 'RECHAZAR') AND NULLIF(btrim(p_motivo), '') IS NULL THEN
    RAISE EXCEPTION 'Debe indicar un motivo.';
  END IF;

  IF p_accion IN ('DESPACHAR', 'RECIBIR') THEN
    IF p_cantidades IS NULL OR jsonb_typeof(p_cantidades) <> 'object' THEN
      RAISE EXCEPTION 'Las cantidades no son válidas.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM jsonb_each(p_cantidades) x
      WHERE jsonb_typeof(x.value) <> 'number' OR x.value::TEXT !~ '^[0-9]+$'
        OR NOT EXISTS (SELECT 1 FROM public.pedidos_abastecimiento_items i
                       WHERE i.pedido_id = p_pedido_id AND i.id::TEXT = x.key)
    ) THEN RAISE EXCEPTION 'Indique cantidades enteras de los ítems de este pedido.'; END IF;
    PERFORM id FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El pedido no contiene ítems.'; END IF;
    -- Orden fijo de bloqueo para evitar pérdidas por movimientos concurrentes.
    PERFORM s.id FROM public.inventario_stock s JOIN public.lotes l ON l.id = s.lote_id
      WHERE s.area_codigo IN ('ALMACEN', 'FARMACIA') AND l.medicamento_id IN (
        SELECT medicamento_id FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id
      ) ORDER BY s.id FOR UPDATE OF s;
  END IF;

  CASE p_accion
  WHEN 'TOMAR' THEN
    v_nuevo := 'EN_PREPARACION'; v_evento := 'TOMA_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      responsable_almacen_id = v_usuario, fecha_toma = now() WHERE id = p_pedido_id;
  WHEN 'CANCELAR' THEN
    v_nuevo := 'CANCELADO'; v_evento := 'CANCELACION_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      motivo_cancelacion = btrim(p_motivo), fecha_cancelacion = now(), cancelado_por = v_usuario
      WHERE id = p_pedido_id;
  WHEN 'RECHAZAR' THEN
    v_nuevo := 'RECHAZADO'; v_evento := 'RECHAZO_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo,
      motivo_rechazo = btrim(p_motivo), fecha_rechazo = now(), rechazado_por = v_usuario
      WHERE id = p_pedido_id;
  WHEN 'DESPACHAR' THEN
    IF p_modalidad IS NULL OR p_modalidad NOT IN ('ENTREGA', 'RECOJO') THEN
      RAISE EXCEPTION 'Seleccione si Almacén entrega o Farmacia recoge.';
    END IF;
    FOR v_item IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id LOOP
      v_cantidad := COALESCE((p_cantidades->>v_item.id::TEXT)::INTEGER, 0);
      IF v_cantidad > v_item.cantidad_solicitada THEN
        RAISE EXCEPTION 'El despacho no puede superar la cantidad solicitada.';
      END IF;
      v_restante := v_cantidad;
      FOR v_stock IN
        SELECT s.*, l.fecha_vencimiento FROM public.inventario_stock s
        JOIN public.lotes l ON l.id = s.lote_id
        WHERE s.area_codigo = 'ALMACEN' AND l.medicamento_id = v_item.medicamento_id
          AND l.activo AND l.fecha_vencimiento > CURRENT_DATE AND s.cantidad > 0
        ORDER BY l.fecha_vencimiento, l.id
      LOOP
        EXIT WHEN v_restante = 0;
        v_movimiento := LEAST(v_restante, v_stock.cantidad);
        UPDATE public.inventario_stock SET cantidad = cantidad - v_movimiento, updated_at = now() WHERE id = v_stock.id;
        -- Estas unidades están en tránsito: no son stock disponible en Farmacia.
        INSERT INTO public.pedido_abastecimiento_despachos(item_id, lote_id, cantidad)
          VALUES(v_item.id, v_stock.lote_id, v_movimiento);
        INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
          usuario_id, medicamento_id, lote_id, area_origen, area_destino, cantidad, descripcion)
          VALUES('SALIDA_A_TRANSITO', p_pedido_id, 'pedidos_abastecimiento', v_usuario,
            v_item.medicamento_id, v_stock.lote_id, 'ALMACEN', 'FARMACIA', v_movimiento, 'Salida a tránsito del pedido ' || v_pedido.codigo);
        v_restante := v_restante - v_movimiento;
      END LOOP;
      IF v_restante > 0 THEN RAISE EXCEPTION 'Stock disponible insuficiente. Actualice las cantidades antes de despachar.'; END IF;
      UPDATE public.pedidos_abastecimiento_items SET cantidad_despachada = v_cantidad WHERE id = v_item.id;
      v_total := v_total + v_cantidad;
    END LOOP;
    IF v_total = 0 THEN RAISE EXCEPTION 'No se puede despachar un pedido vacío. Utilice Rechazar Solicitud.'; END IF;
    v_nuevo := 'LISTO'; v_evento := 'DESPACHO_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo, modalidad_entrega = p_modalidad,
      confirmado_almacen = true, responsable_almacen_id = v_usuario, despacho_en_transito = true,
      fecha_listo = now(), fecha_despacho = now(), fecha_confirmacion_almacen = now(),
      notas_almacen = NULLIF(btrim(p_notas), '') WHERE id = p_pedido_id;
  WHEN 'RECIBIR' THEN
    IF v_pedido.despacho_en_transito THEN
      FOR v_item IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id=p_pedido_id ORDER BY id LOOP
        v_cantidad:=COALESCE((p_cantidades->>v_item.id::TEXT)::INTEGER,v_item.cantidad_despachada);
        IF v_cantidad<0 OR v_cantidad>v_item.cantidad_despachada THEN
          RAISE EXCEPTION 'La cantidad contada debe estar entre cero y lo despachado.';
        END IF;
        v_devolucion:=v_item.cantidad_despachada-v_cantidad;
        IF v_devolucion>0 AND NULLIF(btrim(p_motivo),'') IS NULL THEN
          RAISE EXCEPTION 'Indique el motivo de la diferencia o devolución.';
        END IF;
        IF (SELECT COALESCE(sum(cantidad),0) FROM public.pedido_abastecimiento_despachos WHERE item_id=v_item.id)
           <>v_item.cantidad_despachada THEN
          RAISE EXCEPTION 'El detalle de lotes no coincide con el despacho.';
        END IF;
        v_restante:=v_cantidad;
        -- Se aceptan primero los lotes con vencimiento más próximo.
        FOR v_despacho IN SELECT d.* FROM public.pedido_abastecimiento_despachos d
          JOIN public.lotes l ON l.id=d.lote_id WHERE d.item_id=v_item.id
          ORDER BY l.fecha_vencimiento,l.id FOR UPDATE OF d
        LOOP
          v_aceptada_lote:=LEAST(v_restante,v_despacho.cantidad);
          v_movimiento:=v_despacho.cantidad-v_aceptada_lote;
          IF v_aceptada_lote>0 THEN
            INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad)
              VALUES(v_despacho.lote_id,'FARMACIA',v_aceptada_lote)
              ON CONFLICT(lote_id,area_codigo) DO UPDATE
              SET cantidad=public.inventario_stock.cantidad+EXCLUDED.cantidad,updated_at=now();
            INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,
              usuario_id,medicamento_id,lote_id,area_origen,area_destino,cantidad,descripcion,detalles_extra)
            VALUES('RECEPCION_LOTE_FARMACIA',p_pedido_id,'pedidos_abastecimiento',v_usuario,
              v_item.medicamento_id,v_despacho.lote_id,'ALMACEN','FARMACIA',v_aceptada_lote,
              'Cantidad física contada y aceptada en Farmacia',
              jsonb_build_object('item_id',v_item.id,'desde_transito',true,'motivo',p_motivo));
          END IF;
          IF v_movimiento>0 THEN
            INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad)
              VALUES(v_despacho.lote_id,'ALMACEN',v_movimiento)
              ON CONFLICT(lote_id,area_codigo) DO UPDATE
              SET cantidad=public.inventario_stock.cantidad+EXCLUDED.cantidad,updated_at=now();
            INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,
              usuario_id,medicamento_id,lote_id,area_origen,area_destino,cantidad,descripcion,detalles_extra)
            VALUES('DEVOLUCION_EN_RECEPCION',p_pedido_id,'pedidos_abastecimiento',v_usuario,
              v_item.medicamento_id,v_despacho.lote_id,'FARMACIA','ALMACEN',v_movimiento,btrim(p_motivo),
              jsonb_build_object('item_id',v_item.id,'desde_transito',true,
                'despachado',v_item.cantidad_despachada,'aceptado',v_cantidad));
          END IF;
          UPDATE public.pedido_abastecimiento_despachos
            SET cantidad_recibida=v_aceptada_lote,cantidad_devuelta=v_movimiento WHERE id=v_despacho.id;
          v_restante:=v_restante-v_aceptada_lote;
        END LOOP;
        UPDATE public.pedidos_abastecimiento_items SET cantidad_recibida=v_cantidad WHERE id=v_item.id;
        v_total:=v_total+v_devolucion;
      END LOOP;
    ELSE
      -- Los despachos previos conservan su tratamiento y auditoría originales.
    FOR v_item IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id = p_pedido_id ORDER BY id LOOP
      v_cantidad := COALESCE((p_cantidades->>v_item.id::TEXT)::INTEGER, v_item.cantidad_despachada);
      IF v_cantidad < 0 OR v_cantidad > v_item.cantidad_despachada THEN
        RAISE EXCEPTION 'La cantidad aceptada debe estar entre cero y lo despachado.';
      END IF;
      v_devolucion := v_item.cantidad_despachada - v_cantidad;
      IF v_devolucion > 0 THEN
        IF NULLIF(btrim(p_motivo), '') IS NULL THEN RAISE EXCEPTION 'Indique el motivo de la devolución.'; END IF;
        -- Compatibilidad con despachos anteriores que guardaban un único lote.
        IF NOT EXISTS (SELECT 1 FROM public.pedido_abastecimiento_despachos WHERE item_id = v_item.id) THEN
          IF v_item.lote_id IS NULL THEN
            RAISE EXCEPTION 'El despacho anterior no tiene lote trazable. Revise el movimiento antes de devolver.';
          END IF;
          INSERT INTO public.pedido_abastecimiento_despachos(item_id, lote_id, cantidad)
            VALUES(v_item.id, v_item.lote_id, v_item.cantidad_despachada);
        END IF;
        v_restante := v_devolucion;
        -- Retorna primero los lotes con vencimiento posterior; conserva FEFO en lo aceptado.
        FOR v_despacho IN SELECT d.* FROM public.pedido_abastecimiento_despachos d
          JOIN public.lotes l ON l.id = d.lote_id WHERE d.item_id = v_item.id
          ORDER BY l.fecha_vencimiento DESC, l.id DESC FOR UPDATE OF d
        LOOP
          EXIT WHEN v_restante = 0;
          v_movimiento := LEAST(v_restante, v_despacho.cantidad - v_despacho.cantidad_devuelta);
          IF v_movimiento = 0 THEN CONTINUE; END IF;
          UPDATE public.inventario_stock SET cantidad = cantidad - v_movimiento, updated_at = now()
            WHERE lote_id = v_despacho.lote_id AND area_codigo = 'FARMACIA' AND cantidad >= v_movimiento;
          IF NOT FOUND THEN RAISE EXCEPTION 'Stock de Farmacia insuficiente para devolver el lote. Revise el inventario.'; END IF;
          INSERT INTO public.inventario_stock(lote_id, area_codigo, cantidad)
            VALUES(v_despacho.lote_id, 'ALMACEN', v_movimiento)
            ON CONFLICT (lote_id, area_codigo) DO UPDATE
            SET cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad, updated_at = now();
          UPDATE public.pedido_abastecimiento_despachos SET cantidad_devuelta = cantidad_devuelta + v_movimiento WHERE id = v_despacho.id;
          INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
            usuario_id, medicamento_id, lote_id, area_origen, area_destino, cantidad, descripcion, detalles_extra)
            VALUES('DEVOLUCION_EN_RECEPCION', p_pedido_id, 'pedidos_abastecimiento', v_usuario,
              v_item.medicamento_id, v_despacho.lote_id, 'FARMACIA', 'ALMACEN', v_movimiento,
              btrim(p_motivo), jsonb_build_object('item_id', v_item.id, 'despachado', v_item.cantidad_despachada, 'aceptado', v_cantidad));
          v_restante := v_restante - v_movimiento;
        END LOOP;
        IF v_restante > 0 THEN RAISE EXCEPTION 'El detalle de lotes no cubre la devolución. Revise el despacho.'; END IF;
      END IF;
      UPDATE public.pedidos_abastecimiento_items SET cantidad_recibida = v_cantidad WHERE id = v_item.id;
      v_total := v_total + v_devolucion;
    END LOOP;
    END IF;
    v_nuevo := 'COMPLETADO'; v_evento := 'RECEPCION_PEDIDO';
    UPDATE public.pedidos_abastecimiento SET estado = v_nuevo, confirmado_farmacia = true,
      responsable_farmacia_id = v_usuario, fecha_confirmacion_farmacia = now(), fecha_recepcion = now(), fecha_completado = now(),
      observacion_recepcion = CASE WHEN v_total > 0 THEN btrim(p_motivo) ELSE NULL END WHERE id = p_pedido_id;
  END CASE;

  INSERT INTO public.auditoria_trazabilidad(tipo_evento, entidad_referencia_id, tabla_referencia,
    usuario_id, estado_anterior, estado_nuevo, descripcion, detalles_extra)
    VALUES(v_evento, p_pedido_id, 'pedidos_abastecimiento', v_usuario,
      jsonb_build_object('estado', v_pedido.estado), jsonb_build_object('estado', v_nuevo),
      p_accion || ' pedido ' || v_pedido.codigo,
      jsonb_build_object('motivo', p_motivo, 'modalidad', p_modalidad, 'cantidades', p_cantidades));
END;
$$;

REVOKE ALL ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.registrar_abastecimiento_interno(
  p_solicitud_id UUID, p_area_destino TEXT, p_turno TEXT, p_justificacion TEXT,
  p_notas TEXT, p_items JSONB, p_iniciativa TEXT
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT := public.sitra_rol_actual();
  v_pedido public.pedidos_abastecimiento%ROWTYPE;
  v_datos JSONB;
  v_items JSONB;
  v_numero BIGINT;
BEGIN
  IF v_usuario IS NULL OR v_rol IS NULL OR p_iniciativa IS NULL OR
     (p_iniciativa='SOLICITUD_FARMACIA' AND v_rol NOT IN ('FARMACIA','ADMINISTRADOR')) OR
     (p_iniciativa='TRASLADO_ALMACEN' AND v_rol NOT IN ('ALMACEN','ADMINISTRADOR')) OR
     p_iniciativa NOT IN ('SOLICITUD_FARMACIA','TRASLADO_ALMACEN') THEN
    RAISE EXCEPTION 'Su rol no puede iniciar esta operación de abastecimiento.' USING ERRCODE='42501';
  END IF;
  IF p_iniciativa='TRASLADO_ALMACEN' AND NULLIF(btrim(p_notas),'') IS NULL THEN
    RAISE EXCEPTION 'Indique el motivo del envío iniciado por Almacén.';
  END IF;
  IF p_solicitud_id IS NULL OR p_area_destino IS DISTINCT FROM 'ALMACEN'
     OR p_turno IS NULL OR p_turno NOT IN ('DIA','TARDE','NOCHE')
     OR p_justificacion IS NULL OR p_justificacion NOT IN ('STOCK_CERO','RELLENAR_STOCK') THEN
    RAISE EXCEPTION 'Solicitud, destino, turno o justificación inválidos.';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items)<>'object' OR p_items='{}'::JSONB THEN
    RAISE EXCEPTION 'Agrega al menos un medicamento con cantidad mayor que cero.';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each(p_items) x
    WHERE x.key !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      OR jsonb_typeof(x.value)<>'number' OR x.value::TEXT !~ '^[1-9][0-9]*$') THEN
    RAISE EXCEPTION 'Los medicamentos y cantidades enteras deben ser válidos.';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each(p_items) x WHERE (x.value::TEXT)::NUMERIC>2147483647) THEN
    RAISE EXCEPTION 'La cantidad solicitada supera el límite permitido.';
  END IF;
  v_datos:=jsonb_build_object('destino',p_area_destino,'turno',p_turno,
    'justificacion',p_justificacion,'notas',NULLIF(btrim(p_notas),''),'items',p_items,'iniciativa',p_iniciativa);

  -- Serializa dos envíos simultáneos con la misma clave antes de buscar el pedido.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_usuario::TEXT||':'||p_solicitud_id::TEXT,29));
  SELECT * INTO v_pedido FROM public.pedidos_abastecimiento
    WHERE solicitante_id=v_usuario AND solicitud_id=p_solicitud_id;
  IF FOUND THEN
    IF (v_pedido.solicitud_datos||jsonb_build_object('iniciativa',v_pedido.iniciativa)) IS DISTINCT FROM v_datos THEN
      RAISE EXCEPTION 'La clave de envío ya corresponde a otra solicitud.';
    END IF;
    SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.id),'[]'::JSONB) INTO v_items
      FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=v_pedido.id;
    RETURN to_jsonb(v_pedido)||jsonb_build_object('items',v_items);
  END IF;

  -- Comparte bloqueos con la deshabilitación del catálogo y de las áreas.
  PERFORM id FROM public.areas WHERE codigo IN ('FARMACIA','ALMACEN') ORDER BY id FOR SHARE;
  IF (SELECT count(*) FROM public.areas WHERE codigo IN ('FARMACIA','ALMACEN') AND activo)<>2 THEN
    RAISE EXCEPTION 'Farmacia y Almacén deben estar habilitados para nuevas solicitudes.';
  END IF;
  PERFORM m.id FROM public.medicamentos m JOIN jsonb_object_keys(p_items) x(id)
    ON m.id=x.id::UUID ORDER BY m.id FOR SHARE OF m;
  IF EXISTS (SELECT 1 FROM jsonb_object_keys(p_items) x(id) WHERE NOT EXISTS (
    SELECT 1 FROM public.medicamentos m WHERE m.id=x.id::UUID AND m.activo)) THEN
    RAISE EXCEPTION 'Un medicamento no existe o está deshabilitado.';
  END IF;

  v_numero:=nextval('public.pedido_abastecimiento_codigo_seq');
  INSERT INTO public.pedidos_abastecimiento(codigo,solicitante_id,area_origen,area_destino,
    turno,justificacion,notas,estado,solicitud_id,solicitud_datos,iniciativa)
  VALUES('REQ-'||to_char(CURRENT_DATE,'YYYYMMDD')||'-'||lpad(v_numero::TEXT,GREATEST(6,length(v_numero::TEXT)),'0'),
    v_usuario,'FARMACIA','ALMACEN',p_turno,p_justificacion,NULLIF(btrim(p_notas),''),
    'PENDIENTE',p_solicitud_id,v_datos,p_iniciativa) RETURNING * INTO v_pedido;
  INSERT INTO public.pedidos_abastecimiento_items(pedido_id,medicamento_id,cantidad_solicitada)
    SELECT v_pedido.id,x.key::UUID,(x.value::TEXT)::INTEGER FROM jsonb_each(p_items) x ORDER BY x.key;
  SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) INTO v_items
    FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=v_pedido.id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,
    usuario_id,area_origen,area_destino,estado_nuevo,descripcion,detalles_extra)
  VALUES(CASE WHEN p_iniciativa='TRASLADO_ALMACEN' THEN 'INICIO_TRASLADO_ALMACEN' ELSE 'CREACION_PEDIDO' END,v_pedido.id,'pedidos_abastecimiento',v_usuario,'FARMACIA','ALMACEN',
    to_jsonb(v_pedido)||jsonb_build_object('items',v_items),'Creación de solicitud '||v_pedido.codigo,
    jsonb_build_object('solicitud_id',p_solicitud_id,'turno',p_turno,'justificacion',p_justificacion,'items',p_items));
  RETURN to_jsonb(v_pedido)||jsonb_build_object('items',v_items);
END;
$$;

REVOKE ALL ON FUNCTION public.registrar_abastecimiento_interno(UUID,TEXT,TEXT,TEXT,TEXT,JSONB,TEXT) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.crear_pedido_abastecimiento(
  p_solicitud_id UUID,p_area_destino TEXT,p_turno TEXT,p_justificacion TEXT,
  p_notas TEXT DEFAULT NULL,p_items JSONB DEFAULT '{}'::JSONB
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  RETURN public.registrar_abastecimiento_interno(p_solicitud_id,p_area_destino,p_turno,
    p_justificacion,p_notas,p_items,'SOLICITUD_FARMACIA');
END;
$$;
REVOKE ALL ON FUNCTION public.crear_pedido_abastecimiento(UUID,TEXT,TEXT,TEXT,TEXT,JSONB) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.crear_pedido_abastecimiento(UUID,TEXT,TEXT,TEXT,TEXT,JSONB) TO authenticated;

-- El envío iniciado por Almacén crea y despacha en una transacción.
-- La cantidad que no se selecciona permanece en Almacén; Farmacia aún debe contar.
CREATE OR REPLACE FUNCTION public.iniciar_traslado_almacen(
  p_solicitud_id UUID,p_area_destino TEXT,p_turno TEXT,p_justificacion TEXT,
  p_notas TEXT,p_items JSONB,p_modalidad TEXT DEFAULT 'ENTREGA'
) RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_respuesta JSONB;v_cantidades JSONB;v_pedido public.pedidos_abastecimiento%ROWTYPE;
BEGIN
  v_respuesta:=public.registrar_abastecimiento_interno(p_solicitud_id,p_area_destino,p_turno,
    p_justificacion,p_notas,p_items,'TRASLADO_ALMACEN');
  SELECT jsonb_object_agg(i.id::TEXT,i.cantidad_solicitada) INTO v_cantidades
    FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=(v_respuesta->>'id')::UUID;
  PERFORM public.procesar_pedido_abastecimiento((v_respuesta->>'id')::UUID,'TOMAR');
  PERFORM public.procesar_pedido_abastecimiento((v_respuesta->>'id')::UUID,'DESPACHAR',NULL,v_cantidades,p_modalidad,p_notas);
  SELECT * INTO v_pedido FROM public.pedidos_abastecimiento WHERE id=(v_respuesta->>'id')::UUID;
  RETURN to_jsonb(v_pedido)||jsonb_build_object('items',(
    SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=v_pedido.id));
END;
$$;
REVOKE ALL ON FUNCTION public.iniciar_traslado_almacen(UUID,TEXT,TEXT,TEXT,TEXT,JSONB,TEXT) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.iniciar_traslado_almacen(UUID,TEXT,TEXT,TEXT,TEXT,JSONB,TEXT) TO authenticated;

-- Consulta consolidada: el tránsito nunca se suma a disponible en Farmacia.
-- Las reservas de despachos antiguos se restan para no publicar stock sin recibir.
CREATE OR REPLACE FUNCTION public.consultar_stock_ubicaciones(
  p_busqueda TEXT DEFAULT '',p_desde INTEGER DEFAULT 0,p_limite INTEGER DEFAULT 200
) RETURNS TABLE(medicamento_id UUID,nombre TEXT,principio_activo TEXT,gtin TEXT,
  presentacion TEXT,unidad TEXT,activo BOOLEAN,almacen_disponible BIGINT,
  farmacia_disponible BIGINT,en_transito BIGINT,almacen_fisico BIGINT,
  farmacia_fisico BIGINT,pendiente_conciliacion BOOLEAN)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF public.sitra_rol_actual() IS NULL THEN
    RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501';
  END IF;
  IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite<1 OR p_limite>500 THEN
    RAISE EXCEPTION 'Paginación inválida.';
  END IF;
  RETURN QUERY
  WITH mov AS (
    SELECT d.lote_id,
      COALESCE(sum(CASE WHEN p.despacho_en_transito
        THEN d.cantidad-d.cantidad_recibida-d.cantidad_devuelta ELSE 0 END),0)::BIGINT nuevo,
      COALESCE(sum(CASE WHEN NOT p.despacho_en_transito
        THEN d.cantidad-d.cantidad_devuelta ELSE 0 END),0)::BIGINT legado
    FROM public.pedido_abastecimiento_despachos d
    JOIN public.pedidos_abastecimiento_items i ON i.id=d.item_id
    JOIN public.pedidos_abastecimiento p ON p.id=i.pedido_id
    WHERE p.estado='LISTO' AND NOT p.confirmado_farmacia GROUP BY d.lote_id
  ), saldos AS (
    SELECT s.lote_id,
      COALESCE(sum(s.cantidad) FILTER(WHERE s.area_codigo='ALMACEN'),0)::BIGINT almacen,
      COALESCE(sum(s.cantidad) FILTER(WHERE s.area_codigo='FARMACIA'),0)::BIGINT farmacia
    FROM public.inventario_stock s WHERE s.area_codigo IN ('ALMACEN','FARMACIA') GROUP BY s.lote_id
  ), por_producto AS (
    SELECT l.medicamento_id,
      COALESCE(sum(CASE WHEN l.activo AND l.fecha_vencimiento>CURRENT_DATE THEN COALESCE(s.almacen,0) ELSE 0 END),0)::BIGINT ad,
      COALESCE(sum(CASE WHEN l.activo AND l.fecha_vencimiento>CURRENT_DATE
        THEN GREATEST(COALESCE(s.farmacia,0)-COALESCE(mv.legado,0),0) ELSE 0 END),0)::BIGINT fd,
      COALESCE(sum(COALESCE(mv.nuevo,0)+COALESCE(mv.legado,0)),0)::BIGINT tr,
      COALESCE(sum(COALESCE(s.almacen,0)),0)::BIGINT af,
      COALESCE(sum(GREATEST(COALESCE(s.farmacia,0)-COALESCE(mv.legado,0),0)),0)::BIGINT ff,
      COALESCE(bool_or(COALESCE(mv.legado,0)>COALESCE(s.farmacia,0)),false) conciliar
    FROM public.lotes l LEFT JOIN saldos s ON s.lote_id=l.id LEFT JOIN mov mv ON mv.lote_id=l.id
    GROUP BY l.medicamento_id
  )
  SELECT m.id,m.nombre_comercial,m.principio_activo,m.gtin,m.presentacion,m.unidad_presentacion,m.activo,
    CASE WHEN m.activo THEN COALESCE(pp.ad,0) ELSE 0 END,
    CASE WHEN m.activo THEN COALESCE(pp.fd,0) ELSE 0 END,
    COALESCE(pp.tr,0),COALESCE(pp.af,0),COALESCE(pp.ff,0),COALESCE(pp.conciliar,false)
  FROM public.medicamentos m LEFT JOIN por_producto pp ON pp.medicamento_id=m.id
  WHERE COALESCE(p_busqueda,'')='' OR m.nombre_comercial ILIKE '%'||p_busqueda||'%'
    OR m.principio_activo ILIKE '%'||p_busqueda||'%' OR m.gtin ILIKE '%'||p_busqueda||'%'
  ORDER BY lower(m.nombre_comercial),m.id OFFSET p_desde LIMIT p_limite;
END;
$$;
REVOKE ALL ON FUNCTION public.consultar_stock_ubicaciones(TEXT,INTEGER,INTEGER) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_stock_ubicaciones(TEXT,INTEGER,INTEGER) TO authenticated;

NOTIFY pgrst,'reload schema';
COMMIT;


-- INCLUIDA: migracion_diferencias_abastecimiento_2026_10_26.sql
-- Requiere stock en tránsito 25/10/2026. No modifica existencias históricas.
BEGIN;
CREATE TABLE IF NOT EXISTS public.diferencias_abastecimiento(
 id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
 pedido_id UUID NOT NULL REFERENCES public.pedidos_abastecimiento(id),
 reportado_por UUID NOT NULL REFERENCES public.profiles(id),
 estado TEXT NOT NULL CHECK(estado IN ('PENDIENTE','PROPUESTA','RESUELTO','CANCELADO','RECHAZADO')),
 conteo JSONB NOT NULL, motivo TEXT NOT NULL CHECK(length(btrim(motivo)) BETWEEN 1 AND 1000),
 propuesta JSONB, destino TEXT CHECK(destino IN ('ALMACEN','PERDIDA','ENTREGA')),
 justificacion TEXT, version INTEGER NOT NULL DEFAULT 1,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now(), updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS diferencia_activa_pedido ON public.diferencias_abastecimiento(pedido_id)
 WHERE estado IN ('PENDIENTE','PROPUESTA');
CREATE TABLE IF NOT EXISTS public.diferencias_abastecimiento_historial(
 id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
 reporte_id UUID NOT NULL REFERENCES public.diferencias_abastecimiento(id),
 usuario_id UUID NOT NULL REFERENCES public.profiles(id),
 operacion_id UUID NOT NULL, accion TEXT NOT NULL, motivo TEXT NOT NULL,
 datos JSONB NOT NULL, resultado JSONB NOT NULL, created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
 UNIQUE(usuario_id,operacion_id)
);
ALTER TABLE public.diferencias_abastecimiento ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.diferencias_abastecimiento_historial ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.diferencias_abastecimiento,public.diferencias_abastecimiento_historial FROM PUBLIC,anon,authenticated;

ALTER TABLE public.pedido_abastecimiento_despachos ADD COLUMN IF NOT EXISTS cantidad_perdida INTEGER NOT NULL DEFAULT 0;
ALTER TABLE public.pedido_abastecimiento_despachos DROP CONSTRAINT IF EXISTS despacho_conteo_check;
ALTER TABLE public.pedido_abastecimiento_despachos ADD CONSTRAINT despacho_conteo_check
 CHECK(cantidad_recibida>=0 AND cantidad_devuelta>=0 AND cantidad_perdida>=0
 AND cantidad_recibida+cantidad_devuelta+cantidad_perdida<=cantidad);

-- La ruta antigua queda privada y se protege la recepción con reportes abiertos.
DO $$ BEGIN
 IF to_regprocedure('public.procesar_abastecimiento_sin_reporte(uuid,text,text,jsonb,text,text)') IS NULL THEN
  ALTER FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT)
   RENAME TO procesar_abastecimiento_sin_reporte;
 END IF;
END $$;
REVOKE ALL ON FUNCTION public.procesar_abastecimiento_sin_reporte(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.procesar_pedido_abastecimiento(
 p_pedido_id UUID,p_accion TEXT,p_motivo TEXT DEFAULT NULL,p_cantidades JSONB DEFAULT '{}',
 p_modalidad TEXT DEFAULT NULL,p_notas TEXT DEFAULT NULL) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM 1 FROM public.pedidos_abastecimiento WHERE id=p_pedido_id FOR UPDATE;
 IF p_accion='RECIBIR' AND EXISTS(SELECT 1 FROM public.diferencias_abastecimiento
  WHERE pedido_id=p_pedido_id AND estado IN ('PENDIENTE','PROPUESTA')) THEN
  RAISE EXCEPTION 'Hay un reporte pendiente. Revise Diferencias e historial antes de recibir.';
 END IF;
 PERFORM public.procesar_abastecimiento_sin_reporte(p_pedido_id,p_accion,p_motivo,p_cantidades,p_modalidad,p_notas);
END $$;
REVOKE ALL ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.procesar_pedido_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.huella_stock_diferencia(p_pedido UUID) RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT md5(COALESCE(string_agg(to_jsonb(s)::text,'|' ORDER BY s.lote_id,s.area_codigo),''))
 FROM public.inventario_stock s WHERE s.area_codigo IN ('ALMACEN','FARMACIA')
 AND s.lote_id IN(SELECT l.id FROM public.lotes l JOIN public.pedidos_abastecimiento_items i
 ON i.medicamento_id=l.medicamento_id WHERE i.pedido_id=p_pedido)
$$;
REVOKE ALL ON FUNCTION public.huella_stock_diferencia(UUID) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.gestionar_diferencia_abastecimiento(
 p_pedido_id UUID,p_accion TEXT,p_motivo TEXT,p_cantidades JSONB DEFAULT '{}',
 p_destino TEXT DEFAULT NULL,p_version INTEGER DEFAULT 0,p_operacion_id UUID DEFAULT NULL,
 p_saldo_version TEXT DEFAULT NULL) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 v_actor UUID:=auth.uid(); v_rol TEXT; v_p public.pedidos_abastecimiento%ROWTYPE;
 v_r public.diferencias_abastecimiento%ROWTYPE; v_h RECORD; v_i RECORD; v_d RECORD;
 v_datos JSONB; v_resultado JSONB; v_antes JSONB; v_conteo JSONB; v_destino TEXT;
 v_n INTEGER; v_restante INTEGER; v_aceptado INTEGER; v_diferencia INTEGER; v_evento TEXT;
BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=v_actor AND activo;
 IF v_actor IS NULL OR v_rol IS NULL OR v_rol NOT IN ('FARMACIA','ALMACEN','ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Su usuario no puede gestionar diferencias.'; END IF;
 IF p_operacion_id IS NULL THEN RAISE EXCEPTION 'Falta la clave de la operación.'; END IF;
 IF p_accion IS NULL OR p_accion NOT IN ('REPORTAR','CANCELAR','RECHAZAR','RESOLVER','CONFIRMAR','DEVOLVER_PROPUESTA') THEN
  RAISE EXCEPTION 'Acción no válida.'; END IF;
 IF p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000 THEN
  RAISE EXCEPTION 'Escriba una justificación de hasta 1000 caracteres.'; END IF;
 v_datos:=jsonb_build_object('pedido',p_pedido_id,'accion',p_accion,'motivo',btrim(p_motivo),
  'cantidades',p_cantidades,'destino',p_destino,'version',p_version,'saldo_version',p_saldo_version);
 PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||p_operacion_id::text,0));
 SELECT * INTO v_h FROM public.diferencias_abastecimiento_historial WHERE usuario_id=v_actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_h.datos<>v_datos THEN RAISE EXCEPTION 'La clave ya corresponde a otra operación.'; END IF;
  RETURN v_h.resultado;
 END IF;
 SELECT * INTO v_p FROM public.pedidos_abastecimiento WHERE id=p_pedido_id FOR UPDATE;
 IF NOT FOUND OR v_p.estado<>'LISTO' OR NOT v_p.despacho_en_transito THEN
  RAISE EXCEPTION 'El pedido debe estar en tránsito y pendiente de recepción.'; END IF;
 SELECT * INTO v_r FROM public.diferencias_abastecimiento WHERE pedido_id=p_pedido_id
 AND estado IN ('PENDIENTE','PROPUESTA') FOR UPDATE;
 IF p_accion='REPORTAR' THEN
  IF v_rol NOT IN ('FARMACIA','ADMINISTRADOR') THEN RAISE EXCEPTION 'Solo Farmacia reporta su conteo.'; END IF;
  IF v_r.id IS NOT NULL THEN RAISE EXCEPTION 'Ya existe un reporte abierto.'; END IF;
  v_conteo:=p_cantidades;
 ELSE
  IF v_r.id IS NULL OR v_r.version<>p_version THEN RAISE EXCEPTION 'El reporte cambió. Actualice antes de continuar.'; END IF;
  IF p_accion IN ('CANCELAR','CONFIRMAR','DEVOLVER_PROPUESTA') AND v_rol<>'ADMINISTRADOR'
   AND (v_rol<>'FARMACIA' OR v_r.reportado_por<>v_actor) THEN
   RAISE EXCEPTION 'Solo quien reportó en Farmacia puede realizar esta acción.'; END IF;
  IF p_accion IN ('RESOLVER','RECHAZAR') AND v_rol NOT IN ('ALMACEN','ADMINISTRADOR') THEN
   RAISE EXCEPTION 'Solo Almacén revisa y soluciona.'; END IF;
  v_conteo:=CASE WHEN p_accion='RESOLVER' THEN p_cantidades ELSE v_r.propuesta END;
 END IF;
 IF p_accion IN ('REPORTAR','RESOLVER') THEN
  IF v_conteo IS NULL OR jsonb_typeof(v_conteo)<>'object' THEN RAISE EXCEPTION 'Conteo no válido.'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(v_conteo))<>(SELECT count(*) FROM public.pedidos_abastecimiento_items WHERE pedido_id=p_pedido_id)
   OR EXISTS(SELECT 1 FROM jsonb_each(v_conteo) x WHERE jsonb_typeof(x.value)<>'number' OR x.value::text !~ '^[0-9]+$'
    OR x.value::numeric>2147483647 OR NOT EXISTS(SELECT 1 FROM public.pedidos_abastecimiento_items i
     WHERE i.pedido_id=p_pedido_id AND i.id::text=x.key AND x.value::numeric<=i.cantidad_despachada)) THEN
   RAISE EXCEPTION 'Revise cada cantidad: debe estar entre cero y lo despachado.'; END IF;
 END IF;
 v_antes:=to_jsonb(v_r);
 IF p_accion='REPORTAR' THEN
  IF NOT EXISTS(SELECT 1 FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=p_pedido_id
   AND (v_conteo->>i.id::text)::integer<i.cantidad_despachada) THEN RAISE EXCEPTION 'El conteo es conforme: utilice recepción conforme.'; END IF;
  INSERT INTO public.diferencias_abastecimiento(pedido_id,reportado_por,estado,conteo,motivo)
   VALUES(p_pedido_id,v_actor,'PENDIENTE',v_conteo,btrim(p_motivo)) RETURNING * INTO v_r;
 ELSIF p_accion IN ('CANCELAR','RECHAZAR') THEN
  UPDATE public.diferencias_abastecimiento SET estado=CASE WHEN p_accion='CANCELAR' THEN 'CANCELADO' ELSE 'RECHAZADO' END,
   version=version+1,updated_at=now() WHERE id=v_r.id RETURNING * INTO v_r;
 ELSIF p_accion='DEVOLVER_PROPUESTA' THEN
  IF v_r.estado<>'PROPUESTA' THEN RAISE EXCEPTION 'No hay propuesta que revisar.'; END IF;
  UPDATE public.diferencias_abastecimiento SET estado='PENDIENTE',propuesta=NULL,destino=NULL,justificacion=NULL,
   version=version+1,updated_at=now() WHERE id=v_r.id RETURNING * INTO v_r;
 ELSE
  IF p_accion='RESOLVER' THEN
   IF v_r.estado<>'PENDIENTE' THEN RAISE EXCEPTION 'Farmacia debe responder primero a la propuesta vigente.'; END IF;
   IF p_destino IS NULL OR p_destino NOT IN ('ALMACEN','PERDIDA','ENTREGA') THEN RAISE EXCEPTION 'Seleccione una solución.'; END IF;
   IF p_destino='ENTREGA' AND EXISTS(SELECT 1 FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=p_pedido_id
    AND (v_conteo->>i.id::text)::integer<>i.cantidad_despachada) THEN RAISE EXCEPTION 'La entrega pendiente requiere confirmar el total despachado.'; END IF;
   UPDATE public.diferencias_abastecimiento SET propuesta=v_conteo,destino=p_destino,justificacion=btrim(p_motivo),
    version=version+1,updated_at=now() WHERE id=v_r.id RETURNING * INTO v_r;
   IF v_conteo<>v_r.conteo THEN
    UPDATE public.diferencias_abastecimiento SET estado='PROPUESTA' WHERE id=v_r.id RETURNING * INTO v_r;
   END IF;
  ELSE
   IF v_r.estado<>'PROPUESTA' THEN RAISE EXCEPTION 'No hay propuesta pendiente de confirmación.'; END IF;
   v_conteo:=v_r.propuesta;
  END IF;
  IF v_r.estado<>'PROPUESTA' OR p_accion='CONFIRMAR' THEN
   -- La vista previa se invalida si otra operación alteró estos lotes.
   LOCK TABLE public.inventario_stock IN SHARE ROW EXCLUSIVE MODE;
   PERFORM 1 FROM public.inventario_stock s WHERE s.lote_id IN(
    SELECT d.lote_id FROM public.pedido_abastecimiento_despachos d JOIN public.pedidos_abastecimiento_items i ON i.id=d.item_id
    WHERE i.pedido_id=p_pedido_id) ORDER BY s.lote_id,s.area_codigo FOR UPDATE;
   IF p_saldo_version IS NULL OR p_saldo_version<>public.huella_stock_diferencia(p_pedido_id) THEN
    RAISE EXCEPTION 'El stock cambió desde la vista previa. Actualice y revise nuevamente.'; END IF;
   v_destino:=v_r.destino;
   FOR v_i IN SELECT * FROM public.pedidos_abastecimiento_items WHERE pedido_id=p_pedido_id ORDER BY id LOOP
    v_n:=(v_conteo->>v_i.id::text)::integer; v_restante:=v_n;
    IF (SELECT COALESCE(sum(cantidad),0) FROM public.pedido_abastecimiento_despachos WHERE item_id=v_i.id)<>v_i.cantidad_despachada THEN
     RAISE EXCEPTION 'Los lotes no coinciden con el despacho; requiere revisión técnica.'; END IF;
    FOR v_d IN SELECT d.* FROM public.pedido_abastecimiento_despachos d JOIN public.lotes l ON l.id=d.lote_id
     WHERE d.item_id=v_i.id ORDER BY l.fecha_vencimiento,l.id FOR UPDATE OF d LOOP
     IF v_d.cantidad_recibida+v_d.cantidad_devuelta+v_d.cantidad_perdida<>0 THEN RAISE EXCEPTION 'El lote ya fue conciliado.'; END IF;
     v_aceptado:=LEAST(v_restante,v_d.cantidad); v_diferencia:=v_d.cantidad-v_aceptado;
     IF v_aceptado>0 THEN
      INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad) VALUES(v_d.lote_id,'FARMACIA',v_aceptado)
       ON CONFLICT(lote_id,area_codigo) DO UPDATE SET cantidad=public.inventario_stock.cantidad+EXCLUDED.cantidad,updated_at=now();
     END IF;
     IF v_diferencia>0 AND v_destino='ALMACEN' THEN
      INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad) VALUES(v_d.lote_id,'ALMACEN',v_diferencia)
       ON CONFLICT(lote_id,area_codigo) DO UPDATE SET cantidad=public.inventario_stock.cantidad+EXCLUDED.cantidad,updated_at=now();
     END IF;
     UPDATE public.pedido_abastecimiento_despachos SET cantidad_recibida=v_aceptado,
      cantidad_devuelta=CASE WHEN v_destino='ALMACEN' THEN v_diferencia ELSE 0 END,
      cantidad_perdida=CASE WHEN v_destino='PERDIDA' THEN v_diferencia ELSE 0 END WHERE id=v_d.id;
     INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
      medicamento_id,lote_id,cantidad,descripcion,detalles_extra)
      VALUES('CONCILIACION_LOTE',v_r.id,'diferencias_abastecimiento',v_actor,v_i.medicamento_id,v_d.lote_id,v_d.cantidad,
       btrim(p_motivo),jsonb_build_object('pedido_id',p_pedido_id,'recibido_farmacia',v_aceptado,
       'reintegrado_almacen',CASE WHEN v_destino='ALMACEN' THEN v_diferencia ELSE 0 END,
       'perdida',CASE WHEN v_destino='PERDIDA' THEN v_diferencia ELSE 0 END,'justificacion_almacen',v_r.justificacion));
     v_restante:=v_restante-v_aceptado;
    END LOOP;
    UPDATE public.pedidos_abastecimiento_items SET cantidad_recibida=v_n WHERE id=v_i.id;
   END LOOP;
   UPDATE public.pedidos_abastecimiento SET estado='COMPLETADO',confirmado_farmacia=true,
    responsable_farmacia_id=CASE WHEN p_accion='CONFIRMAR' THEN v_actor ELSE v_r.reportado_por END,
    fecha_confirmacion_farmacia=now(),fecha_recepcion=now(),fecha_completado=now(),
    observacion_recepcion='Conciliado mediante reporte '||v_r.id WHERE id=p_pedido_id;
   UPDATE public.diferencias_abastecimiento SET estado='RESUELTO',version=version+1,updated_at=now() WHERE id=v_r.id RETURNING * INTO v_r;
  END IF;
 END IF;
 v_resultado:=to_jsonb(v_r);
 INSERT INTO public.diferencias_abastecimiento_historial(reporte_id,usuario_id,operacion_id,accion,motivo,datos,resultado)
 VALUES(v_r.id,v_actor,p_operacion_id,p_accion,btrim(p_motivo),v_datos,v_resultado);
 v_evento:='DIFERENCIA_'||p_accion;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
 estado_anterior,estado_nuevo,descripcion,detalles_extra) VALUES(v_evento,v_r.id,'diferencias_abastecimiento',v_actor,
 v_antes,v_resultado,btrim(p_motivo),v_datos);
 RETURN v_resultado;
END $$;
REVOKE ALL ON FUNCTION public.gestionar_diferencia_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,INTEGER,UUID,TEXT) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gestionar_diferencia_abastecimiento(UUID,TEXT,TEXT,JSONB,TEXT,INTEGER,UUID,TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.consultar_diferencias_abastecimiento() RETURNS SETOF JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_rol TEXT; BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=auth.uid() AND activo;
 IF v_rol IS NULL OR v_rol NOT IN ('FARMACIA','ALMACEN','JEFATURA_FARMACIA','ADMINISTRADOR') THEN
 RAISE EXCEPTION 'Su usuario no puede consultar reportes.'; END IF;
 RETURN QUERY SELECT to_jsonb(r)||jsonb_build_object('codigo',p.codigo,'reportante',u.nombre,
 'saldo_version',public.huella_stock_diferencia(p.id),
 'items',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',i.id,'nombre',m.nombre_comercial,
 'despachado',i.cantidad_despachada,'contado',(r.conteo->>i.id::text)::integer,
 'almacen',COALESCE((SELECT sum(s.cantidad) FROM public.inventario_stock s JOIN public.lotes l ON l.id=s.lote_id
 WHERE l.medicamento_id=i.medicamento_id AND s.area_codigo='ALMACEN'),0),
 'farmacia',COALESCE((SELECT sum(s.cantidad) FROM public.inventario_stock s JOIN public.lotes l ON l.id=s.lote_id
 WHERE l.medicamento_id=i.medicamento_id AND s.area_codigo='FARMACIA'),0)) ORDER BY i.id)
 FROM public.pedidos_abastecimiento_items i JOIN public.medicamentos m ON m.id=i.medicamento_id WHERE i.pedido_id=p.id),'[]'),
 'historial',COALESCE((SELECT jsonb_agg(jsonb_build_object('accion',h.accion,'motivo',h.motivo,'fecha',h.created_at,
 'usuario',pr.nombre,'datos',h.datos,'resultado',h.resultado) ORDER BY h.created_at,h.id)
 FROM public.diferencias_abastecimiento_historial h JOIN public.profiles pr ON pr.id=h.usuario_id WHERE h.reporte_id=r.id),'[]'))
 FROM public.diferencias_abastecimiento r JOIN public.pedidos_abastecimiento p ON p.id=r.pedido_id
 JOIN public.profiles u ON u.id=r.reportado_por
 WHERE v_rol<>'FARMACIA' OR r.reportado_por=auth.uid() ORDER BY r.updated_at DESC;
END $$;
REVOKE ALL ON FUNCTION public.consultar_diferencias_abastecimiento() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_diferencias_abastecimiento() TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;


-- INCLUIDA: migracion_hu024_ingresos_atomicos_2026_10_26.sql
-- HU-024: ingreso completo o rollback; correcciones sin reescribir el original.
BEGIN;
CREATE TABLE IF NOT EXISTS public.ingresos_lote(
 lote_id UUID PRIMARY KEY REFERENCES public.lotes(id),
 cantidad_original INTEGER NOT NULL CHECK(cantidad_original>0),
 cantidad_registrada INTEGER NOT NULL CHECK(cantidad_registrada>=0),
 datos_originales JSONB NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.operaciones_ingreso_lote(
 id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
 usuario_id UUID NOT NULL REFERENCES public.profiles(id),operacion_id UUID NOT NULL,
 lote_id UUID NOT NULL REFERENCES public.lotes(id),accion TEXT NOT NULL,
 datos JSONB NOT NULL,resultado JSONB NOT NULL,created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
 UNIQUE(usuario_id,operacion_id)
);
ALTER TABLE public.ingresos_lote ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.operaciones_ingreso_lote ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.ingresos_lote,public.operaciones_ingreso_lote FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.registrar_ingreso_lote_hu024(
 p_operacion_id UUID,p_datos JSONB,p_medicamento JSONB DEFAULT NULL) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor UUID:=auth.uid();v_rol TEXT;v_med UUID;v_lote public.lotes%ROWTYPE;
 v_op RECORD;v_cantidad INTEGER;v_datos JSONB;v_numero TEXT;v_frio BOOLEAN;
BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=v_actor AND activo;
 IF v_actor IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ALMACEN','ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Solo Almacén puede registrar ingresos.'; END IF;
 IF p_operacion_id IS NULL OR p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Ingreso no válido.'; END IF;
 v_datos:=jsonb_build_object('ingreso',p_datos,'medicamento',p_medicamento);
 PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||p_operacion_id::text,0));
 SELECT * INTO v_op FROM public.operaciones_ingreso_lote WHERE usuario_id=v_actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_op.datos<>v_datos OR v_op.accion<>'INGRESO' THEN RAISE EXCEPTION 'La clave de envío corresponde a otro contenido.'; END IF;
  RETURN v_op.resultado;
 END IF;
 IF COALESCE(p_datos->>'cantidad','') !~ '^[0-9]+$' OR (p_datos->>'cantidad')::numeric NOT BETWEEN 1 AND 2147483647 THEN
  RAISE EXCEPTION 'La cantidad debe ser un entero positivo.'; END IF;
 v_cantidad:=(p_datos->>'cantidad')::integer;v_numero:=upper(btrim(p_datos->>'numero_lote'));
 IF v_numero IS NULL OR length(v_numero) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Ingrese un número de lote válido.'; END IF;
 IF p_datos->>'fecha_vencimiento' IS NULL OR (p_datos->>'fecha_vencimiento')::date<=CURRENT_DATE THEN
  RAISE EXCEPTION 'El vencimiento debe ser posterior a hoy.'; END IF;
 IF NULLIF(p_datos->>'fecha_fabricacion','')::date>(p_datos->>'fecha_vencimiento')::date THEN RAISE EXCEPTION 'Fabricación posterior al vencimiento.'; END IF;
 IF p_datos->>'justificacion' IS NULL OR p_datos->>'justificacion' NOT IN ('Compra','Donacion') THEN RAISE EXCEPTION 'Seleccione Compra o Donación.'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_datos) e WHERE e.key IN ('precio_compra','precio_venta') AND e.value<>'null'
  AND (jsonb_typeof(e.value)<>'number' OR e.value::numeric<0 OR e.value::numeric>99999999.99)) THEN
  RAISE EXCEPTION 'El precio debe ser un número entre cero y 99999999.99.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.areas WHERE codigo='ALMACEN' AND activo) THEN RAISE EXCEPTION 'Almacén no está habilitado.'; END IF;
 IF p_medicamento IS NOT NULL THEN
  IF jsonb_typeof(p_medicamento)<>'object' OR NULLIF(btrim(p_medicamento->>'gtin'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'nombre_comercial'),'') IS NULL OR NULLIF(btrim(p_medicamento->>'principio_activo'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'presentacion'),'') IS NULL THEN RAISE EXCEPTION 'Complete los datos del medicamento nuevo.'; END IF;
  IF COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1)<=0
   OR COALESCE((p_medicamento->>'precio_kairos')::numeric,0)<0
   OR COALESCE((p_medicamento->>'temperatura_min')::numeric,2)>COALESCE((p_medicamento->>'temperatura_max')::numeric,8) THEN
   RAISE EXCEPTION 'Revise presentación, precio y rango de temperatura del medicamento.'; END IF;
  INSERT INTO public.medicamentos(gtin,nombre_comercial,principio_activo,presentacion,laboratorio,cod_art,
   registro_sanitario,unidad_presentacion,cantidad_por_presentacion,requiere_cadena_frio,temperatura_min,temperatura_max,precio_kairos)
  VALUES(btrim(p_medicamento->>'gtin'),btrim(p_medicamento->>'nombre_comercial'),btrim(p_medicamento->>'principio_activo'),
   btrim(p_medicamento->>'presentacion'),NULLIF(btrim(p_medicamento->>'laboratorio'),''),NULLIF(btrim(p_medicamento->>'cod_art'),''),
   NULLIF(btrim(p_medicamento->>'registro_sanitario'),''),COALESCE(NULLIF(btrim(p_medicamento->>'unidad_presentacion'),''),'unidad'),
   COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1),COALESCE((p_medicamento->>'requiere_cadena_frio')::boolean,false),
   COALESCE((p_medicamento->>'temperatura_min')::numeric,2),COALESCE((p_medicamento->>'temperatura_max')::numeric,8),
   (p_medicamento->>'precio_kairos')::numeric) RETURNING id INTO v_med;
 ELSE v_med:=(p_datos->>'medicamento_id')::uuid;
 END IF;
 SELECT requiere_cadena_frio INTO v_frio FROM public.medicamentos WHERE id=v_med AND activo FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no existe o está inhabilitado.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(v_med::text||':'||v_numero,0));
 IF EXISTS(SELECT 1 FROM public.lotes WHERE medicamento_id=v_med AND upper(btrim(numero_lote))=v_numero) THEN
  RAISE EXCEPTION 'Este lote ya existe para el producto. Consulte Ingresos y correcciones; no registre otro ingreso.'; END IF;
 INSERT INTO public.lotes(medicamento_id,numero_lote,fecha_fabricacion,fecha_vencimiento,laboratorio,proveedor,
  precio_compra,precio_venta,num_boleta,justificacion,temperatura_recepcion,observaciones)
 VALUES(v_med,v_numero,NULLIF(p_datos->>'fecha_fabricacion','')::date,(p_datos->>'fecha_vencimiento')::date,
  NULLIF(btrim(p_datos->>'laboratorio'),''),NULLIF(btrim(p_datos->>'proveedor'),''),
  (p_datos->>'precio_compra')::numeric,(p_datos->>'precio_venta')::numeric,NULLIF(btrim(p_datos->>'num_boleta'),''),
  p_datos->>'justificacion',(p_datos->>'temperatura_recepcion')::numeric,NULLIF(btrim(p_datos->>'observaciones'),'')) RETURNING * INTO v_lote;
 INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad) VALUES(v_lote.id,'ALMACEN',v_cantidad);
 INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
  VALUES(v_lote.id,v_cantidad,v_cantidad,to_jsonb(v_lote));
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
  medicamento_id,lote_id,area_destino,cantidad,descripcion,estado_nuevo,detalles_extra)
 VALUES('INGRESO_ALMACEN',v_lote.id,'lotes',v_actor,v_med,v_lote.id,'ALMACEN',v_cantidad,
  'Ingreso completo de lote y stock en Almacén',to_jsonb(v_lote),jsonb_build_object('cantidad',v_cantidad,
  'documento',v_lote.num_boleta,'precio_compra',v_lote.precio_compra,'justificacion',v_lote.justificacion));
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(v_actor,p_operacion_id,v_lote.id,'INGRESO',v_datos,to_jsonb(v_lote));
 RETURN to_jsonb(v_lote);
END $$;

CREATE OR REPLACE FUNCTION public.huella_ingreso_lote(p_lote UUID) RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT md5(to_jsonb(l)::text||COALESCE(to_jsonb(i)::text,'')||COALESCE((SELECT string_agg(to_jsonb(s)::text,'|' ORDER BY s.area_codigo)
 FROM public.inventario_stock s WHERE s.lote_id=l.id),'')) FROM public.lotes l LEFT JOIN public.ingresos_lote i ON i.lote_id=l.id WHERE l.id=p_lote
$$;

CREATE OR REPLACE FUNCTION public.corregir_ingreso_lote_hu024(p_lote_id UUID,p_total INTEGER,p_ubicacion TEXT,
 p_motivo TEXT,p_version TEXT,p_operacion_id UUID) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor UUID:=auth.uid();v_rol TEXT;v_l public.lotes%ROWTYPE;v_i public.ingresos_lote%ROWTYPE;
 v_a RECORD;v_op RECORD;v_delta INTEGER;v_datos JSONB;v_antes JSONB;v_resultado JSONB;
BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=v_actor AND activo;
 IF v_actor IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ALMACEN','ADMINISTRADOR') THEN RAISE EXCEPTION 'Solo Almacén puede corregir ingresos.'; END IF;
 IF p_operacion_id IS NULL OR p_total IS NULL OR p_total<0 OR p_motivo IS NULL
  OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Indique una cantidad válida y una justificación de hasta 1000 caracteres.'; END IF;
 v_datos:=jsonb_build_object('lote',p_lote_id,'total',p_total,'ubicacion',p_ubicacion,'motivo',btrim(p_motivo),'version',p_version);
 PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||p_operacion_id::text,0));
 SELECT * INTO v_op FROM public.operaciones_ingreso_lote WHERE usuario_id=v_actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_op.datos<>v_datos OR v_op.accion<>'CORRECCION' THEN RAISE EXCEPTION 'La clave corresponde a otra operación.'; END IF;
  RETURN v_op.resultado;
 END IF;
 -- Serializa el ajuste frente a los despachos y recepciones, sin cambiar sus RPC.
 LOCK TABLE public.inventario_stock IN EXCLUSIVE MODE;
 SELECT * INTO v_l FROM public.lotes WHERE id=p_lote_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El lote no existe.'; END IF;
 IF p_version IS NULL OR p_version<>public.huella_ingreso_lote(p_lote_id) THEN RAISE EXCEPTION 'El lote o stock cambió. Actualice y revise la preconfirmación.'; END IF;
 SELECT * INTO v_i FROM public.ingresos_lote WHERE lote_id=p_lote_id FOR UPDATE;
 IF NOT FOUND THEN
  -- Compatibilidad: se requiere exactamente una entrada histórica auditada.
  SELECT count(*) n,max(cantidad) cantidad INTO v_a FROM public.auditoria_trazabilidad
   WHERE lote_id=p_lote_id AND tipo_evento='INGRESO_ALMACEN';
  IF v_a.n<>1 OR v_a.cantidad IS NULL OR v_a.cantidad<=0 THEN
   RAISE EXCEPTION 'El ingreso histórico no tiene una cantidad original inequívoca. Requiere conciliación; no se inferirá del stock restante.'; END IF;
  INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
   VALUES(p_lote_id,v_a.cantidad,v_a.cantidad,to_jsonb(v_l)) RETURNING * INTO v_i;
 END IF;
 v_delta:=p_total-v_i.cantidad_registrada;
 IF v_delta=0 THEN RAISE EXCEPTION 'La cantidad no cambió.'; END IF;
 IF p_ubicacion IS NULL OR p_ubicacion NOT IN ('ALMACEN','FARMACIA') OR (v_delta>0 AND p_ubicacion<>'ALMACEN') THEN
  RAISE EXCEPTION 'Los aumentos se guardan en Almacén; los descuentos deben indicar la ubicación verificada.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.areas WHERE codigo=p_ubicacion) THEN RAISE EXCEPTION 'Ubicación no válida.'; END IF;
 v_antes:=to_jsonb(v_i)||jsonb_build_object('stock',COALESCE((SELECT jsonb_object_agg(area_codigo,cantidad) FROM public.inventario_stock WHERE lote_id=p_lote_id),'{}'));
 IF v_delta>0 THEN
  INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad) VALUES(p_lote_id,'ALMACEN',v_delta)
   ON CONFLICT(lote_id,area_codigo) DO UPDATE SET cantidad=public.inventario_stock.cantidad+EXCLUDED.cantidad,updated_at=now();
 ELSE
  -- No tocar tránsito, áreas, consumo ni cantidades declaradas en recepciones.
  IF p_ubicacion='FARMACIA' AND EXISTS(SELECT 1 FROM public.pedido_abastecimiento_despachos d JOIN public.pedidos_abastecimiento_items i ON i.id=d.item_id
   JOIN public.pedidos_abastecimiento p ON p.id=i.pedido_id WHERE d.lote_id=p_lote_id AND p.estado='LISTO' AND NOT p.despacho_en_transito) THEN
   RAISE EXCEPTION 'Hay una recepción histórica pendiente: concilie antes de descontar Farmacia.'; END IF;
  UPDATE public.inventario_stock SET cantidad=cantidad+v_delta,updated_at=now()
   WHERE lote_id=p_lote_id AND area_codigo=p_ubicacion AND cantidad>=-v_delta;
  IF NOT FOUND THEN RAISE EXCEPTION 'Stock insuficiente en la ubicación elegida. Verifique la diferencia; no se descontarán unidades distribuidas, consumidas o en tránsito.'; END IF;
 END IF;
 UPDATE public.ingresos_lote SET cantidad_registrada=p_total WHERE lote_id=p_lote_id;
 v_resultado:=jsonb_build_object('lote_id',p_lote_id,'cantidad_original',v_i.cantidad_original,'cantidad_registrada',p_total,
  'diferencia',v_delta,'ubicacion',p_ubicacion);
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
  medicamento_id,lote_id,area_origen,area_destino,cantidad,descripcion,estado_anterior,estado_nuevo,detalles_extra)
 VALUES('AJUSTE_INGRESO_LOTE',p_lote_id,'ingresos_lote',v_actor,v_l.medicamento_id,p_lote_id,
  CASE WHEN v_delta<0 THEN p_ubicacion ELSE NULL END,CASE WHEN v_delta>0 THEN 'ALMACEN' ELSE NULL END,
  abs(v_delta),btrim(p_motivo),v_antes,v_resultado,jsonb_build_object('delta',v_delta,'documento_original',v_l.num_boleta,'precio_original',v_l.precio_compra));
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(v_actor,p_operacion_id,p_lote_id,'CORRECCION',v_datos,v_resultado);
 RETURN v_resultado;
END $$;

CREATE OR REPLACE FUNCTION public.consultar_ingresos_hu024() RETURNS SETOF JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_rol TEXT;BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=auth.uid() AND activo;
 IF v_rol IS NULL OR v_rol NOT IN ('ALMACEN','JEFATURA_FARMACIA','ADMINISTRADOR') THEN RAISE EXCEPTION 'No puede consultar ingresos.'; END IF;
 RETURN QUERY SELECT to_jsonb(l)||jsonb_build_object('nombre',m.nombre_comercial,'cantidad_original',
 COALESCE(i.cantidad_original,CASE WHEN a.n=1 THEN a.cantidad END),'cantidad_registrada',
 COALESCE(i.cantidad_registrada,CASE WHEN a.n=1 THEN a.cantidad END),'version',public.huella_ingreso_lote(l.id),
 'almacen',COALESCE((SELECT cantidad FROM public.inventario_stock WHERE lote_id=l.id AND area_codigo='ALMACEN'),0),
 'farmacia',COALESCE((SELECT cantidad FROM public.inventario_stock WHERE lote_id=l.id AND area_codigo='FARMACIA'),0),
 'historial',COALESCE((SELECT jsonb_agg(jsonb_build_object('evento',au.tipo_evento,'cantidad',au.cantidad,
  'motivo',au.descripcion,'fecha',au.fecha,'usuario',pr.nombre,'antes',au.estado_anterior,'despues',au.estado_nuevo,'datos',au.detalles_extra)
  ORDER BY au.fecha,au.id) FROM public.auditoria_trazabilidad au LEFT JOIN public.profiles pr ON pr.id=au.usuario_id
  WHERE au.lote_id=l.id AND au.tipo_evento IN ('INGRESO_ALMACEN','AJUSTE_INGRESO_LOTE')),'[]'))
 FROM public.lotes l JOIN public.medicamentos m ON m.id=l.medicamento_id LEFT JOIN public.ingresos_lote i ON i.lote_id=l.id
 LEFT JOIN LATERAL(SELECT count(*) n,max(cantidad) cantidad FROM public.auditoria_trazabilidad WHERE lote_id=l.id AND tipo_evento='INGRESO_ALMACEN') a ON true
 ORDER BY l.fecha_ingreso DESC,l.id;
END $$;
REVOKE ALL ON FUNCTION public.registrar_ingreso_lote_hu024(UUID,JSONB,JSONB),
 public.corregir_ingreso_lote_hu024(UUID,INTEGER,TEXT,TEXT,TEXT,UUID),public.consultar_ingresos_hu024() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.registrar_ingreso_lote_hu024(UUID,JSONB,JSONB),
 public.corregir_ingreso_lote_hu024(UUID,INTEGER,TEXT,TEXT,TEXT,UUID),public.consultar_ingresos_hu024() TO authenticated;
REVOKE ALL ON FUNCTION public.huella_ingreso_lote(UUID) FROM PUBLIC,anon,authenticated;
-- Todo ingreso/ajuste de clientes debe llevar auditoría en una transacción.
REVOKE INSERT,UPDATE,DELETE ON public.lotes FROM authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.inventario_stock FROM authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;


-- INCLUIDA: migracion_kits_por_area_2026_10_26.sql
-- HU-017/018/019: plantillas por área, permisos y disponibilidad real.
-- Aplicar después de HU-012, usuarios/colegiatura y stock en tránsito (25/10).
-- Sustituye las RPC antiguas de kits; no requiere reinstalar la migración del 22/10.
-- No toca existencias, dispensaciones ni credenciales. No ejecutar el setup en producción.
BEGIN;

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS puede_gestionar_kits BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.kits ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();
CREATE UNIQUE INDEX IF NOT EXISTS uq_kit_medicamento ON public.kit_items(kit_id,medicamento_id);
CREATE INDEX IF NOT EXISTS idx_kits_area_destino ON public.kits(area_destino);

-- Cargo y rol son independientes: el permiso adicional solo corresponde a personal asistencial.
CREATE OR REPLACE FUNCTION public.cargo_habilitado_kits(p_cargo TEXT)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT translate(lower(btrim(COALESCE(p_cargo,''))), 'áéíóú','aeiou') IN
 ('tecnica','tecnico','tecnica de enfermeria','tecnico de enfermeria',
 'enfermera','enfermero','licenciada en enfermeria','licenciado en enfermeria');
$$;

-- Protege el permiso incluso ante clientes antiguos y cambios directos de cargo/rol.
CREATE OR REPLACE FUNCTION public.proteger_permiso_kits()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.puede_gestionar_kits AND COALESCE(auth.role(),'')<>'service_role'
      AND public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
     RAISE EXCEPTION 'Solo Administrador puede asignar permisos de kits.' USING ERRCODE='42501';
   END IF;
 ELSIF NEW.puede_gestionar_kits IS DISTINCT FROM OLD.puede_gestionar_kits THEN
   IF COALESCE(auth.role(),'')<>'service_role'
      AND public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
     RAISE EXCEPTION 'Solo Administrador puede asignar permisos de kits.' USING ERRCODE='42501';
   END IF;
 END IF;
 IF NEW.rol IS DISTINCT FROM 'ENFERMERIA' OR NOT public.cargo_habilitado_kits(NEW.cargo) THEN
   NEW.puede_gestionar_kits:=false;
 END IF;
 RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS proteger_permiso_kits ON public.profiles;
CREATE TRIGGER proteger_permiso_kits BEFORE INSERT OR UPDATE ON public.profiles
 FOR EACH ROW EXECUTE FUNCTION public.proteger_permiso_kits();

-- La relación UUID evita confundir el código visible editable con la pertenencia real.
CREATE OR REPLACE FUNCTION public.puede_consultar_area_kits(p_area TEXT)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.activo AND
 (p.rol IN ('ADMINISTRADOR','JEFATURA_FARMACIA','FARMACIA') OR
 (p.rol='ENFERMERIA' AND EXISTS(SELECT 1 FROM public.profile_areas pa JOIN public.areas a ON a.id=pa.area_id
   WHERE pa.profile_id=p.id AND a.codigo=p_area))));
$$;
CREATE OR REPLACE FUNCTION public.puede_gestionar_area_kits(p_area TEXT)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.activo AND
 (p.rol='ADMINISTRADOR' OR (p.rol='ENFERMERIA' AND p.puede_gestionar_kits
 AND public.cargo_habilitado_kits(p.cargo)
 AND EXISTS(SELECT 1 FROM public.profile_areas pa JOIN public.areas a ON a.id=pa.area_id
   WHERE pa.profile_id=p.id AND a.codigo=p_area))));
$$;

-- Contexto fresco de sesión: áreas autorizadas (también históricas) y capacidad de escritura.
CREATE OR REPLACE FUNCTION public.contexto_kits_por_area()
RETURNS JSONB LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_perfil public.profiles%ROWTYPE; v_areas JSONB;
BEGIN
 SELECT * INTO v_perfil FROM public.profiles WHERE id=auth.uid() AND activo;
 IF NOT FOUND OR v_perfil.rol IS NULL OR v_perfil.rol NOT IN ('ADMINISTRADOR','JEFATURA_FARMACIA','FARMACIA','ENFERMERIA') THEN
   RAISE EXCEPTION 'No tienes permisos para consultar kits.' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',a.id,'codigo',a.codigo,
   'codigo_interno',a.codigo_interno,'nombre',a.nombre,'activo',a.activo) ORDER BY a.nombre),'[]')
 INTO v_areas FROM public.areas a WHERE public.puede_consultar_area_kits(a.codigo);
 RETURN jsonb_build_object('rol',v_perfil.rol,'puede_gestionar',
   v_perfil.rol='ADMINISTRADOR' OR (v_perfil.rol='ENFERMERIA' AND v_perfil.puede_gestionar_kits
   AND public.cargo_habilitado_kits(v_perfil.cargo)), 'areas',v_areas);
END; $$;

-- Lectura paginada del permiso para integrar el formulario administrativo sin perder colegiatura.
CREATE OR REPLACE FUNCTION public.listar_permisos_kits(p_desde INTEGER DEFAULT 0,p_limite INTEGER DEFAULT 200)
RETURNS TABLE(id UUID,puede_gestionar_kits BOOLEAN)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
   RAISE EXCEPTION 'Solo Administrador puede consultar permisos.' USING ERRCODE='42501'; END IF;
 IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Paginación inválida.'; END IF;
 RETURN QUERY SELECT p.id,p.puede_gestionar_kits FROM public.profiles p ORDER BY p.id OFFSET p_desde LIMIT p_limite;
END; $$;

-- Helper privado: cambia y audita el permiso dentro de la misma transacción que el perfil.
CREATE OR REPLACE FUNCTION public.asignar_permiso_kits(p_admin UUID,p_usuario UUID,p_permiso BOOLEAN)
RETURNS VOID LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_perfil public.profiles%ROWTYPE;
BEGIN
 IF p_permiso IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=p_admin AND activo AND rol='ADMINISTRADOR') THEN
   RAISE EXCEPTION 'Solo Administrador puede asignar permisos.' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT v_perfil FROM public.profiles WHERE id=p_usuario FOR UPDATE;
 IF p_permiso AND (v_perfil.rol IS DISTINCT FROM 'ENFERMERIA' OR NOT public.cargo_habilitado_kits(v_perfil.cargo)) THEN
   RAISE EXCEPTION 'El permiso de kits solo se habilita para Técnica o Enfermera con rol Enfermería / Técnico.'; END IF;
 IF p_permiso AND NOT EXISTS(SELECT 1 FROM public.profile_areas WHERE profile_id=p_usuario) THEN
   RAISE EXCEPTION 'Asigna al menos un área antes de permitir gestionar kits.'; END IF;
 IF v_perfil.puede_gestionar_kits IS DISTINCT FROM p_permiso THEN
   UPDATE public.profiles SET puede_gestionar_kits=p_permiso,updated_at=now() WHERE id=p_usuario;
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
      estado_anterior,estado_nuevo,descripcion)
   VALUES('USUARIO_PERMISO_KITS',p_usuario,'profiles',p_admin,
      jsonb_build_object('puede_gestionar_kits',v_perfil.puede_gestionar_kits),
      jsonb_build_object('puede_gestionar_kits',p_permiso),'Asignación administrativa de gestión de kits por área');
 END IF;
END; $$;

-- Reutiliza el contrato vigente de usuarios: mantiene reglas de último administrador y colegiatura.
CREATE OR REPLACE FUNCTION public.administrar_usuario_con_kits(p_accion TEXT,p_id UUID,p_datos JSONB DEFAULT '{}')
RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
   RAISE EXCEPTION 'Solo Administrador puede gestionar usuarios.' USING ERRCODE='42501'; END IF;
 IF p_accion='EDITAR' AND jsonb_typeof(p_datos->'puede_gestionar_kits') IS DISTINCT FROM 'boolean' THEN
   RAISE EXCEPTION 'Indica el permiso de kits como verdadero o falso.'; END IF;
 PERFORM public.administrar_usuario_hu020(p_accion,p_id,p_datos);
 IF p_accion='EDITAR' THEN
   PERFORM public.asignar_permiso_kits(auth.uid(),p_id,(p_datos->>'puede_gestionar_kits')::BOOLEAN);
 END IF;
 RETURN p_id;
END; $$;
-- Conserva el nombre que ya utiliza la Edge Function: no exige volver a desplegarla.
CREATE OR REPLACE FUNCTION public.registrar_perfil_usuario_hu021(p_admin_id UUID,p_id UUID,p_datos JSONB)
RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_normal JSONB; v_despues JSONB;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=p_admin_id AND activo AND rol='ADMINISTRADOR') THEN
   RAISE EXCEPTION 'Solo Administrador puede crear usuarios.' USING ERRCODE='42501'; END IF;
 IF p_datos ? 'puede_gestionar_kits' AND jsonb_typeof(p_datos->'puede_gestionar_kits') IS DISTINCT FROM 'boolean' THEN
   RAISE EXCEPTION 'Indica el permiso de kits como verdadero o falso.'; END IF;
 PERFORM pg_advisory_xact_lock(12020,2);
 v_normal:=public.hu021_normalizar_perfil(p_datos,p_id);
 BEGIN
   UPDATE public.profiles SET nombres=v_normal->>'nombres',apellidos=v_normal->>'apellidos',
     nombre=v_normal->>'nombre',nombre_usuario=v_normal->>'nombre_usuario',cargo=v_normal->>'cargo',
     rol=v_normal->>'rol',colegio_codigo=v_normal->>'colegio_codigo',
     numero_colegiatura=v_normal->>'numero_colegiatura',especialidad_codigo=v_normal->>'especialidad_codigo',
     areas_asignadas=ARRAY(SELECT jsonb_array_elements_text(v_normal->'areas')),activo=true,updated_at=now()
   WHERE id=p_id AND activo=false;
 EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Ese nombre de usuario ya está registrado.';
 END;
 IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró el perfil pendiente de la nueva cuenta.'; END IF;
 PERFORM public.asignar_permiso_kits(p_admin_id,p_id,COALESCE((p_datos->>'puede_gestionar_kits')::BOOLEAN,false));
 SELECT to_jsonb(p)-'fcm_token'-'correo_drive' INTO v_despues FROM public.profiles p WHERE p.id=p_id;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_nuevo,descripcion)
 VALUES('USUARIO_CREAR',p_id,'profiles',p_admin_id,v_despues,'Alta de usuario y permiso de kits por área');
 RETURN p_id;
END; $$;

-- Consulta stock usando las reglas vigentes (vencidos y tránsito excluidos de disponible).
-- La consulta no reserva, traslada ni consume unidades.
CREATE OR REPLACE FUNCTION public.medicamentos_para_kits(p_busqueda TEXT DEFAULT '',p_desde INTEGER DEFAULT 0,p_limite INTEGER DEFAULT 100)
RETURNS TABLE(id UUID,nombre TEXT,presentacion TEXT,laboratorio TEXT,activo BOOLEAN,
 farmacia BIGINT,almacen BIGINT,transito BIGINT)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM public.contexto_kits_por_area();
 RETURN QUERY SELECT s.medicamento_id,s.nombre,s.presentacion,m.laboratorio,s.activo,
 s.farmacia_disponible,s.almacen_disponible,s.en_transito
 FROM public.consultar_stock_ubicaciones(p_busqueda,p_desde,p_limite) s
 JOIN public.medicamentos m ON m.id=s.medicamento_id;
END; $$;

-- Mismo contrato de lectura de HU-017, con permisos por pertenencia UUID.
CREATE OR REPLACE FUNCTION public.listar_kits_hu017(p_area TEXT DEFAULT NULL,p_solo_activos BOOLEAN DEFAULT NULL)
RETURNS TABLE(id UUID,nombre TEXT,descripcion TEXT,area_destino TEXT,area_nombre TEXT,
 area_codigo_interno TEXT,activo BOOLEAN,created_at TIMESTAMPTZ,updated_at TIMESTAMPTZ,total_items BIGINT,items JSONB)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM public.contexto_kits_por_area();
 RETURN QUERY SELECT k.id,k.nombre,k.descripcion,k.area_destino,COALESCE(a.nombre,k.area_destino),
 COALESCE(a.codigo_interno,k.area_destino),k.activo,k.created_at,k.updated_at,count(ki.id),
 COALESCE(jsonb_agg(jsonb_build_object('id',ki.id,'medicamento_id',ki.medicamento_id,
 'nombre_comercial',m.nombre_comercial,'presentacion',m.presentacion,'laboratorio',m.laboratorio,
 'cantidad',ki.cantidad,'activo',m.activo) ORDER BY m.nombre_comercial,ki.id)
 FILTER(WHERE ki.id IS NOT NULL),'[]')
 FROM public.kits k LEFT JOIN public.areas a ON a.codigo=k.area_destino
 LEFT JOIN public.kit_items ki ON ki.kit_id=k.id LEFT JOIN public.medicamentos m ON m.id=ki.medicamento_id
 WHERE public.puede_consultar_area_kits(k.area_destino)
 AND (p_area IS NULL OR a.codigo=p_area OR a.id::TEXT=p_area)
 AND (p_solo_activos IS NULL OR k.activo=p_solo_activos)
 GROUP BY k.id,a.nombre,a.codigo_interno ORDER BY k.activo DESC,lower(k.nombre),k.id;
END; $$;

-- Operación atómica: cabecera, composición y auditoría. No actualiza copias de fichas previas.
CREATE OR REPLACE FUNCTION public.administrar_kit_hu018(p_accion TEXT,p_id UUID DEFAULT NULL,p_datos JSONB DEFAULT '{}')
RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_uid UUID:=auth.uid(); v_kit public.kits%ROWTYPE; v_area public.areas%ROWTYPE;
 v_origen public.kits%ROWTYPE; v_id UUID:=p_id; v_nombre TEXT; v_items JSONB; v_item JSONB;
 v_med UUID; v_cantidad INTEGER; v_ids UUID[]:='{}'; v_antes JSONB; v_despues JSONB; v_evento TEXT;
BEGIN
 -- Bloquea el perfil frente a una revocación concurrente y rechaza explícitamente NULL/inactivos.
 PERFORM 1 FROM public.profiles WHERE id=v_uid AND activo FOR SHARE;
 IF NOT FOUND OR public.sitra_rol_actual() IS NULL THEN
   RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501'; END IF;
 IF p_accion IS NULL OR p_accion NOT IN ('GUARDAR','ESTADO','ELIMINAR') OR p_datos IS NULL
 OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Operación de kit inválida.'; END IF;
 IF p_id IS NOT NULL THEN
   SELECT * INTO v_kit FROM public.kits WHERE id=p_id FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El kit ya no existe.'; END IF;
   IF NOT public.puede_gestionar_area_kits(v_kit.area_destino) THEN
     RAISE EXCEPTION 'No tienes permisos para gestionar kits de esta área.' USING ERRCODE='42501'; END IF;
   SELECT to_jsonb(v_kit)||jsonb_build_object('items',COALESCE(jsonb_agg(to_jsonb(ki)),'[]'))
   INTO v_antes FROM public.kit_items ki WHERE ki.kit_id=p_id;
 ELSIF p_accion<>'GUARDAR' THEN RAISE EXCEPTION 'Indica el kit.';
 END IF;
 IF p_accion='ELIMINAR' THEN
   IF EXISTS(SELECT 1 FROM public.dispensaciones WHERE kit_id=p_id) THEN
     RAISE EXCEPTION 'El kit tiene fichas y dispensaciones históricas asociadas. Inhabilítalo para conservarlo.'; END IF;
   DELETE FROM public.kit_items WHERE kit_id=p_id;
   DELETE FROM public.kits WHERE kits.id=p_id;
   v_evento:='KIT_ELIMINADO';
 ELSIF p_accion='ESTADO' THEN
   IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Estado inválido.'; END IF;
   SELECT * INTO STRICT v_area FROM public.areas WHERE codigo=v_kit.area_destino FOR SHARE;
   IF (p_datos->>'activo')::BOOLEAN AND NOT v_area.activo THEN RAISE EXCEPTION 'Habilita primero el área del kit.'; END IF;
   UPDATE public.kits SET activo=(p_datos->>'activo')::BOOLEAN,updated_at=now() WHERE kits.id=p_id;
   v_evento:='KIT_ESTADO';
 ELSE
   v_nombre:=regexp_replace(btrim(COALESCE(p_datos->>'nombre','')),'\s+',' ','g');
   IF length(v_nombre) NOT BETWEEN 3 AND 120 THEN RAISE EXCEPTION 'El nombre debe tener de 3 a 120 caracteres.'; END IF;
   IF length(COALESCE(p_datos->>'descripcion',''))>300 THEN RAISE EXCEPTION 'La descripción admite hasta 300 caracteres.'; END IF;
   -- Coincidencia exacta: nunca convertir UUID/alias operativos a mayúsculas.
   SELECT * INTO v_area FROM public.areas WHERE codigo=p_datos->>'area_destino' FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El área indicada no existe.'; END IF;
   IF NOT public.puede_gestionar_area_kits(v_area.codigo) THEN
     RAISE EXCEPTION 'No tienes permisos para gestionar kits de esta área.' USING ERRCODE='42501'; END IF;
   IF NOT v_area.activo AND (p_id IS NULL OR v_kit.area_destino IS DISTINCT FROM v_area.codigo) THEN
     RAISE EXCEPTION 'No se pueden asignar nuevos kits a un área deshabilitada.'; END IF;
   -- Serializa la comprobación de nombre por área sin imponer cambios a datos históricos.
   PERFORM pg_advisory_xact_lock(hashtextextended(v_area.id::TEXT,171819));
   IF EXISTS(SELECT 1 FROM public.kits k WHERE k.area_destino=v_area.codigo
     AND lower(btrim(k.nombre))=lower(v_nombre) AND k.id IS DISTINCT FROM p_id) THEN
     RAISE EXCEPTION 'Ya existe un kit con el nombre indicado en esta área.'; END IF;
   IF p_datos->>'kit_origen_id' IS NOT NULL THEN
     IF p_id IS NOT NULL THEN RAISE EXCEPTION 'Una variante debe crearse como otro kit.'; END IF;
     SELECT * INTO v_origen FROM public.kits WHERE kits.id=(p_datos->>'kit_origen_id')::UUID FOR SHARE;
     IF NOT FOUND OR NOT public.puede_gestionar_area_kits(v_origen.area_destino)
        OR v_origen.area_destino<>v_area.codigo THEN
       RAISE EXCEPTION 'La variante debe pertenecer al área del kit original.' USING ERRCODE='42501'; END IF;
   END IF;
   v_items:=p_datos->'items';
   IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Indica la composición del kit.'; END IF;
   IF jsonb_array_length(v_items) NOT BETWEEN 1 AND 500 THEN RAISE EXCEPTION 'Incluye entre 1 y 500 medicamentos.'; END IF;
   FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
     v_med:=(v_item->>'medicamento_id')::UUID;
     IF jsonb_typeof(v_item->'cantidad') IS DISTINCT FROM 'number' OR COALESCE(v_item->>'cantidad','') !~ '^[0-9]+$' THEN
       RAISE EXCEPTION 'La cantidad debe ser un entero positivo.'; END IF;
     v_cantidad:=(v_item->>'cantidad')::INTEGER;
     IF v_cantidad<=0 OR v_med IS NULL OR v_med=ANY(v_ids) THEN RAISE EXCEPTION 'Cantidad inválida o medicamento repetido.'; END IF;
     -- Permite conservar un componente histórico inactivo; no incorporarlo a un kit nuevo.
     IF NOT EXISTS(SELECT 1 FROM public.medicamentos m WHERE m.id=v_med AND (m.activo OR
       EXISTS(SELECT 1 FROM public.kit_items ki WHERE ki.kit_id=p_id AND ki.medicamento_id=v_med AND ki.cantidad=v_cantidad))) THEN
       RAISE EXCEPTION 'Un medicamento está inactivo o ya no existe. Retíralo o conserva su cantidad histórica.'; END IF;
     v_ids:=array_append(v_ids,v_med);
   END LOOP;
   IF p_id IS NULL THEN
     INSERT INTO public.kits(nombre,descripcion,area_destino,activo)
     VALUES(v_nombre,NULLIF(btrim(p_datos->>'descripcion'),''),v_area.codigo,true) RETURNING kits.id INTO v_id;
     v_evento:=CASE WHEN v_origen.id IS NULL THEN 'KIT_CREADO' ELSE 'KIT_DUPLICADO' END;
   ELSE
     UPDATE public.kits SET nombre=v_nombre,descripcion=NULLIF(btrim(p_datos->>'descripcion'),''),
       area_destino=v_area.codigo,updated_at=now() WHERE kits.id=p_id;
     DELETE FROM public.kit_items WHERE kit_id=p_id;
     v_evento:='KIT_ACTUALIZADO';
   END IF;
   INSERT INTO public.kit_items(kit_id,medicamento_id,cantidad)
     SELECT v_id,(x->>'medicamento_id')::UUID,(x->>'cantidad')::INTEGER FROM jsonb_array_elements(v_items) x;
 END IF;
 IF p_accion<>'ELIMINAR' THEN
   SELECT to_jsonb(k)||jsonb_build_object('items',(SELECT COALESCE(jsonb_agg(to_jsonb(ki)),'[]')
     FROM public.kit_items ki WHERE ki.kit_id=v_id)) INTO v_despues FROM public.kits k WHERE k.id=v_id;
 END IF;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
   estado_anterior,estado_nuevo,descripcion)
 VALUES(v_evento,v_id,'kits',v_uid,v_antes,v_despues||jsonb_build_object('kit_origen_id',v_origen.id),
   'Gestión de plantilla por área; no mueve stock ni modifica fichas anteriores.');
 RETURN v_id;
END; $$;

-- Ningún cliente escribe directamente la cabecera o sus componentes, ni siquiera Administrador.
ALTER TABLE public.kits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kit_items ENABLE ROW LEVEL SECURITY;
REVOKE INSERT,UPDATE,DELETE ON public.kits,public.kit_items FROM authenticated,anon;
DO $$ DECLARE r RECORD; BEGIN
 FOR r IN SELECT tablename,policyname FROM pg_policies WHERE schemaname='public' AND tablename IN ('kits','kit_items') LOOP
   EXECUTE format('DROP POLICY %I ON public.%I',r.policyname,r.tablename);
 END LOOP;
END $$;
CREATE POLICY kits_consulta_area ON public.kits FOR SELECT TO authenticated
 USING(public.puede_consultar_area_kits(area_destino));
CREATE POLICY kit_items_consulta_area ON public.kit_items FOR SELECT TO authenticated
 USING(EXISTS(SELECT 1 FROM public.kits k WHERE k.id=kit_id));

REVOKE ALL ON FUNCTION public.asignar_permiso_kits(UUID,UUID,BOOLEAN),public.proteger_permiso_kits(),
 public.registrar_perfil_usuario_hu021(UUID,UUID,JSONB) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_perfil_usuario_hu021(UUID,UUID,JSONB) TO service_role;
REVOKE ALL ON FUNCTION public.cargo_habilitado_kits(TEXT),public.puede_consultar_area_kits(TEXT),
 public.puede_gestionar_area_kits(TEXT),public.contexto_kits_por_area(),public.listar_permisos_kits(INTEGER,INTEGER),
 public.administrar_usuario_con_kits(TEXT,UUID,JSONB),public.medicamentos_para_kits(TEXT,INTEGER,INTEGER),
 public.listar_kits_hu017(TEXT,BOOLEAN),public.administrar_kit_hu018(TEXT,UUID,JSONB) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.cargo_habilitado_kits(TEXT),public.puede_consultar_area_kits(TEXT),
 public.puede_gestionar_area_kits(TEXT),public.contexto_kits_por_area(),public.listar_permisos_kits(INTEGER,INTEGER),
 public.administrar_usuario_con_kits(TEXT,UUID,JSONB),public.medicamentos_para_kits(TEXT,INTEGER,INTEGER),
 public.listar_kits_hu017(TEXT,BOOLEAN),public.administrar_kit_hu018(TEXT,UUID,JSONB) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- INCLUIDA: migracion_temas_areas_2026_10_26.sql
-- Paleta ampliada con migracion_paleta_areas_2026_10_27.sql (12 colores).
-- Después de migracion_kits_por_area_2026_10_26.sql. No mueve stock ni modifica fichas.
BEGIN;
DO $$ BEGIN
 IF to_regprocedure('public.contexto_kits_por_area()') IS NULL THEN
   RAISE EXCEPTION 'Aplica primero migracion_kits_por_area_2026_10_26.sql.';
 END IF;
END $$;
ALTER TABLE public.areas ADD COLUMN IF NOT EXISTS tema_color TEXT NOT NULL DEFAULT 'ROJO';
ALTER TABLE public.areas DROP CONSTRAINT IF EXISTS areas_tema_color_check;
ALTER TABLE public.areas ADD CONSTRAINT areas_tema_color_check
 CHECK(tema_color IN ('ROJO','AZUL','CELESTE','LAVANDA','ROSA','GRIS_AZUL','VERDE','TURQUESA','INDIGO','MORADO','TERRACOTA','AMBAR'));

-- Guardar datos y tema juntos, reutilizando las validaciones vigentes de HU-012.
-- Si falla cualquier paso se revierten el área, el tema y sus eventos de auditoría.
CREATE OR REPLACE FUNCTION public.guardar_area_con_tema(p_id UUID DEFAULT NULL,p_datos JSONB DEFAULT '{}')
RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_id UUID; v_tema TEXT; v_antes JSONB;
BEGIN
 IF public.sitra_rol_actual() IS DISTINCT FROM 'ADMINISTRADOR' THEN
   RAISE EXCEPTION 'Solo Administrador puede elegir el tema de un área.' USING ERRCODE='42501'; END IF;
 IF p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Datos de área inválidos.'; END IF;
 v_tema:=p_datos->>'tema_color';
 IF v_tema IS NULL OR v_tema NOT IN ('ROJO','AZUL','CELESTE','LAVANDA','ROSA','GRIS_AZUL','VERDE','TURQUESA','INDIGO','MORADO','TERRACOTA','AMBAR') THEN
   RAISE EXCEPTION 'Selecciona un tema de la paleta disponible.'; END IF;
 PERFORM pg_advisory_xact_lock(12012,1);
 IF p_id IS NOT NULL THEN
   SELECT jsonb_build_object('tema_color',a.tema_color) INTO v_antes FROM public.areas a WHERE a.id=p_id FOR UPDATE;
 END IF;
 v_id:=public.administrar_catalogo_hu012('AREA','GUARDAR',p_id,p_datos);
 UPDATE public.areas SET tema_color=v_tema,updated_at=now() WHERE id=v_id;
 IF v_antes IS NULL OR v_antes->>'tema_color' IS DISTINCT FROM v_tema THEN
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,
     usuario_id,estado_anterior,estado_nuevo,descripcion)
   VALUES('AREA_TEMA',v_id,'areas',auth.uid(),v_antes,jsonb_build_object('tema_color',v_tema),
     'Tema visual del área. No modifica los colores semánticos de mensajes.');
 END IF;
 RETURN v_id;
END; $$;
REVOKE ALL ON FUNCTION public.guardar_area_con_tema(UUID,JSONB) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.guardar_area_con_tema(UUID,JSONB) TO authenticated;

-- Conserva las reglas de acceso y agrega el tema al mismo contexto consultado por Kits.
CREATE OR REPLACE FUNCTION public.contexto_kits_por_area()
RETURNS JSONB LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_perfil public.profiles%ROWTYPE; v_areas JSONB;
BEGIN
 SELECT * INTO v_perfil FROM public.profiles WHERE id=auth.uid() AND activo;
 IF NOT FOUND OR v_perfil.rol IS NULL OR v_perfil.rol NOT IN ('ADMINISTRADOR','JEFATURA_FARMACIA','FARMACIA','ENFERMERIA') THEN
   RAISE EXCEPTION 'No tienes permisos para consultar kits.' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',a.id,'codigo',a.codigo,
   'codigo_interno',a.codigo_interno,'nombre',a.nombre,'activo',a.activo,'tema_color',a.tema_color)
   ORDER BY a.nombre),'[]') INTO v_areas FROM public.areas a WHERE public.puede_consultar_area_kits(a.codigo);
 RETURN jsonb_build_object('rol',v_perfil.rol,'puede_gestionar',v_perfil.rol='ADMINISTRADOR' OR
   (v_perfil.rol='ENFERMERIA' AND v_perfil.puede_gestionar_kits AND public.cargo_habilitado_kits(v_perfil.cargo)), 'areas',v_areas);
END; $$;
REVOKE ALL ON FUNCTION public.contexto_kits_por_area() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.contexto_kits_por_area() TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;


-- INCLUIDA: migracion_hu003_hu004_hu005_fichas_2026_11_06.sql
-- HU-003/004/005: Registro de fichas (General y Neonatología), selección con stock real en Farmacia y aplicación de kits como copia editable.
BEGIN;

DO $$ BEGIN
  IF to_regprocedure('public.contexto_kits_por_area()') IS NULL THEN
    RAISE EXCEPTION 'Aplica primero migracion_kits_por_area_2026_10_26.sql.';
  END IF;
  IF to_regprocedure('public.consultar_stock_ubicaciones(text,integer,integer)') IS NULL THEN
    RAISE EXCEPTION 'Aplica primero la migración de stock separado por ubicación (HU-023).';
  END IF;
END $$;

ALTER TABLE public.medicamentos
  ADD COLUMN IF NOT EXISTS categoria TEXT NOT NULL DEFAULT 'MEDICAMENTO';

ALTER TABLE public.medicamentos
  DROP CONSTRAINT IF EXISTS medicamentos_categoria_check;
ALTER TABLE public.medicamentos
  ADD CONSTRAINT medicamentos_categoria_check
  CHECK (categoria IN ('MEDICAMENTO', 'DISPOSITIVO_MEDICO'));

UPDATE public.medicamentos
SET categoria = 'DISPOSITIVO_MEDICO'
WHERE categoria = 'MEDICAMENTO'
  AND (
    lower(COALESCE(nombre_comercial, '') || ' ' || COALESCE(presentacion, ''))
      ~ '(jeringa|guante|gasa|cateter|catéter|sonda|aguja|esparadrapo|algodon|algodón|bisturi|bisturí|venoclisis|triple via|triple vía|mascarilla|venda|canula|cánula|aposito|apósito|sutura)'
  );

CREATE OR REPLACE FUNCTION public.registrar_ingreso_lote_hu024(
 p_operacion_id UUID,p_datos JSONB,p_medicamento JSONB DEFAULT NULL) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor UUID:=auth.uid();v_rol TEXT;v_med UUID;v_lote public.lotes%ROWTYPE;
 v_op RECORD;v_cantidad INTEGER;v_datos JSONB;v_numero TEXT;v_frio BOOLEAN;v_cat TEXT;
BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=v_actor AND activo;
 IF v_actor IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ALMACEN','ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Solo Almacén puede registrar ingresos.'; END IF;
 IF p_operacion_id IS NULL OR p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Ingreso no válido.'; END IF;
 v_datos:=jsonb_build_object('ingreso',p_datos,'medicamento',p_medicamento);
 PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||p_operacion_id::text,0));
 SELECT * INTO v_op FROM public.operaciones_ingreso_lote WHERE usuario_id=v_actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_op.datos<>v_datos OR v_op.accion<>'INGRESO' THEN RAISE EXCEPTION 'La clave de envío corresponde a otro contenido.'; END IF;
  RETURN v_op.resultado;
 END IF;
 IF COALESCE(p_datos->>'cantidad','') !~ '^[0-9]+$' OR (p_datos->>'cantidad')::numeric NOT BETWEEN 1 AND 2147483647 THEN
  RAISE EXCEPTION 'La cantidad debe ser un entero positivo.'; END IF;
 v_cantidad:=(p_datos->>'cantidad')::integer;v_numero:=upper(btrim(p_datos->>'numero_lote'));
 IF v_numero IS NULL OR length(v_numero) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Ingrese un número de lote válido.'; END IF;
 IF p_datos->>'fecha_vencimiento' IS NULL OR (p_datos->>'fecha_vencimiento')::date<=CURRENT_DATE THEN
  RAISE EXCEPTION 'El vencimiento debe ser posterior a hoy.'; END IF;
 IF NULLIF(p_datos->>'fecha_fabricacion','')::date>(p_datos->>'fecha_vencimiento')::date THEN RAISE EXCEPTION 'Fabricación posterior al vencimiento.'; END IF;
 IF p_datos->>'justificacion' IS NULL OR p_datos->>'justificacion' NOT IN ('Compra','Donacion') THEN RAISE EXCEPTION 'Seleccione Compra o Donación.'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_datos) e WHERE e.key IN ('precio_compra','precio_venta') AND e.value<>'null'
  AND (jsonb_typeof(e.value)<>'number' OR e.value::numeric<0 OR e.value::numeric>99999999.99)) THEN
  RAISE EXCEPTION 'El precio debe ser un número entre cero y 99999999.99.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.areas WHERE codigo='ALMACEN' AND activo) THEN RAISE EXCEPTION 'Almacén no está habilitado.'; END IF;
 IF p_medicamento IS NOT NULL THEN
  IF jsonb_typeof(p_medicamento)<>'object' OR NULLIF(btrim(p_medicamento->>'gtin'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'nombre_comercial'),'') IS NULL OR NULLIF(btrim(p_medicamento->>'principio_activo'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'presentacion'),'') IS NULL THEN RAISE EXCEPTION 'Complete los datos del medicamento nuevo.'; END IF;
  IF COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1)<=0
   OR COALESCE((p_medicamento->>'precio_kairos')::numeric,0)<0
   OR COALESCE((p_medicamento->>'temperatura_min')::numeric,2)>COALESCE((p_medicamento->>'temperatura_max')::numeric,8) THEN
   RAISE EXCEPTION 'Revise presentación, precio y rango de temperatura del medicamento.'; END IF;
  v_cat := CASE WHEN upper(btrim(COALESCE(p_medicamento->>'categoria',''))) = 'DISPOSITIVO_MEDICO'
                THEN 'DISPOSITIVO_MEDICO' ELSE 'MEDICAMENTO' END;
  INSERT INTO public.medicamentos(gtin,nombre_comercial,principio_activo,presentacion,laboratorio,cod_art,
   registro_sanitario,unidad_presentacion,cantidad_por_presentacion,requiere_cadena_frio,temperatura_min,temperatura_max,precio_kairos,categoria)
  VALUES(btrim(p_medicamento->>'gtin'),btrim(p_medicamento->>'nombre_comercial'),btrim(p_medicamento->>'principio_activo'),
   btrim(p_medicamento->>'presentacion'),NULLIF(btrim(p_medicamento->>'laboratorio'),''),NULLIF(btrim(p_medicamento->>'cod_art'),''),
   NULLIF(btrim(p_medicamento->>'registro_sanitario'),''),COALESCE(NULLIF(btrim(p_medicamento->>'unidad_presentacion'),''),'unidad'),
   COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1),COALESCE((p_medicamento->>'requiere_cadena_frio')::boolean,false),
   COALESCE((p_medicamento->>'temperatura_min')::numeric,2),COALESCE((p_medicamento->>'temperatura_max')::numeric,8),
   (p_medicamento->>'precio_kairos')::numeric,v_cat)
  ON CONFLICT (gtin) DO UPDATE SET
   nombre_comercial = EXCLUDED.nombre_comercial,
   principio_activo = EXCLUDED.principio_activo,
   presentacion = EXCLUDED.presentacion,
   laboratorio = COALESCE(EXCLUDED.laboratorio, public.medicamentos.laboratorio),
   cod_art = COALESCE(EXCLUDED.cod_art, public.medicamentos.cod_art),
   registro_sanitario = COALESCE(EXCLUDED.registro_sanitario, public.medicamentos.registro_sanitario),
   unidad_presentacion = EXCLUDED.unidad_presentacion,
   cantidad_por_presentacion = EXCLUDED.cantidad_por_presentacion,
   requiere_cadena_frio = EXCLUDED.requiere_cadena_frio,
   temperatura_min = EXCLUDED.temperatura_min,
   temperatura_max = EXCLUDED.temperatura_max,
   precio_kairos = COALESCE(EXCLUDED.precio_kairos, public.medicamentos.precio_kairos),
   categoria = EXCLUDED.categoria,
   activo = true
  RETURNING id INTO v_med;
 ELSE v_med:=(p_datos->>'medicamento_id')::uuid;
 END IF;
 SELECT requiere_cadena_frio INTO v_frio FROM public.medicamentos WHERE id=v_med AND activo FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no existe o está inhabilitado.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(v_med::text||':'||v_numero,0));
 IF EXISTS(SELECT 1 FROM public.lotes WHERE medicamento_id=v_med AND upper(btrim(numero_lote))=v_numero) THEN
  RAISE EXCEPTION 'Este lote ya existe para el producto. Consulte Ingresos y correcciones; no registre otro ingreso.'; END IF;
 INSERT INTO public.lotes(medicamento_id,numero_lote,fecha_fabricacion,fecha_vencimiento,laboratorio,proveedor,
  precio_compra,precio_venta,num_boleta,justificacion,temperatura_recepcion,observaciones)
 VALUES(v_med,v_numero,NULLIF(p_datos->>'fecha_fabricacion','')::date,(p_datos->>'fecha_vencimiento')::date,
  NULLIF(btrim(p_datos->>'laboratorio'),''),NULLIF(btrim(p_datos->>'proveedor'),''),
  (p_datos->>'precio_compra')::numeric,(p_datos->>'precio_venta')::numeric,NULLIF(btrim(p_datos->>'num_boleta'),''),
  p_datos->>'justificacion',(p_datos->>'temperatura_recepcion')::numeric,NULLIF(btrim(p_datos->>'observaciones'),'')) RETURNING * INTO v_lote;
 INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad) VALUES(v_lote.id,'ALMACEN',v_cantidad);
 INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
  VALUES(v_lote.id,v_cantidad,v_cantidad,to_jsonb(v_lote));
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
  medicamento_id,lote_id,area_destino,cantidad,descripcion,estado_nuevo,detalles_extra)
 VALUES('INGRESO_ALMACEN',v_lote.id,'lotes',v_actor,v_med,v_lote.id,'ALMACEN',v_cantidad,
  'Ingreso completo de lote y stock en Almacén',to_jsonb(v_lote),jsonb_build_object('cantidad',v_cantidad,
  'documento',v_lote.num_boleta,'precio_compra',v_lote.precio_compra,'justificacion',v_lote.justificacion));
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(v_actor,p_operacion_id,v_lote.id,'INGRESO',v_datos,to_jsonb(v_lote));
 RETURN to_jsonb(v_lote);
END $$;
REVOKE ALL ON FUNCTION public.registrar_ingreso_lote_hu024(UUID,JSONB,JSONB) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.registrar_ingreso_lote_hu024(UUID,JSONB,JSONB) TO authenticated;

ALTER TABLE public.dispensaciones
  ADD COLUMN IF NOT EXISTS tipo_ficha TEXT NOT NULL DEFAULT 'GENERAL',
  ADD COLUMN IF NOT EXISTS turno TEXT NOT NULL DEFAULT 'DIA',
  ADD COLUMN IF NOT EXISTS procedencia TEXT,
  ADD COLUMN IF NOT EXISTS procedencia_detalle TEXT,
  ADD COLUMN IF NOT EXISTS madre_nombre TEXT,
  ADD COLUMN IF NOT EXISTS habitacion TEXT,
  ADD COLUMN IF NOT EXISTS recien_nacido_apellidos TEXT,
  ADD COLUMN IF NOT EXISTS tipo_parto TEXT,
  ADD COLUMN IF NOT EXISTS doctor_nombre TEXT,
  ADD COLUMN IF NOT EXISTS receptor_id UUID REFERENCES public.profiles(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS solicitud_id UUID,
  ADD COLUMN IF NOT EXISTS solicitud_datos JSONB,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

ALTER TABLE public.dispensaciones
  DROP CONSTRAINT IF EXISTS dispensaciones_tipo_ficha_check;
ALTER TABLE public.dispensaciones
  ADD CONSTRAINT dispensaciones_tipo_ficha_check
  CHECK (tipo_ficha IN ('GENERAL', 'NEONATOLOGIA'));

ALTER TABLE public.dispensaciones
  DROP CONSTRAINT IF EXISTS dispensaciones_turno_check;
ALTER TABLE public.dispensaciones
  ADD CONSTRAINT dispensaciones_turno_check
  CHECK (turno IN ('DIA', 'TARDE', 'NOCHE'));

ALTER TABLE public.dispensaciones
  DROP CONSTRAINT IF EXISTS dispensaciones_procedencia_check;
ALTER TABLE public.dispensaciones
  ADD CONSTRAINT dispensaciones_procedencia_check
  CHECK (procedencia IS NULL OR procedencia IN ('EMERGENCIA', 'HOSPITALIZACION', 'OTRO'));

ALTER TABLE public.dispensaciones
  DROP CONSTRAINT IF EXISTS dispensaciones_tipo_parto_check;
ALTER TABLE public.dispensaciones
  ADD CONSTRAINT dispensaciones_tipo_parto_check
  CHECK (tipo_parto IS NULL OR tipo_parto IN ('EUTOCICO', 'DISTOCICO', 'CESAREA', 'OTRO'));

CREATE UNIQUE INDEX IF NOT EXISTS uq_dispensaciones_solicitud_usuario
  ON public.dispensaciones(solicitado_por, solicitud_id)
  WHERE solicitud_id IS NOT NULL;

CREATE SEQUENCE IF NOT EXISTS public.dispensaciones_numero_seq;
REVOKE ALL ON SEQUENCE public.dispensaciones_numero_seq FROM PUBLIC, anon, authenticated;

ALTER TABLE public.dispensacion_items
  ADD COLUMN IF NOT EXISTS categoria_item TEXT NOT NULL DEFAULT 'MEDICAMENTO',
  ADD COLUMN IF NOT EXISTS origen_kit BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE public.dispensacion_items
  DROP CONSTRAINT IF EXISTS dispensacion_items_categoria_check;
ALTER TABLE public.dispensacion_items
  ADD CONSTRAINT dispensacion_items_categoria_check
  CHECK (categoria_item IN ('MEDICAMENTO', 'DISPOSITIVO_MEDICO'));

CREATE UNIQUE INDEX IF NOT EXISTS uq_dispensacion_item_medicamento
  ON public.dispensacion_items(dispensacion_id, medicamento_id);

CREATE OR REPLACE FUNCTION public.puede_registrar_ficha_area(p_area TEXT)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.activo
      AND (
        p.rol = 'ADMINISTRADOR'
        OR (
          p.rol = 'ENFERMERIA'
          AND EXISTS (
            SELECT 1 FROM public.profile_areas pa
            JOIN public.areas a ON a.id = pa.area_id
            WHERE pa.profile_id = p.id AND a.codigo = p_area AND a.activo
          )
        )
      )
  );
$$;
REVOKE ALL ON FUNCTION public.puede_registrar_ficha_area(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.puede_registrar_ficha_area(TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.contexto_registro_ficha_hu003(p_area TEXT DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_perfil public.profiles%ROWTYPE;
  v_areas JSONB;
  v_financiamientos JSONB;
  v_doctores JSONB;
  v_receptores JSONB;
  v_kits JSONB;
BEGIN
  SELECT * INTO v_perfil FROM public.profiles WHERE id = auth.uid() AND activo;
  IF NOT FOUND OR v_perfil.rol IS NULL OR v_perfil.rol NOT IN ('ADMINISTRADOR', 'ENFERMERIA', 'FARMACIA', 'JEFATURA_FARMACIA') THEN
    RAISE EXCEPTION 'No tienes permisos para acceder al registro de fichas.' USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'codigo', a.codigo,
        'codigo_interno', a.codigo_interno,
        'nombre', a.nombre,
        'tema_color', a.tema_color,
        'activo', a.activo
      ) ORDER BY a.nombre
    ),
    '[]'::JSONB
  ) INTO v_areas
  FROM public.areas a
  WHERE a.activo
    AND upper(translate(btrim(a.codigo), 'ÁÉÍÓÚáéíóú', 'AEIOUaeiou')) !~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
    AND (
      v_perfil.rol IN ('ADMINISTRADOR', 'FARMACIA', 'JEFATURA_FARMACIA')
      OR EXISTS (
        SELECT 1 FROM public.profile_areas pa
        WHERE pa.profile_id = v_perfil.id AND pa.area_id = a.id
      )
    );

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'nombre', f.nombre,
        'tipo', f.tipo,
        'descripcion', f.descripcion,
        'porcentaje_descuento', f.porcentaje_descuento,
        'medicamentos', COALESCE(
          (
            SELECT jsonb_agg(fm.medicamento_id)
            FROM public.financiamiento_medicamentos fm
            WHERE fm.financiamiento_id = f.id
          ),
          '[]'::JSONB
        )
      ) ORDER BY f.tipo, f.nombre
    ),
    '[]'::JSONB
  ) INTO v_financiamientos
  FROM public.financiamientos f
  WHERE f.activo;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', d.id,
        'nombre', d.nombre,
        'colegiatura', d.colegiatura,
        'especialidad', d.especialidad
      ) ORDER BY lower(d.nombre), d.id
    ),
    '[]'::JSONB
  ) INTO v_doctores
  FROM public.doctores d
  WHERE d.activo;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', p.id,
        'nombre', p.nombre,
        'cargo', COALESCE(p.cargo, 'Enfermería / Técnico'),
        'areas', COALESCE(
          (
            SELECT jsonb_agg(a.codigo ORDER BY a.codigo)
            FROM public.profile_areas pa
            JOIN public.areas a ON a.id = pa.area_id
            WHERE pa.profile_id = p.id AND a.activo
          ),
          '[]'::JSONB
        )
      ) ORDER BY lower(p.nombre), p.id
    ),
    '[]'::JSONB
  ) INTO v_receptores
  FROM public.profiles p
  WHERE p.activo
    AND p.rol = 'ENFERMERIA'
    AND (
      p_area IS NULL
      OR EXISTS (
        SELECT 1 FROM public.profile_areas pa
        JOIN public.areas a ON a.id = pa.area_id
        WHERE pa.profile_id = p.id AND a.codigo = p_area
      )
    );

  WITH stock_actual AS (
    SELECT
      s.medicamento_id,
      s.farmacia_disponible,
      s.almacen_disponible,
      s.en_transito
    FROM public.consultar_stock_ubicaciones('', 0, 500) s
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', k.id,
        'nombre', k.nombre,
        'descripcion', k.descripcion,
        'area_destino', k.area_destino,
        'area_nombre', COALESCE(a.nombre, k.area_destino),
        'items', COALESCE(
          (
            SELECT jsonb_agg(
              jsonb_build_object(
                'medicamento_id', ki.medicamento_id,
                'nombre_comercial', m.nombre_comercial,
                'principio_activo', m.principio_activo,
                'presentacion', m.presentacion,
                'laboratorio', m.laboratorio,
                'unidad', m.unidad_presentacion,
                'categoria', m.categoria,
                'precio_kairos', m.precio_kairos,
                'cantidad', ki.cantidad,
                'activo', m.activo,
                'farmacia_disponible', COALESCE(st.farmacia_disponible, 0),
                'almacen_disponible', COALESCE(st.almacen_disponible, 0),
                'en_transito', COALESCE(st.en_transito, 0)
              ) ORDER BY m.nombre_comercial, ki.id
            )
            FROM public.kit_items ki
            JOIN public.medicamentos m ON m.id = ki.medicamento_id
            LEFT JOIN stock_actual st ON st.medicamento_id = ki.medicamento_id
            WHERE ki.kit_id = k.id
          ),
          '[]'::JSONB
        )
      ) ORDER BY lower(k.nombre), k.id
    ),
    '[]'::JSONB
  ) INTO v_kits
  FROM public.kits k
  JOIN public.areas a ON a.codigo = k.area_destino
  WHERE k.activo
    AND a.activo
    AND public.puede_consultar_area_kits(k.area_destino)
    AND (p_area IS NULL OR k.area_destino = p_area);

  RETURN jsonb_build_object(
    'rol', v_perfil.rol,
    'usuario_id', v_perfil.id,
    'usuario_nombre', v_perfil.nombre,
    'areas', v_areas,
    'financiamientos', v_financiamientos,
    'doctores', v_doctores,
    'receptores', v_receptores,
    'kits', v_kits
  );
END;
$$;
REVOKE ALL ON FUNCTION public.contexto_registro_ficha_hu003(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.contexto_registro_ficha_hu003(TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.catalogo_stock_ficha_hu004(
  p_busqueda TEXT DEFAULT '',
  p_desde INTEGER DEFAULT 0,
  p_limite INTEGER DEFAULT 100
)
RETURNS TABLE(
  id UUID,
  nombre TEXT,
  principio_activo TEXT,
  presentacion TEXT,
  laboratorio TEXT,
  unidad TEXT,
  categoria TEXT,
  precio_kairos NUMERIC,
  activo BOOLEAN,
  farmacia_disponible BIGINT,
  almacen_disponible BIGINT,
  en_transito BIGINT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF public.sitra_rol_actual() IS NULL THEN
    RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  SELECT
    s.medicamento_id,
    s.nombre,
    m.principio_activo,
    s.presentacion,
    m.laboratorio,
    m.unidad_presentacion,
    m.categoria,
    m.precio_kairos,
    s.activo,
    s.farmacia_disponible,
    s.almacen_disponible,
    s.en_transito
  FROM public.consultar_stock_ubicaciones(p_busqueda, p_desde, p_limite) s
  JOIN public.medicamentos m ON m.id = s.medicamento_id
  WHERE s.activo = true
  ORDER BY (s.farmacia_disponible > 0) DESC, lower(s.nombre), s.medicamento_id;
END;
$$;
REVOKE ALL ON FUNCTION public.catalogo_stock_ficha_hu004(TEXT, INTEGER, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.catalogo_stock_ficha_hu004(TEXT, INTEGER, INTEGER) TO authenticated;

CREATE OR REPLACE FUNCTION public.listar_fichas_recientes_hu003(
  p_area TEXT DEFAULT NULL,
  p_limite INTEGER DEFAULT 30
)
RETURNS SETOF JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
BEGIN
  IF v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR', 'ENFERMERIA', 'FARMACIA', 'JEFATURA_FARMACIA') THEN
    RAISE EXCEPTION 'No tienes permisos para consultar fichas.' USING ERRCODE = '42501';
  END IF;
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'Límite de consulta inválido.';
  END IF;

  RETURN QUERY
  SELECT
    to_jsonb(d) || jsonb_build_object(
      'area_nombre', COALESCE(a.nombre, d.area_origen),
      'area_tema_color', COALESCE(a.tema_color, 'ROJO'),
      'kit_nombre', k.nombre,
      'solicitante_nombre', ps.nombre,
      'items', COALESCE(
        (
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', di.id,
              'medicamento_id', di.medicamento_id,
              'nombre_comercial', m.nombre_comercial,
              'presentacion', m.presentacion,
              'laboratorio', m.laboratorio,
              'unidad', m.unidad_presentacion,
              'cantidad_solicitada', di.cantidad_solicitada,
              'cantidad_entregada', di.cantidad_entregada,
              'categoria_item', di.categoria_item,
              'origen_kit', di.origen_kit,
              'precio_kairos_aplicado', di.precio_kairos_aplicado,
              'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
              'precio_unitario_aplicado', di.precio_unitario_aplicado
            ) ORDER BY di.categoria_item, lower(m.nombre_comercial), di.id
          )
          FROM public.dispensacion_items di
          JOIN public.medicamentos m ON m.id = di.medicamento_id
          WHERE di.dispensacion_id = d.id
        ),
        '[]'::JSONB
      )
    )
  FROM public.dispensaciones d
  LEFT JOIN public.areas a ON a.codigo = d.area_origen
  LEFT JOIN public.kits k ON k.id = d.kit_id
  LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
  WHERE (
    v_rol IN ('ADMINISTRADOR', 'FARMACIA', 'JEFATURA_FARMACIA')
    OR public.puede_consultar_area_kits(d.area_origen)
  )
  AND (p_area IS NULL OR d.area_origen = p_area)
  ORDER BY d.fecha_creacion DESC, d.id
  LIMIT p_limite;
END;
$$;
REVOKE ALL ON FUNCTION public.listar_fichas_recientes_hu003(TEXT, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.listar_fichas_recientes_hu003(TEXT, INTEGER) TO authenticated;

CREATE OR REPLACE FUNCTION public.registrar_ficha_hu003(
  p_solicitud_id UUID,
  p_id UUID DEFAULT NULL,
  p_datos JSONB DEFAULT '{}'::JSONB
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT := public.sitra_rol_actual();
  v_ficha public.dispensaciones%ROWTYPE;
  v_antes JSONB;
  v_area public.areas%ROWTYPE;
  v_fin public.financiamientos%ROWTYPE;
  v_kit public.kits%ROWTYPE;
  v_receptor public.profiles%ROWTYPE;
  v_doctor public.doctores%ROWTYPE;
  v_tipo_ficha TEXT;
  v_area_origen TEXT;
  v_turno TEXT;
  v_prioridad TEXT;
  v_tipo_atencion TEXT;
  v_financiamiento_id UUID;
  v_kit_id UUID;
  v_doctor_id UUID;
  v_doctor_nombre TEXT;
  v_receptor_id UUID;
  v_recibido_por TEXT;
  v_paciente_nombre TEXT;
  v_procedencia TEXT;
  v_procedencia_detalle TEXT;
  v_diagnostico TEXT;
  v_madre_nombre TEXT;
  v_habitacion TEXT;
  v_rn_apellidos TEXT;
  v_tipo_parto TEXT;
  v_observaciones TEXT;
  v_confirmar_faltante_kit BOOLEAN;
  v_items JSONB;
  v_item JSONB;
  v_med_id UUID;
  v_med public.medicamentos%ROWTYPE;
  v_cantidad INTEGER;
  v_categoria_item TEXT;
  v_origen_kit BOOLEAN;
  v_stock_farmacia BIGINT;
  v_descuento NUMERIC(5,2);
  v_precio_unit NUMERIC(12,2);
  v_ids UUID[] := '{}';
  v_numero BIGINT;
  v_codigo TEXT;
  v_items_guardados JSONB;
  v_resultado JSONB;
  v_evento TEXT;
BEGIN
  IF v_usuario IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ENFERMERIA', 'ADMINISTRADOR') THEN
    RAISE EXCEPTION 'Solo el personal de Enfermería o Administración puede registrar fichas de pedido.' USING ERRCODE = '42501';
  END IF;
  IF p_solicitud_id IS NULL OR p_datos IS NULL OR jsonb_typeof(p_datos) <> 'object' THEN
    RAISE EXCEPTION 'Datos de ficha inválidos.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_usuario::TEXT || ':' || p_solicitud_id::TEXT, 300405));
  IF p_id IS NULL THEN
    SELECT * INTO v_ficha FROM public.dispensaciones
    WHERE solicitado_por = v_usuario AND solicitud_id = p_solicitud_id;
    IF FOUND THEN
      SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.id), '[]'::JSONB) INTO v_items_guardados
      FROM public.dispensacion_items i WHERE i.dispensacion_id = v_ficha.id;
      RETURN to_jsonb(v_ficha) || jsonb_build_object('items', v_items_guardados);
    END IF;
  END IF;

  v_tipo_ficha := upper(btrim(COALESCE(p_datos->>'tipo_ficha', 'GENERAL')));
  IF v_tipo_ficha NOT IN ('GENERAL', 'NEONATOLOGIA') THEN
    RAISE EXCEPTION 'Selecciona un tipo de ficha válido (General o Neonatología).';
  END IF;

  v_area_origen := btrim(COALESCE(p_datos->>'area_origen', ''));
  SELECT * INTO v_area FROM public.areas WHERE codigo = v_area_origen FOR SHARE;
  IF NOT FOUND OR NOT v_area.activo THEN
    RAISE EXCEPTION 'Selecciona un área clínica activa.';
  END IF;
  IF NOT public.puede_registrar_ficha_area(v_area.codigo) THEN
    RAISE EXCEPTION 'No tienes permisos para registrar fichas en el área %.', v_area.nombre USING ERRCODE = '42501';
  END IF;

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_ficha FROM public.dispensaciones WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La ficha que intentas editar ya no existe.';
    END IF;
    IF v_ficha.estado <> 'SOLICITADO' THEN
      RAISE EXCEPTION 'Solo se pueden editar fichas en estado SOLICITADO antes de que Farmacia inicie su preparación.';
    END IF;
    IF v_rol <> 'ADMINISTRADOR' AND NOT public.puede_registrar_ficha_area(v_ficha.area_origen) THEN
      RAISE EXCEPTION 'No tienes permisos para editar esta ficha.' USING ERRCODE = '42501';
    END IF;
    SELECT to_jsonb(v_ficha) || jsonb_build_object(
      'items', COALESCE((SELECT jsonb_agg(to_jsonb(di) ORDER BY di.id) FROM public.dispensacion_items di WHERE di.dispensacion_id = p_id), '[]'::JSONB)
    ) INTO v_antes;
  END IF;

  v_turno := upper(btrim(COALESCE(p_datos->>'turno', 'DIA')));
  IF v_turno NOT IN ('DIA', 'TARDE', 'NOCHE') THEN
    RAISE EXCEPTION 'Selecciona un turno válido (Día, Tarde o Noche).';
  END IF;

  v_prioridad := upper(btrim(COALESCE(p_datos->>'prioridad', 'NORMAL')));
  IF v_prioridad NOT IN ('NORMAL', 'URGENTE') THEN
    RAISE EXCEPTION 'Selecciona una prioridad válida (Normal o Urgente).';
  END IF;

  v_tipo_atencion := upper(btrim(COALESCE(p_datos->>'tipo_atencion', 'PARTICULAR')));
  IF v_tipo_atencion NOT IN ('PARTICULAR', 'SEGURO', 'CONVENIO') THEN
    RAISE EXCEPTION 'Selecciona la modalidad de financiamiento (Particular, Seguro o Convenio).';
  END IF;
  IF v_tipo_atencion = 'PARTICULAR' THEN
    v_financiamiento_id := NULL;
    v_fin := NULL;
  ELSIF NULLIF(btrim(COALESCE(p_datos->>'financiamiento_id', '')), '') IS NOT NULL THEN
    v_financiamiento_id := (p_datos->>'financiamiento_id')::UUID;
    SELECT * INTO v_fin FROM public.financiamientos WHERE id = v_financiamiento_id FOR SHARE;
    IF NOT FOUND OR NOT v_fin.activo THEN
      RAISE EXCEPTION 'El financiamiento seleccionado no existe o está inactivo.';
    END IF;
    IF v_fin.tipo <> v_tipo_atencion THEN
      RAISE EXCEPTION 'El financiamiento seleccionado no corresponde al tipo de atención %.', v_tipo_atencion;
    END IF;
  ELSE
    RAISE EXCEPTION 'Selecciona el seguro o convenio aplicable.';
  END IF;

  IF NULLIF(btrim(COALESCE(p_datos->>'doctor_id', '')), '') IS NOT NULL THEN
    v_doctor_id := (p_datos->>'doctor_id')::UUID;
    SELECT * INTO v_doctor FROM public.doctores WHERE id = v_doctor_id AND activo;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'El médico seleccionado no está activo en el catálogo.';
    END IF;
    v_doctor_nombre := v_doctor.nombre;
  ELSE
    v_doctor_nombre := regexp_replace(btrim(COALESCE(p_datos->>'doctor_nombre', '')), '\s+', ' ', 'g');
    IF length(v_doctor_nombre) < 3 OR length(v_doctor_nombre) > 120 THEN
      RAISE EXCEPTION 'Indica el médico a cargo (3 a 120 caracteres).';
    END IF;
  END IF;

  IF NULLIF(btrim(COALESCE(p_datos->>'receptor_id', '')), '') IS NOT NULL THEN
    v_receptor_id := (p_datos->>'receptor_id')::UUID;
    SELECT * INTO v_receptor FROM public.profiles WHERE id = v_receptor_id AND activo;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'El personal receptor seleccionado no está activo.';
    END IF;
    v_recibido_por := v_receptor.nombre;
  ELSE
    v_recibido_por := regexp_replace(btrim(COALESCE(p_datos->>'recibido_por', '')), '\s+', ' ', 'g');
    IF length(v_recibido_por) < 3 OR length(v_recibido_por) > 120 THEN
      RAISE EXCEPTION 'Selecciona o indica el personal receptor del área.';
    END IF;
  END IF;

  IF v_tipo_ficha = 'GENERAL' THEN
    v_paciente_nombre := regexp_replace(btrim(COALESCE(p_datos->>'paciente_nombre', '')), '\s+', ' ', 'g');
    IF length(v_paciente_nombre) < 3 OR length(v_paciente_nombre) > 120 THEN
      RAISE EXCEPTION 'Ingresa los nombres y apellidos del paciente (3 a 120 caracteres).';
    END IF;
    v_procedencia := upper(btrim(COALESCE(p_datos->>'procedencia', '')));
    IF v_procedencia NOT IN ('EMERGENCIA', 'HOSPITALIZACION', 'OTRO') THEN
      RAISE EXCEPTION 'Selecciona la procedencia del paciente (Emergencia, Hospitalización u Otro).';
    END IF;
    v_procedencia_detalle := NULLIF(regexp_replace(btrim(COALESCE(p_datos->>'procedencia_detalle', '')), '\s+', ' ', 'g'), '');
    IF v_procedencia = 'OTRO' AND (v_procedencia_detalle IS NULL OR length(v_procedencia_detalle) < 2) THEN
      RAISE EXCEPTION 'Especifica el detalle de procedencia cuando seleccionas "Otro".';
    END IF;
    v_diagnostico := regexp_replace(btrim(COALESCE(p_datos->>'diagnostico_motivo', '')), '\s+', ' ', 'g');
    IF length(v_diagnostico) < 3 OR length(v_diagnostico) > 250 THEN
      RAISE EXCEPTION 'Ingresa el diagnóstico o motivo del pedido (3 a 250 caracteres).';
    END IF;
    v_madre_nombre := NULL;
    v_habitacion := NULLIF(btrim(COALESCE(p_datos->>'habitacion', '')), '');
    v_rn_apellidos := NULL;
    v_tipo_parto := NULL;
  ELSE
    v_madre_nombre := regexp_replace(btrim(COALESCE(p_datos->>'madre_nombre', '')), '\s+', ' ', 'g');
    IF length(v_madre_nombre) < 3 OR length(v_madre_nombre) > 120 THEN
      RAISE EXCEPTION 'Ingresa los nombres y apellidos de la madre (3 a 120 caracteres).';
    END IF;
    v_rn_apellidos := regexp_replace(btrim(COALESCE(p_datos->>'recien_nacido_apellidos', '')), '\s+', ' ', 'g');
    IF length(v_rn_apellidos) < 2 OR length(v_rn_apellidos) > 120 THEN
      RAISE EXCEPTION 'Ingresa los apellidos del recién nacido (2 a 120 caracteres).';
    END IF;
    v_tipo_parto := upper(btrim(COALESCE(p_datos->>'tipo_parto', '')));
    IF v_tipo_parto NOT IN ('EUTOCICO', 'DISTOCICO', 'CESAREA', 'OTRO') THEN
      RAISE EXCEPTION 'Selecciona el tipo de parto (Eutócico, Distócico, Cesárea u Otro).';
    END IF;
    v_habitacion := NULLIF(regexp_replace(btrim(COALESCE(p_datos->>'habitacion', '')), '\s+', ' ', 'g'), '');
    v_diagnostico := COALESCE(
      NULLIF(regexp_replace(btrim(COALESCE(p_datos->>'diagnostico_motivo', '')), '\s+', ' ', 'g'), ''),
      'Atención neonatal - Parto ' || initcap(lower(v_tipo_parto))
    );
    v_paciente_nombre := 'RN ' || v_rn_apellidos || ' (Madre: ' || v_madre_nombre || ')';
    v_procedencia := NULL;
    v_procedencia_detalle := NULL;
  END IF;

  v_observaciones := NULLIF(btrim(COALESCE(p_datos->>'observaciones', '')), '');
  v_confirmar_faltante_kit := COALESCE((p_datos->>'confirmar_faltante_kit')::BOOLEAN, false);

  IF NULLIF(btrim(COALESCE(p_datos->>'kit_id', '')), '') IS NOT NULL THEN
    v_kit_id := (p_datos->>'kit_id')::UUID;
    SELECT * INTO v_kit FROM public.kits WHERE id = v_kit_id FOR SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'El kit seleccionado ya no existe.';
    END IF;
    IF v_kit.area_destino <> v_area.codigo THEN
      RAISE EXCEPTION 'El kit "%" pertenece al área % y no puede aplicarse a %.', v_kit.nombre, v_kit.area_destino, v_area.codigo;
    END IF;
    IF NOT v_kit.activo AND (p_id IS NULL OR v_ficha.kit_id IS DISTINCT FROM v_kit_id) THEN
      RAISE EXCEPTION 'El kit "%" está inhabilitado para nuevas fichas.', v_kit.nombre;
    END IF;
  END IF;

  v_items := p_datos->'items';
  IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' OR jsonb_array_length(v_items) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'La ficha debe incluir al menos un medicamento o dispositivo médico.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
    IF NULLIF(btrim(COALESCE(v_item->>'medicamento_id', '')), '') IS NULL THEN
      RAISE EXCEPTION 'Cada ítem debe indicar un medicamento o dispositivo válido.';
    END IF;
    v_med_id := (v_item->>'medicamento_id')::UUID;
    IF v_med_id = ANY(v_ids) THEN
      RAISE EXCEPTION 'No repitas el mismo medicamento o dispositivo en la ficha; suma su cantidad en una sola línea.';
    END IF;
    IF jsonb_typeof(v_item->'cantidad') IS DISTINCT FROM 'number' OR COALESCE(v_item->>'cantidad', '') !~ '^[1-9][0-9]*$' THEN
      RAISE EXCEPTION 'La cantidad solicitada de cada ítem debe ser un número entero mayor que cero.';
    END IF;
    v_cantidad := (v_item->>'cantidad')::INTEGER;
    v_origen_kit := COALESCE((v_item->>'origen_kit')::BOOLEAN, false);

    SELECT * INTO v_med FROM public.medicamentos WHERE id = v_med_id FOR SHARE;
    IF NOT FOUND OR NOT v_med.activo THEN
      RAISE EXCEPTION 'El ítem "%" no existe o está inhabilitado.', COALESCE(v_med.nombre_comercial, v_med_id::TEXT);
    END IF;

    v_categoria_item := upper(btrim(COALESCE(v_item->>'categoria_item', v_med.categoria, 'MEDICAMENTO')));
    IF v_categoria_item NOT IN ('MEDICAMENTO', 'DISPOSITIVO_MEDICO') THEN
      v_categoria_item := v_med.categoria;
    END IF;

    SELECT COALESCE(s.farmacia_disponible, 0) INTO v_stock_farmacia
    FROM public.consultar_stock_ubicaciones('', 0, 500) s
    WHERE s.medicamento_id = v_med_id;
    v_stock_farmacia := COALESCE(v_stock_farmacia, 0);

    IF NOT v_origen_kit AND v_stock_farmacia <= 0 THEN
      RAISE EXCEPTION 'El ítem "%" no tiene stock disponible en Farmacia y no puede seleccionarse individualmente.', v_med.nombre_comercial;
    END IF;
    IF v_cantidad > v_stock_farmacia AND NOT (v_origen_kit AND v_confirmar_faltante_kit) THEN
      RAISE EXCEPTION 'La cantidad solicitada de "%" (%) supera el stock disponible en Farmacia (%).',
        v_med.nombre_comercial, v_cantidad, v_stock_farmacia;
    END IF;

    v_ids := array_append(v_ids, v_med_id);
  END LOOP;

  IF p_id IS NULL THEN
    v_numero := nextval('public.dispensaciones_numero_seq');
    v_codigo := 'FCH-' || to_char(CURRENT_DATE, 'YYYYMMDD') || '-' || lpad(v_numero::TEXT, GREATEST(6, length(v_numero::TEXT)), '0');
    INSERT INTO public.dispensaciones(
      numero_ficha,
      tipo,
      tipo_ficha,
      kit_id,
      area_origen,
      turno,
      doctor_id,
      doctor_nombre,
      paciente_nombre,
      procedencia,
      procedencia_detalle,
      diagnostico_motivo,
      madre_nombre,
      habitacion,
      recien_nacido_apellidos,
      tipo_parto,
      prioridad,
      estado,
      tipo_atencion,
      financiamiento_id,
      financiamiento_nombre_aplicado,
      solicitado_por,
      receptor_id,
      recibido_por,
      observaciones,
      solicitud_id,
      solicitud_datos,
      updated_at
    ) VALUES (
      v_codigo,
      CASE WHEN v_kit_id IS NOT NULL THEN 'KIT' ELSE 'INDIVIDUAL' END,
      v_tipo_ficha,
      v_kit_id,
      v_area.codigo,
      v_turno,
      v_doctor_id,
      v_doctor_nombre,
      v_paciente_nombre,
      v_procedencia,
      v_procedencia_detalle,
      v_diagnostico,
      v_madre_nombre,
      v_habitacion,
      v_rn_apellidos,
      v_tipo_parto,
      v_prioridad,
      'SOLICITADO',
      v_tipo_atencion,
      v_financiamiento_id,
      v_fin.nombre,
      v_usuario,
      v_receptor_id,
      v_recibido_por,
      v_observaciones,
      p_solicitud_id,
      p_datos,
      now()
    ) RETURNING * INTO v_ficha;
    v_evento := 'FICHA_CREADA';
  ELSE
    UPDATE public.dispensaciones SET
      tipo = CASE WHEN v_kit_id IS NOT NULL THEN 'KIT' ELSE 'INDIVIDUAL' END,
      tipo_ficha = v_tipo_ficha,
      kit_id = v_kit_id,
      area_origen = v_area.codigo,
      turno = v_turno,
      doctor_id = v_doctor_id,
      doctor_nombre = v_doctor_nombre,
      paciente_nombre = v_paciente_nombre,
      procedencia = v_procedencia,
      procedencia_detalle = v_procedencia_detalle,
      diagnostico_motivo = v_diagnostico,
      madre_nombre = v_madre_nombre,
      habitacion = v_habitacion,
      recien_nacido_apellidos = v_rn_apellidos,
      tipo_parto = v_tipo_parto,
      prioridad = v_prioridad,
      tipo_atencion = v_tipo_atencion,
      financiamiento_id = v_financiamiento_id,
      financiamiento_nombre_aplicado = v_fin.nombre,
      receptor_id = v_receptor_id,
      recibido_por = v_recibido_por,
      observaciones = v_observaciones,
      solicitud_datos = p_datos,
      updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_ficha;
    DELETE FROM public.dispensacion_items WHERE dispensacion_id = p_id;
    v_evento := 'FICHA_ACTUALIZADA';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
    v_med_id := (v_item->>'medicamento_id')::UUID;
    v_cantidad := (v_item->>'cantidad')::INTEGER;
    v_origen_kit := COALESCE((v_item->>'origen_kit')::BOOLEAN, false);
    SELECT * INTO v_med FROM public.medicamentos WHERE id = v_med_id;
    v_categoria_item := upper(btrim(COALESCE(v_item->>'categoria_item', v_med.categoria, 'MEDICAMENTO')));
    IF v_categoria_item NOT IN ('MEDICAMENTO', 'DISPOSITIVO_MEDICO') THEN
      v_categoria_item := v_med.categoria;
    END IF;

    v_descuento := 0;
    v_precio_unit := NULL;
    IF v_med.precio_kairos IS NOT NULL THEN
      IF v_fin.id IS NOT NULL AND v_fin.tipo IN ('SEGURO', 'CONVENIO') AND EXISTS (
        SELECT 1 FROM public.financiamiento_medicamentos fm
        WHERE fm.financiamiento_id = v_fin.id AND fm.medicamento_id = v_med_id
      ) THEN
        v_descuento := COALESCE(v_fin.porcentaje_descuento, 0);
      END IF;
      v_precio_unit := round(v_med.precio_kairos * (1 - v_descuento / 100.0), 2);
    END IF;

    INSERT INTO public.dispensacion_items(
      dispensacion_id,
      medicamento_id,
      cantidad_solicitada,
      cantidad_entregada,
      categoria_item,
      origen_kit,
      precio_kairos_aplicado,
      porcentaje_descuento_aplicado,
      precio_unitario_aplicado
    ) VALUES (
      v_ficha.id,
      v_med_id,
      v_cantidad,
      0,
      v_categoria_item,
      v_origen_kit,
      v_med.precio_kairos,
      v_descuento,
      v_precio_unit
    );
  END LOOP;

  SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.id), '[]'::JSONB) INTO v_items_guardados
  FROM public.dispensacion_items i WHERE i.dispensacion_id = v_ficha.id;

  v_resultado := to_jsonb(v_ficha) || jsonb_build_object('items', v_items_guardados);

  INSERT INTO public.auditoria_trazabilidad(
    tipo_evento,
    entidad_referencia_id,
    tabla_referencia,
    usuario_id,
    area_origen,
    area_destino,
    estado_anterior,
    estado_nuevo,
    descripcion,
    detalles_extra
  ) VALUES (
    v_evento,
    v_ficha.id,
    'dispensaciones',
    v_usuario,
    v_area.codigo,
    'FARMACIA',
    v_antes,
    v_resultado,
    CASE WHEN v_evento = 'FICHA_CREADA'
      THEN 'Registro de ficha de pedido ' || v_ficha.numero_ficha || ' (' || v_tipo_ficha || ')'
      ELSE 'Edición de ficha de pedido ' || v_ficha.numero_ficha || ' (' || v_tipo_ficha || ')'
    END,
    jsonb_build_object(
      'solicitud_id', p_solicitud_id,
      'kit_id', v_kit_id,
      'tipo_ficha', v_tipo_ficha,
      'total_items', jsonb_array_length(v_items)
    )
  );

  RETURN v_resultado;
END;
$$;
REVOKE ALL ON FUNCTION public.registrar_ficha_hu003(UUID, UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.registrar_ficha_hu003(UUID, UUID, JSONB) TO authenticated;

REVOKE INSERT, UPDATE, DELETE ON public.dispensaciones, public.dispensacion_items FROM authenticated, anon;

-- =============================================================================
-- SPRINT 7 · SEMANA 4: ATENCIÓN Y ENTREGA DE FICHAS (HU-006 A HU-011 + CONTRATO HU-025)
-- Responsables: Walter Salas (HU-008..HU-011) y David Anampa (HU-006, HU-007, HU-025)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.sitra_usuario_tiene_area(p_area TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.activo = true
      AND (
        p.rol IN ('ADMINISTRADOR', 'FARMACIA', 'JEFATURA_FARMACIA', 'ALMACEN')
        OR upper(btrim(COALESCE(p_area, ''))) = ANY(COALESCE(p.areas_asignadas, '{}'))
        OR EXISTS (
          SELECT 1
          FROM public.profile_areas pa
          JOIN public.areas a ON a.id = pa.area_id
          WHERE pa.profile_id = p.id
            AND upper(btrim(a.codigo)) = upper(btrim(COALESCE(p_area, '')))
            AND a.activo = true
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION public.sitra_usuario_tiene_area(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sitra_usuario_tiene_area(TEXT) TO authenticated;

ALTER TABLE public.dispensaciones
  ADD COLUMN IF NOT EXISTS preparado_por UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS fecha_preparacion TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS fecha_listo_recojo TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS notas_farmacia TEXT,
  ADD COLUMN IF NOT EXISTS observacion_entrega TEXT,
  ADD COLUMN IF NOT EXISTS anulado_por UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS motivo_anulacion TEXT,
  ADD COLUMN IF NOT EXISTS fecha_anulacion TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS operacion_atencion_id UUID;

ALTER TABLE public.dispensacion_items
  ADD COLUMN IF NOT EXISTS observacion_item TEXT,
  ADD COLUMN IF NOT EXISTS costo_unitario_aplicado NUMERIC(12, 2);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'chk_dispensacion_items_costo_no_negativo'
      AND conrelid = 'public.dispensacion_items'::regclass
  ) THEN
    ALTER TABLE public.dispensacion_items
      ADD CONSTRAINT chk_dispensacion_items_costo_no_negativo
      CHECK (costo_unitario_aplicado IS NULL OR costo_unitario_aplicado >= 0);
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_dispensaciones_estado_fecha
  ON public.dispensaciones(estado, fecha_creacion DESC);

CREATE INDEX IF NOT EXISTS idx_dispensaciones_prioridad_estado
  ON public.dispensaciones(prioridad, estado, fecha_creacion DESC);

CREATE INDEX IF NOT EXISTS idx_dispensaciones_operacion_atencion
  ON public.dispensaciones(operacion_atencion_id)
  WHERE operacion_atencion_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.dispensacion_item_lotes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dispensacion_id UUID NOT NULL REFERENCES public.dispensaciones(id) ON DELETE CASCADE,
  dispensacion_item_id UUID NOT NULL REFERENCES public.dispensacion_items(id) ON DELETE CASCADE,
  medicamento_id UUID NOT NULL REFERENCES public.medicamentos(id) ON DELETE RESTRICT,
  lote_id UUID NOT NULL REFERENCES public.lotes(id) ON DELETE RESTRICT,
  cantidad INTEGER NOT NULL CHECK (cantidad > 0),
  cantidad_reingresada INTEGER NOT NULL DEFAULT 0 CHECK (cantidad_reingresada >= 0 AND cantidad_reingresada <= cantidad),
  costo_compra_lote NUMERIC(12, 2) CHECK (costo_compra_lote IS NULL OR costo_compra_lote >= 0),
  precio_venta_lote NUMERIC(12, 2) CHECK (precio_venta_lote IS NULL OR precio_venta_lote >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
  reingresado_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_disp_item_lotes_dispensacion
  ON public.dispensacion_item_lotes(dispensacion_id);

CREATE INDEX IF NOT EXISTS idx_disp_item_lotes_item
  ON public.dispensacion_item_lotes(dispensacion_item_id);

CREATE INDEX IF NOT EXISTS idx_disp_item_lotes_medicamento_created
  ON public.dispensacion_item_lotes(medicamento_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_disp_item_lotes_lote
  ON public.dispensacion_item_lotes(lote_id);

ALTER TABLE public.dispensacion_item_lotes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS disp_item_lotes_select_authenticated ON public.dispensacion_item_lotes;
CREATE POLICY disp_item_lotes_select_authenticated
  ON public.dispensacion_item_lotes
  FOR SELECT TO authenticated
  USING (
    public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
    OR (
      public.sitra_rol_actual() = 'ENFERMERIA'
      AND EXISTS (
        SELECT 1
        FROM public.dispensaciones d
        WHERE d.id = dispensacion_item_lotes.dispensacion_id
          AND (
            public.sitra_usuario_tiene_area(d.area_origen)
            OR d.solicitado_por = auth.uid()
          )
      )
    )
  );

REVOKE INSERT, UPDATE, DELETE ON public.dispensacion_item_lotes FROM authenticated, anon;

DROP POLICY IF EXISTS dispensaciones_select_authenticated ON public.dispensaciones;
CREATE POLICY dispensaciones_select_authenticated
  ON public.dispensaciones
  FOR SELECT TO authenticated
  USING (
    public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
    OR (
      public.sitra_rol_actual() = 'ENFERMERIA'
      AND (
        public.sitra_usuario_tiene_area(area_origen)
        OR solicitado_por = auth.uid()
      )
    )
  );

DROP POLICY IF EXISTS dispensacion_items_select_authenticated ON public.dispensacion_items;
CREATE POLICY dispensacion_items_select_authenticated
  ON public.dispensacion_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.dispensaciones d
      WHERE d.id = dispensacion_items.dispensacion_id
        AND (
          public.sitra_rol_actual() IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
          OR (
            public.sitra_rol_actual() = 'ENFERMERIA'
            AND (
              public.sitra_usuario_tiene_area(d.area_origen)
              OR d.solicitado_por = auth.uid()
            )
          )
        )
    )
  );

CREATE OR REPLACE FUNCTION public.listar_fichas_hu006(
  p_area TEXT DEFAULT NULL,
  p_estado TEXT DEFAULT NULL,
  p_tipo_ficha TEXT DEFAULT NULL,
  p_prioridad TEXT DEFAULT NULL,
  p_turno TEXT DEFAULT NULL,
  p_busqueda TEXT DEFAULT NULL,
  p_limite INTEGER DEFAULT 80
) RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_area TEXT := NULLIF(upper(btrim(COALESCE(p_area, ''))), '');
  v_estado TEXT := NULLIF(upper(btrim(COALESCE(p_estado, ''))), '');
  v_tipo_ficha TEXT := NULLIF(upper(btrim(COALESCE(p_tipo_ficha, ''))), '');
  v_prioridad TEXT := NULLIF(upper(btrim(COALESCE(p_prioridad, ''))), '');
  v_turno TEXT := NULLIF(upper(btrim(COALESCE(p_turno, ''))), '');
  v_busqueda TEXT := NULLIF(btrim(COALESCE(p_busqueda, '')), '');
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 80), 1), 300);
  v_resultado JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar las fichas de pedido.' USING ERRCODE = '42501';
  END IF;

  IF v_rol = 'ENFERMERIA' AND v_area IS NOT NULL AND v_area <> 'TODAS' THEN
    IF NOT public.sitra_usuario_tiene_area(v_area) THEN
      RAISE EXCEPTION 'No tienes permiso para consultar fichas del área %.', v_area USING ERRCODE = '42501';
    END IF;
  END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ),
  fichas_filtradas AS (
    SELECT
      d.*,
      COALESCE(a.nombre, d.area_origen) AS area_nombre,
      COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
      k.nombre AS kit_nombre,
      ps.nombre AS solicitado_por_nombre,
      pp.nombre AS preparado_por_nombre,
      pe.nombre AS entregado_por_nombre,
      pa.nombre AS anulado_por_nombre
    FROM public.dispensaciones d
    LEFT JOIN public.areas a ON a.codigo = d.area_origen
    LEFT JOIN public.kits k ON k.id = d.kit_id
    LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
    LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
    LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
    LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
    WHERE (
        v_rol IN ('ADMINISTRADOR', 'JEFATURA_FARMACIA', 'FARMACIA', 'ALMACEN')
        OR (
          v_rol = 'ENFERMERIA'
          AND (
            public.sitra_usuario_tiene_area(d.area_origen)
            OR d.solicitado_por = v_uid
          )
        )
      )
      AND (v_area IS NULL OR v_area = 'TODAS' OR d.area_origen = v_area)
      AND (v_estado IS NULL OR v_estado = 'TODOS' OR d.estado = v_estado)
      AND (v_tipo_ficha IS NULL OR v_tipo_ficha = 'TODOS' OR d.tipo_ficha = v_tipo_ficha)
      AND (v_prioridad IS NULL OR v_prioridad = 'TODAS' OR d.prioridad = v_prioridad)
      AND (v_turno IS NULL OR v_turno = 'TODOS' OR d.turno = v_turno)
      AND (
        v_busqueda IS NULL
        OR COALESCE(d.numero_ficha, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.paciente_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.madre_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recien_nacido_apellidos, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.doctor_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recibido_por, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.diagnostico_motivo, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(k.nombre, '') ILIKE '%' || v_busqueda || '%'
      )
    ORDER BY d.fecha_creacion DESC, d.id DESC
    LIMIT v_limite
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'numero_ficha', f.numero_ficha,
        'tipo', f.tipo,
        'tipo_ficha', f.tipo_ficha,
        'kit_id', f.kit_id,
        'kit_nombre', f.kit_nombre,
        'area_origen', f.area_origen,
        'area_nombre', f.area_nombre,
        'area_tema_color', f.area_tema_color,
        'turno', f.turno,
        'prioridad', f.prioridad,
        'estado', f.estado,
        'tipo_atencion', f.tipo_atencion,
        'financiamiento_id', f.financiamiento_id,
        'financiamiento_nombre_aplicado', f.financiamiento_nombre_aplicado,
        'doctor_id', f.doctor_id,
        'doctor_nombre', f.doctor_nombre,
        'receptor_id', f.receptor_id,
        'recibido_por', f.recibido_por,
        'paciente_nombre', f.paciente_nombre,
        'procedencia', f.procedencia,
        'procedencia_detalle', f.procedencia_detalle,
        'diagnostico_motivo', f.diagnostico_motivo,
        'madre_nombre', f.madre_nombre,
        'habitacion', f.habitacion,
        'recien_nacido_apellidos', f.recien_nacido_apellidos,
        'tipo_parto', f.tipo_parto,
        'observaciones', f.observaciones,
        'notas_farmacia', f.notas_farmacia,
        'observacion_entrega', f.observacion_entrega,
        'solicitado_por', f.solicitado_por,
        'solicitado_por_nombre', f.solicitado_por_nombre,
        'preparado_por', f.preparado_por,
        'preparado_por_nombre', f.preparado_por_nombre,
        'entregado_por', f.entregado_por,
        'entregado_por_nombre', f.entregado_por_nombre,
        'anulado_por', f.anulado_por,
        'anulado_por_nombre', f.anulado_por_nombre,
        'motivo_anulacion', f.motivo_anulacion,
        'fecha_creacion', f.fecha_creacion,
        'fecha_preparacion', f.fecha_preparacion,
        'fecha_listo_recojo', f.fecha_listo_recojo,
        'fecha_entrega', f.fecha_entrega,
        'fecha_anulacion', f.fecha_anulacion,
        'updated_at', f.updated_at,
        'items', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', di.id,
              'medicamento_id', di.medicamento_id,
              'nombre_comercial', m.nombre_comercial,
              'principio_activo', m.principio_activo,
              'presentacion', m.presentacion,
              'laboratorio', m.laboratorio,
              'unidad', m.unidad_presentacion,
              'categoria_item', di.categoria_item,
              'cantidad_solicitada', di.cantidad_solicitada,
              'cantidad_entregada', di.cantidad_entregada,
              'observacion_item', di.observacion_item,
              'origen_kit', di.origen_kit,
              'precio_kairos_aplicado', di.precio_kairos_aplicado,
              'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
              'precio_unitario_aplicado', di.precio_unitario_aplicado,
              'costo_unitario_aplicado', di.costo_unitario_aplicado,
              'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0)
            )
            ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
          )
          FROM public.dispensacion_items di
          JOIN public.medicamentos m ON m.id = di.medicamento_id
          LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
          WHERE di.dispensacion_id = f.id
        ), '[]'::JSONB)
      )
      ORDER BY f.fecha_creacion DESC, f.id DESC
    ),
    '[]'::JSONB
  ) INTO v_resultado
  FROM fichas_filtradas f;

  RETURN v_resultado;
END;
$$;

REVOKE ALL ON FUNCTION public.listar_fichas_hu006(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.listar_fichas_hu006(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER) TO authenticated;

CREATE OR REPLACE FUNCTION public.obtener_detalle_ficha_hu007(
  p_ficha_id UUID
) RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_ficha RECORD;
  v_items JSONB;
  v_historial JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el detalle de la ficha.' USING ERRCODE = '42501';
  END IF;

  IF p_ficha_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de ficha inválido.';
  END IF;

  SELECT
    d.*,
    COALESCE(a.nombre, d.area_origen) AS area_nombre,
    COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
    k.nombre AS kit_nombre,
    ps.nombre AS solicitado_por_nombre,
    pp.nombre AS preparado_por_nombre,
    pe.nombre AS entregado_por_nombre,
    pa.nombre AS anulado_por_nombre
  INTO v_ficha
  FROM public.dispensaciones d
  LEFT JOIN public.areas a ON a.codigo = d.area_origen
  LEFT JOIN public.kits k ON k.id = d.kit_id
  LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
  LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
  LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
  LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
  WHERE d.id = p_ficha_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La ficha solicitada no existe.';
  END IF;

  IF v_rol = 'ENFERMERIA'
     AND NOT public.sitra_usuario_tiene_area(v_ficha.area_origen)
     AND v_ficha.solicitado_por IS DISTINCT FROM v_uid THEN
    RAISE EXCEPTION 'No tienes permiso para ver esta ficha del área %.', v_ficha.area_origen USING ERRCODE = '42501';
  END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', di.id,
        'medicamento_id', di.medicamento_id,
        'nombre_comercial', m.nombre_comercial,
        'principio_activo', m.principio_activo,
        'presentacion', m.presentacion,
        'laboratorio', m.laboratorio,
        'unidad', m.unidad_presentacion,
        'categoria_item', di.categoria_item,
        'cantidad_solicitada', di.cantidad_solicitada,
        'cantidad_entregada', di.cantidad_entregada,
        'observacion_item', di.observacion_item,
        'origen_kit', di.origen_kit,
        'precio_kairos_aplicado', di.precio_kairos_aplicado,
        'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
        'precio_unitario_aplicado', di.precio_unitario_aplicado,
        'costo_unitario_aplicado', di.costo_unitario_aplicado,
        'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0),
        'lotes_despachados', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', dil.id,
              'lote_id', dil.lote_id,
              'numero_lote', l.numero_lote,
              'fecha_vencimiento', l.fecha_vencimiento,
              'cantidad', dil.cantidad,
              'cantidad_reingresada', dil.cantidad_reingresada,
              'costo_compra_lote', dil.costo_compra_lote,
              'precio_venta_lote', dil.precio_venta_lote,
              'created_at', dil.created_at,
              'reingresado_at', dil.reingresado_at
            )
            ORDER BY l.fecha_vencimiento ASC, dil.created_at ASC
          )
          FROM public.dispensacion_item_lotes dil
          JOIN public.lotes l ON l.id = dil.lote_id
          WHERE dil.dispensacion_item_id = di.id
        ), '[]'::JSONB)
      )
      ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
    ),
    '[]'::JSONB
  ) INTO v_items
  FROM public.dispensacion_items di
  JOIN public.medicamentos m ON m.id = di.medicamento_id
  LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
  WHERE di.dispensacion_id = p_ficha_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'tipo_evento', a.tipo_evento,
        'fecha_evento', a.fecha,
        'usuario_id', a.usuario_id,
        'usuario_nombre', COALESCE(u.nombre, 'Sistema'),
        'usuario_rol', u.rol,
        'area_origen', a.area_origen,
        'area_destino', a.area_destino,
        'medicamento_id', a.medicamento_id,
        'medicamento_nombre', m.nombre_comercial,
        'lote_id', a.lote_id,
        'numero_lote', l.numero_lote,
        'cantidad', a.cantidad,
        'descripcion', a.descripcion,
        'detalles_extra', a.detalles_extra
      )
      ORDER BY a.fecha ASC, a.id ASC
    ),
    '[]'::JSONB
  ) INTO v_historial
  FROM public.auditoria_trazabilidad a
  LEFT JOIN public.profiles u ON u.id = a.usuario_id
  LEFT JOIN public.medicamentos m ON m.id = a.medicamento_id
  LEFT JOIN public.lotes l ON l.id = a.lote_id
  WHERE (a.tabla_referencia = 'dispensaciones' AND a.entidad_referencia_id = p_ficha_id)
     OR (a.detalles_extra->>'ficha_id' = p_ficha_id::text);

  RETURN jsonb_build_object(
    'id', v_ficha.id,
    'numero_ficha', v_ficha.numero_ficha,
    'tipo', v_ficha.tipo,
    'tipo_ficha', v_ficha.tipo_ficha,
    'kit_id', v_ficha.kit_id,
    'kit_nombre', v_ficha.kit_nombre,
    'area_origen', v_ficha.area_origen,
    'area_nombre', v_ficha.area_nombre,
    'area_tema_color', v_ficha.area_tema_color,
    'turno', v_ficha.turno,
    'prioridad', v_ficha.prioridad,
    'estado', v_ficha.estado,
    'tipo_atencion', v_ficha.tipo_atencion,
    'financiamiento_id', v_ficha.financiamiento_id,
    'financiamiento_nombre_aplicado', v_ficha.financiamiento_nombre_aplicado,
    'doctor_id', v_ficha.doctor_id,
    'doctor_nombre', v_ficha.doctor_nombre,
    'receptor_id', v_ficha.receptor_id,
    'recibido_por', v_ficha.recibido_por,
    'paciente_nombre', v_ficha.paciente_nombre,
    'procedencia', v_ficha.procedencia,
    'procedencia_detalle', v_ficha.procedencia_detalle,
    'diagnostico_motivo', v_ficha.diagnostico_motivo,
    'madre_nombre', v_ficha.madre_nombre,
    'habitacion', v_ficha.habitacion,
    'recien_nacido_apellidos', v_ficha.recien_nacido_apellidos,
    'tipo_parto', v_ficha.tipo_parto,
    'observaciones', v_ficha.observaciones,
    'notas_farmacia', v_ficha.notas_farmacia,
    'observacion_entrega', v_ficha.observacion_entrega,
    'solicitado_por', v_ficha.solicitado_por,
    'solicitado_por_nombre', v_ficha.solicitado_por_nombre,
    'preparado_por', v_ficha.preparado_por,
    'preparado_por_nombre', v_ficha.preparado_por_nombre,
    'entregado_por', v_ficha.entregado_por,
    'entregado_por_nombre', v_ficha.entregado_por_nombre,
    'anulado_por', v_ficha.anulado_por,
    'anulado_por_nombre', v_ficha.anulado_por_nombre,
    'motivo_anulacion', v_ficha.motivo_anulacion,
    'fecha_creacion', v_ficha.fecha_creacion,
    'fecha_preparacion', v_ficha.fecha_preparacion,
    'fecha_listo_recojo', v_ficha.fecha_listo_recojo,
    'fecha_entrega', v_ficha.fecha_entrega,
    'fecha_anulacion', v_ficha.fecha_anulacion,
    'updated_at', v_ficha.updated_at,
    'items', v_items,
    'historial', v_historial
  );
END;
$$;

REVOKE ALL ON FUNCTION public.obtener_detalle_ficha_hu007(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.obtener_detalle_ficha_hu007(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.procesar_ficha_dispensacion_hu008_hu011(
  p_operacion_id UUID,
  p_ficha_id UUID,
  p_accion TEXT,
  p_items JSONB DEFAULT '[]'::JSONB,
  p_notas TEXT DEFAULT NULL,
  p_motivo TEXT DEFAULT NULL,
  p_receptor_id UUID DEFAULT NULL,
  p_recibido_por TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT := public.sitra_rol_actual();
  v_accion TEXT := upper(btrim(COALESCE(p_accion, '')));
  v_notas TEXT := NULLIF(btrim(COALESCE(p_notas, '')), '');
  v_motivo TEXT := NULLIF(btrim(COALESCE(p_motivo, '')), '');
  v_ficha public.dispensaciones%ROWTYPE;
  v_estado_anterior TEXT;
  v_item_json JSONB;
  v_item_id UUID;
  v_med_id UUID;
  v_cant_entregada INTEGER;
  v_obs_item TEXT;
  v_item_row RECORD;
  v_stock_disp INTEGER;
  v_total_entregado INTEGER := 0;
  v_total_solicitado INTEGER := 0;
  v_receptor_id UUID;
  v_recibido_por TEXT;
  v_receptor public.profiles%ROWTYPE;
  v_restante INTEGER;
  v_tomar INTEGER;
  v_costo_acumulado NUMERIC(14, 4);
  v_stock_lote RECORD;
  v_lote_desp RECORD;
  v_devolver INTEGER;
  v_unidades_reingresadas INTEGER := 0;
  v_lotes_afectados INTEGER := 0;
BEGIN
  IF v_usuario IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión con un perfil activo para operar fichas.' USING ERRCODE = '42501';
  END IF;

  IF p_operacion_id IS NULL THEN
    RAISE EXCEPTION 'Falta el identificador de operación (idempotencia contra doble pulsación).';
  END IF;

  IF p_ficha_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de ficha inválido.';
  END IF;

  IF v_accion NOT IN (
    'INICIAR_PREPARACION',
    'GUARDAR_PREPARACION',
    'MARCAR_LISTO_RECOJO',
    'CONFIRMAR_ENTREGA',
    'ANULAR_FICHA'
  ) THEN
    RAISE EXCEPTION 'Acción de atención de ficha no reconocida (%).', v_accion;
  END IF;

  PERFORM pg_advisory_xact_lock(700811, hashtext(p_ficha_id::text));

  SELECT * INTO v_ficha
  FROM public.dispensaciones
  WHERE id = p_ficha_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La ficha seleccionada ya no existe.';
  END IF;

  IF v_ficha.operacion_atencion_id = p_operacion_id THEN
    RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
  END IF;

  v_estado_anterior := v_ficha.estado;

  IF v_accion = 'INICIAR_PREPARACION' THEN
    IF v_rol NOT IN ('FARMACIA', 'ADMINISTRADOR') THEN
      RAISE EXCEPTION 'Solo Farmacia o Administración pueden iniciar la preparación de una ficha.' USING ERRCODE = '42501';
    END IF;

    IF v_ficha.estado = 'EN_PREPARACION' THEN
      RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
    END IF;

    IF v_ficha.estado <> 'SOLICITADO' THEN
      RAISE EXCEPTION 'Solo se puede iniciar la preparación de fichas en estado SOLICITADO (estado actual: %).', v_ficha.estado;
    END IF;

    FOR v_item_row IN
      SELECT di.id, di.medicamento_id, di.cantidad_solicitada, di.cantidad_entregada
      FROM public.dispensacion_items di
      WHERE di.dispensacion_id = p_ficha_id
      FOR UPDATE
    LOOP
      IF v_item_row.cantidad_entregada = 0 THEN
        SELECT COALESCE(SUM(s.cantidad), 0)::INTEGER
          INTO v_stock_disp
        FROM public.inventario_stock s
        JOIN public.lotes l ON l.id = s.lote_id
        WHERE l.medicamento_id = v_item_row.medicamento_id
          AND s.area_codigo = 'FARMACIA'
          AND s.cantidad > 0
          AND l.activo = true
          AND l.fecha_vencimiento >= CURRENT_DATE;

        UPDATE public.dispensacion_items
           SET cantidad_entregada = LEAST(v_item_row.cantidad_solicitada, v_stock_disp),
               observacion_item = CASE
                 WHEN v_stock_disp < v_item_row.cantidad_solicitada AND observacion_item IS NULL
                   THEN 'Stock disponible parcial en Farmacia (' || v_stock_disp || ' de ' || v_item_row.cantidad_solicitada || ')'
                 ELSE observacion_item
               END
         WHERE id = v_item_row.id;
      END IF;
    END LOOP;

    UPDATE public.dispensaciones
       SET estado = 'EN_PREPARACION',
           preparado_por = v_usuario,
           fecha_preparacion = COALESCE(fecha_preparacion, now()),
           notas_farmacia = COALESCE(v_notas, notas_farmacia),
           operacion_atencion_id = p_operacion_id,
           updated_at = now()
     WHERE id = p_ficha_id;

    INSERT INTO public.auditoria_trazabilidad(
      tipo_evento,
      entidad_referencia_id,
      tabla_referencia,
      usuario_id,
      area_origen,
      area_destino,
      estado_anterior,
      estado_nuevo,
      descripcion,
      detalles_extra
    ) VALUES (
      'FICHA_EN_PREPARACION',
      p_ficha_id,
      'dispensaciones',
      v_usuario,
      'FARMACIA',
      v_ficha.area_origen,
      jsonb_build_object('estado', v_estado_anterior),
      jsonb_build_object('estado', 'EN_PREPARACION', 'notas_farmacia', v_notas),
      'Inicio de preparación en Farmacia de la ficha ' || v_ficha.numero_ficha,
      jsonb_build_object(
        'ficha_id', p_ficha_id,
        'numero_ficha', v_ficha.numero_ficha,
        'operacion_id', p_operacion_id
      )
    );

    RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
  END IF;

  IF v_accion IN ('GUARDAR_PREPARACION', 'MARCAR_LISTO_RECOJO') THEN
    IF v_rol NOT IN ('FARMACIA', 'ADMINISTRADOR') THEN
      RAISE EXCEPTION 'Solo Farmacia o Administración pueden registrar cantidades despachadas y preparar fichas.' USING ERRCODE = '42501';
    END IF;

    IF v_ficha.estado NOT IN ('SOLICITADO', 'EN_PREPARACION', 'LISTO_PARA_RECOJO') THEN
      RAISE EXCEPTION 'No se puede modificar la preparación de una ficha en estado %.', v_ficha.estado;
    END IF;

    IF p_items IS NOT NULL AND jsonb_typeof(p_items) = 'array' AND jsonb_array_length(p_items) > 0 THEN
      FOR v_item_json IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        v_item_id := NULLIF(btrim(COALESCE(v_item_json->>'item_id', v_item_json->>'id', '')), '')::UUID;
        v_med_id := NULLIF(btrim(COALESCE(v_item_json->>'medicamento_id', '')), '')::UUID;
        v_cant_entregada := COALESCE((v_item_json->>'cantidad_entregada')::INTEGER, -1);
        v_obs_item := NULLIF(btrim(COALESCE(v_item_json->>'observacion_item', '')), '');

        SELECT di.*, m.nombre_comercial
          INTO v_item_row
        FROM public.dispensacion_items di
        JOIN public.medicamentos m ON m.id = di.medicamento_id
        WHERE di.dispensacion_id = p_ficha_id
          AND (
            (v_item_id IS NOT NULL AND di.id = v_item_id)
            OR (v_item_id IS NULL AND v_med_id IS NOT NULL AND di.medicamento_id = v_med_id)
          )
        FOR UPDATE OF di;

        IF NOT FOUND THEN
          RAISE EXCEPTION 'Uno de los ítems enviados no pertenece a esta ficha.';
        END IF;

        IF v_cant_entregada < 0 OR v_cant_entregada > v_item_row.cantidad_solicitada THEN
          RAISE EXCEPTION 'La cantidad a despachar de "%" (%) debe estar entre 0 y % (cantidad solicitada).',
            v_item_row.nombre_comercial, v_cant_entregada, v_item_row.cantidad_solicitada;
        END IF;

        SELECT COALESCE(SUM(s.cantidad), 0)::INTEGER
          INTO v_stock_disp
        FROM public.inventario_stock s
        JOIN public.lotes l ON l.id = s.lote_id
        WHERE l.medicamento_id = v_item_row.medicamento_id
          AND s.area_codigo = 'FARMACIA'
          AND s.cantidad > 0
          AND l.activo = true
          AND l.fecha_vencimiento >= CURRENT_DATE;

        IF v_cant_entregada > v_stock_disp THEN
          RAISE EXCEPTION 'Stock insuficiente en Farmacia para "%" (a despachar: %, disponible vigente: %). Ajusta la cantidad despachada.',
            v_item_row.nombre_comercial, v_cant_entregada, v_stock_disp;
        END IF;

        IF v_cant_entregada < v_item_row.cantidad_solicitada
           AND v_obs_item IS NULL
           AND v_notas IS NULL THEN
          RAISE EXCEPTION 'El ítem "%" tiene despacho parcial (% de % solicitados). Registra una observación en el ítem indicando el motivo.',
            v_item_row.nombre_comercial, v_cant_entregada, v_item_row.cantidad_solicitada;
        END IF;

        UPDATE public.dispensacion_items
           SET cantidad_entregada = v_cant_entregada,
               observacion_item = v_obs_item
         WHERE id = v_item_row.id;
      END LOOP;
    END IF;

    FOR v_item_row IN
      SELECT di.*, m.nombre_comercial
      FROM public.dispensacion_items di
      JOIN public.medicamentos m ON m.id = di.medicamento_id
      WHERE di.dispensacion_id = p_ficha_id
    LOOP
      v_total_solicitado := v_total_solicitado + v_item_row.cantidad_solicitada;
      v_total_entregado := v_total_entregado + v_item_row.cantidad_entregada;

      IF v_accion = 'MARCAR_LISTO_RECOJO' THEN
        SELECT COALESCE(SUM(s.cantidad), 0)::INTEGER
          INTO v_stock_disp
        FROM public.inventario_stock s
        JOIN public.lotes l ON l.id = s.lote_id
        WHERE l.medicamento_id = v_item_row.medicamento_id
          AND s.area_codigo = 'FARMACIA'
          AND s.cantidad > 0
          AND l.activo = true
          AND l.fecha_vencimiento >= CURRENT_DATE;

        IF v_item_row.cantidad_entregada > v_stock_disp THEN
          RAISE EXCEPTION 'Stock insuficiente en Farmacia para "%" (a despachar: %, disponible vigente: %).',
            v_item_row.nombre_comercial, v_item_row.cantidad_entregada, v_stock_disp;
        END IF;

        IF v_item_row.cantidad_entregada < v_item_row.cantidad_solicitada
           AND NULLIF(btrim(COALESCE(v_item_row.observacion_item, '')), '') IS NULL
           AND v_notas IS NULL
           AND NULLIF(btrim(COALESCE(v_ficha.notas_farmacia, '')), '') IS NULL THEN
          RAISE EXCEPTION 'El ítem "%" tiene despacho parcial (% de % solicitados). Ingresa una observación justificativa.',
            v_item_row.nombre_comercial, v_item_row.cantidad_entregada, v_item_row.cantidad_solicitada;
        END IF;
      END IF;
    END LOOP;

    IF v_accion = 'MARCAR_LISTO_RECOJO' AND v_total_entregado <= 0 THEN
      RAISE EXCEPTION 'Debes despachar al menos 1 unidad en la ficha para marcarla como LISTA PARA RECOJO (si no se atenderá ningún ítem, anula la ficha con motivo).';
    END IF;

    UPDATE public.dispensaciones
       SET estado = CASE
             WHEN v_accion = 'MARCAR_LISTO_RECOJO' THEN 'LISTO_PARA_RECOJO'
             WHEN estado = 'SOLICITADO' THEN 'EN_PREPARACION'
             ELSE estado
           END,
           preparado_por = COALESCE(preparado_por, v_usuario),
           fecha_preparacion = COALESCE(fecha_preparacion, now()),
           fecha_listo_recojo = CASE
             WHEN v_accion = 'MARCAR_LISTO_RECOJO' THEN now()
             ELSE fecha_listo_recojo
           END,
           notas_farmacia = COALESCE(v_notas, notas_farmacia),
           operacion_atencion_id = p_operacion_id,
           updated_at = now()
     WHERE id = p_ficha_id;

    INSERT INTO public.auditoria_trazabilidad(
      tipo_evento,
      entidad_referencia_id,
      tabla_referencia,
      usuario_id,
      area_origen,
      area_destino,
      cantidad,
      estado_anterior,
      estado_nuevo,
      descripcion,
      detalles_extra
    ) VALUES (
      CASE WHEN v_accion = 'MARCAR_LISTO_RECOJO' THEN 'FICHA_LISTA_PARA_RECOJO' ELSE 'FICHA_DESPACHO_ACTUALIZADO' END,
      p_ficha_id,
      'dispensaciones',
      v_usuario,
      'FARMACIA',
      v_ficha.area_origen,
      v_total_entregado,
      jsonb_build_object('estado', v_estado_anterior),
      jsonb_build_object(
        'estado', CASE WHEN v_accion = 'MARCAR_LISTO_RECOJO' THEN 'LISTO_PARA_RECOJO' ELSE 'EN_PREPARACION' END,
        'total_solicitado', v_total_solicitado,
        'total_entregado', v_total_entregado,
        'notas_farmacia', COALESCE(v_notas, v_ficha.notas_farmacia)
      ),
      CASE
        WHEN v_accion = 'MARCAR_LISTO_RECOJO'
          THEN 'Ficha ' || v_ficha.numero_ficha || ' preparada y lista para recojo (' || v_total_entregado || '/' || v_total_solicitado || ' und.)'
        ELSE 'Actualización de cantidades de despacho en ficha ' || v_ficha.numero_ficha || ' (' || v_total_entregado || '/' || v_total_solicitado || ' und.)'
      END,
      jsonb_build_object(
        'ficha_id', p_ficha_id,
        'numero_ficha', v_ficha.numero_ficha,
        'operacion_id', p_operacion_id,
        'total_solicitado', v_total_solicitado,
        'total_entregado', v_total_entregado,
        'despacho_parcial', (v_total_entregado < v_total_solicitado)
      )
    );

    RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
  END IF;

  IF v_accion = 'CONFIRMAR_ENTREGA' THEN
    IF v_rol NOT IN ('FARMACIA', 'ADMINISTRADOR')
       AND NOT (v_rol = 'ENFERMERIA' AND public.sitra_usuario_tiene_area(v_ficha.area_origen)) THEN
      RAISE EXCEPTION 'No tienes permiso para confirmar la entrega/recojo de esta ficha.' USING ERRCODE = '42501';
    END IF;

    IF v_ficha.estado = 'ENTREGADO' THEN
      RAISE EXCEPTION 'Esta ficha ya fue entregada anteriormente y su stock ya fue descontado.';
    END IF;

    IF v_ficha.estado NOT IN ('LISTO_PARA_RECOJO', 'EN_PREPARACION') THEN
      RAISE EXCEPTION 'La ficha debe estar en estado LISTO_PARA_RECOJO o EN_PREPARACION para confirmar la entrega (estado actual: %).', v_ficha.estado;
    END IF;

    IF v_ficha.estado = 'EN_PREPARACION' AND v_rol = 'ENFERMERIA' THEN
      RAISE EXCEPTION 'Farmacia aún no ha marcado la ficha como LISTA PARA RECOJO.';
    END IF;

    IF EXISTS (SELECT 1 FROM public.dispensacion_item_lotes WHERE dispensacion_id = p_ficha_id) THEN
      RAISE EXCEPTION 'Esta ficha ya registra descuento de stock por lote; operación abortada para evitar doble descuento.';
    END IF;

    IF v_rol IN ('FARMACIA', 'ADMINISTRADOR')
       AND p_items IS NOT NULL
       AND jsonb_typeof(p_items) = 'array'
       AND jsonb_array_length(p_items) > 0 THEN
      FOR v_item_json IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        v_item_id := NULLIF(btrim(COALESCE(v_item_json->>'item_id', v_item_json->>'id', '')), '')::UUID;
        v_med_id := NULLIF(btrim(COALESCE(v_item_json->>'medicamento_id', '')), '')::UUID;
        v_cant_entregada := COALESCE((v_item_json->>'cantidad_entregada')::INTEGER, -1);
        v_obs_item := NULLIF(btrim(COALESCE(v_item_json->>'observacion_item', '')), '');

        SELECT di.*, m.nombre_comercial
          INTO v_item_row
        FROM public.dispensacion_items di
        JOIN public.medicamentos m ON m.id = di.medicamento_id
        WHERE di.dispensacion_id = p_ficha_id
          AND (
            (v_item_id IS NOT NULL AND di.id = v_item_id)
            OR (v_item_id IS NULL AND v_med_id IS NOT NULL AND di.medicamento_id = v_med_id)
          )
        FOR UPDATE OF di;

        IF FOUND THEN
          IF v_cant_entregada < 0 OR v_cant_entregada > v_item_row.cantidad_solicitada THEN
            RAISE EXCEPTION 'La cantidad a despachar de "%" (%) debe estar entre 0 y %.',
              v_item_row.nombre_comercial, v_cant_entregada, v_item_row.cantidad_solicitada;
          END IF;

          UPDATE public.dispensacion_items
             SET cantidad_entregada = v_cant_entregada,
                 observacion_item = COALESCE(v_obs_item, observacion_item)
           WHERE id = v_item_row.id;
        END IF;
      END LOOP;
    END IF;

    v_receptor_id := COALESCE(p_receptor_id, v_ficha.receptor_id);
    v_recibido_por := COALESCE(NULLIF(btrim(COALESCE(p_recibido_por, '')), ''), v_ficha.recibido_por);

    IF v_receptor_id IS NOT NULL THEN
      SELECT * INTO v_receptor
      FROM public.profiles
      WHERE id = v_receptor_id;
      IF FOUND THEN
        v_recibido_por := v_receptor.nombre;
      END IF;
    END IF;

    IF v_recibido_por IS NULL OR char_length(btrim(v_recibido_por)) < 3 THEN
      RAISE EXCEPTION 'Indica el personal receptor que recibe los medicamentos e insumos.';
    END IF;

    FOR v_item_row IN
      SELECT
        di.*,
        m.nombre_comercial,
        m.precio_kairos
      FROM public.dispensacion_items di
      JOIN public.medicamentos m ON m.id = di.medicamento_id
      WHERE di.dispensacion_id = p_ficha_id
      ORDER BY di.id ASC
      FOR UPDATE OF di
    LOOP
      v_total_solicitado := v_total_solicitado + v_item_row.cantidad_solicitada;
      v_total_entregado := v_total_entregado + v_item_row.cantidad_entregada;

      IF v_item_row.cantidad_entregada < v_item_row.cantidad_solicitada
         AND NULLIF(btrim(COALESCE(v_item_row.observacion_item, '')), '') IS NULL
         AND v_notas IS NULL
         AND NULLIF(btrim(COALESCE(v_ficha.notas_farmacia, '')), '') IS NULL THEN
        RAISE EXCEPTION 'El ítem "%" tiene entrega parcial (% de % solicitados). Debe contar con observación justificativa.',
          v_item_row.nombre_comercial, v_item_row.cantidad_entregada, v_item_row.cantidad_solicitada;
      END IF;

      IF v_item_row.cantidad_entregada > 0 THEN
        v_restante := v_item_row.cantidad_entregada;
        v_costo_acumulado := 0;

        FOR v_stock_lote IN
          SELECT
            s.id AS stock_id,
            s.lote_id,
            s.cantidad AS cantidad_actual,
            l.numero_lote,
            l.fecha_vencimiento,
            COALESCE(l.precio_compra, 0) AS costo_lote,
            COALESCE(l.precio_venta, v_item_row.precio_unitario_aplicado, v_item_row.precio_kairos, 0) AS precio_lote
          FROM public.inventario_stock s
          JOIN public.lotes l ON l.id = s.lote_id
          WHERE l.medicamento_id = v_item_row.medicamento_id
            AND s.area_codigo = 'FARMACIA'
            AND s.cantidad > 0
            AND l.activo = true
            AND l.fecha_vencimiento >= CURRENT_DATE
          ORDER BY l.fecha_vencimiento ASC, l.created_at ASC, l.id ASC
          FOR UPDATE OF s
        LOOP
          EXIT WHEN v_restante <= 0;

          v_tomar := LEAST(v_restante, v_stock_lote.cantidad_actual);

          UPDATE public.inventario_stock
             SET cantidad = cantidad - v_tomar,
                 updated_at = now()
           WHERE id = v_stock_lote.stock_id;

          INSERT INTO public.dispensacion_item_lotes(
            dispensacion_id,
            dispensacion_item_id,
            medicamento_id,
            lote_id,
            cantidad,
            cantidad_reingresada,
            costo_compra_lote,
            precio_venta_lote
          ) VALUES (
            p_ficha_id,
            v_item_row.id,
            v_item_row.medicamento_id,
            v_stock_lote.lote_id,
            v_tomar,
            0,
            v_stock_lote.costo_lote,
            v_stock_lote.precio_lote
          );

          v_costo_acumulado := v_costo_acumulado + (v_tomar * v_stock_lote.costo_lote);
          v_restante := v_restante - v_tomar;
          v_lotes_afectados := v_lotes_afectados + 1;

          INSERT INTO public.auditoria_trazabilidad(
            tipo_evento,
            entidad_referencia_id,
            tabla_referencia,
            usuario_id,
            area_origen,
            area_destino,
            medicamento_id,
            lote_id,
            cantidad,
            descripcion,
            detalles_extra
          ) VALUES (
            'CONSUMO_FICHA_AREA',
            p_ficha_id,
            'dispensaciones',
            v_usuario,
            'FARMACIA',
            v_ficha.area_origen,
            v_item_row.medicamento_id,
            v_stock_lote.lote_id,
            v_tomar,
            'Despacho FEFO de ' || v_tomar || ' und. de ' || v_item_row.nombre_comercial || ' (Lote ' || v_stock_lote.numero_lote || ') en ficha ' || v_ficha.numero_ficha || ' hacia ' || v_ficha.area_origen,
            jsonb_build_object(
              'ficha_id', p_ficha_id,
              'numero_ficha', v_ficha.numero_ficha,
              'dispensacion_item_id', v_item_row.id,
              'tipo_ficha', v_ficha.tipo_ficha,
              'paciente_nombre', v_ficha.paciente_nombre,
              'numero_lote', v_stock_lote.numero_lote,
              'fecha_vencimiento', v_stock_lote.fecha_vencimiento,
              'costo_compra_lote', v_stock_lote.costo_lote,
              'precio_venta_lote', v_stock_lote.precio_lote,
              'precio_unitario_aplicado', v_item_row.precio_unitario_aplicado,
              'recibido_por', v_recibido_por
            )
          );
        END LOOP;

        IF v_restante > 0 THEN
          RAISE EXCEPTION 'Stock vigente insuficiente en Farmacia para "%" al momento de confirmar la entrega (faltan % unidades). Ajusta la cantidad despachada.',
            v_item_row.nombre_comercial, v_restante;
        END IF;

        UPDATE public.dispensacion_items
           SET costo_unitario_aplicado = round(v_costo_acumulado / v_item_row.cantidad_entregada, 2)
         WHERE id = v_item_row.id;
      END IF;
    END LOOP;

    IF v_total_entregado <= 0 THEN
      RAISE EXCEPTION 'No se puede confirmar la entrega con 0 unidades despachadas en total.';
    END IF;

    UPDATE public.dispensaciones
       SET estado = 'ENTREGADO',
           preparado_por = COALESCE(preparado_por, CASE WHEN v_rol IN ('FARMACIA', 'ADMINISTRADOR') THEN v_usuario ELSE NULL END),
           fecha_preparacion = COALESCE(fecha_preparacion, now()),
           fecha_listo_recojo = COALESCE(fecha_listo_recojo, now()),
           entregado_por = CASE
             WHEN v_rol IN ('FARMACIA', 'ADMINISTRADOR') THEN v_usuario
             ELSE COALESCE(entregado_por, preparado_por, v_usuario)
           END,
           receptor_id = v_receptor_id,
           recibido_por = v_recibido_por,
           observacion_entrega = COALESCE(v_notas, observacion_entrega),
           fecha_entrega = now(),
           operacion_atencion_id = p_operacion_id,
           updated_at = now()
     WHERE id = p_ficha_id;

    INSERT INTO public.auditoria_trazabilidad(
      tipo_evento,
      entidad_referencia_id,
      tabla_referencia,
      usuario_id,
      area_origen,
      area_destino,
      cantidad,
      estado_anterior,
      estado_nuevo,
      descripcion,
      detalles_extra
    ) VALUES (
      'FICHA_ENTREGADA',
      p_ficha_id,
      'dispensaciones',
      v_usuario,
      'FARMACIA',
      v_ficha.area_origen,
      v_total_entregado,
      jsonb_build_object('estado', v_estado_anterior),
      jsonb_build_object(
        'estado', 'ENTREGADO',
        'total_solicitado', v_total_solicitado,
        'total_entregado', v_total_entregado,
        'lotes_afectados', v_lotes_afectados,
        'recibido_por', v_recibido_por,
        'observacion_entrega', v_notas
      ),
      'Entrega confirmada de ficha ' || v_ficha.numero_ficha || ' a ' || v_recibido_por || ' (' || v_total_entregado || ' und. descontadas por FEFO en ' || v_lotes_afectados || ' lote(s))',
      jsonb_build_object(
        'ficha_id', p_ficha_id,
        'numero_ficha', v_ficha.numero_ficha,
        'operacion_id', p_operacion_id,
        'recibido_por', v_recibido_por,
        'receptor_id', v_receptor_id,
        'total_solicitado', v_total_solicitado,
        'total_entregado', v_total_entregado,
        'lotes_afectados', v_lotes_afectados
      )
    );

    RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
  END IF;

  IF v_accion = 'ANULAR_FICHA' THEN
    IF v_motivo IS NULL OR char_length(v_motivo) < 5 OR char_length(v_motivo) > 500 THEN
      RAISE EXCEPTION 'Ingresa el motivo obligatorio de anulación (5 a 500 caracteres).';
    END IF;

    IF v_ficha.estado = 'CANCELADO' THEN
      RAISE EXCEPTION 'Esta ficha ya se encuentra anulada.';
    END IF;

    IF v_ficha.estado = 'SOLICITADO' THEN
      IF v_rol NOT IN ('FARMACIA', 'ADMINISTRADOR')
         AND NOT (v_rol = 'ENFERMERIA' AND (public.sitra_usuario_tiene_area(v_ficha.area_origen) OR v_ficha.solicitado_por = v_usuario)) THEN
        RAISE EXCEPTION 'No tienes permiso para anular esta ficha del área %.', v_ficha.area_origen USING ERRCODE = '42501';
      END IF;
    ELSIF v_ficha.estado IN ('EN_PREPARACION', 'LISTO_PARA_RECOJO') THEN
      IF v_rol NOT IN ('FARMACIA', 'ADMINISTRADOR') THEN
        RAISE EXCEPTION 'La ficha ya está siendo preparada por Farmacia (%). Solo Farmacia o Administración pueden anularla en este estado.', v_ficha.estado USING ERRCODE = '42501';
      END IF;
    ELSIF v_ficha.estado = 'ENTREGADO' THEN
      IF v_rol NOT IN ('FARMACIA', 'ADMINISTRADOR') THEN
        RAISE EXCEPTION 'Solo Farmacia o Administración pueden anular con contra-asiento una ficha ya entregada.' USING ERRCODE = '42501';
      END IF;

      FOR v_lote_desp IN
        SELECT
          dil.id,
          dil.medicamento_id,
          dil.lote_id,
          dil.cantidad,
          dil.cantidad_reingresada,
          l.numero_lote,
          m.nombre_comercial
        FROM public.dispensacion_item_lotes dil
        JOIN public.lotes l ON l.id = dil.lote_id
        JOIN public.medicamentos m ON m.id = dil.medicamento_id
        WHERE dil.dispensacion_id = p_ficha_id
          AND dil.cantidad > dil.cantidad_reingresada
        ORDER BY dil.id ASC
        FOR UPDATE OF dil
      LOOP
        v_devolver := v_lote_desp.cantidad - v_lote_desp.cantidad_reingresada;

        INSERT INTO public.inventario_stock(
          lote_id,
          area_codigo,
          cantidad,
          updated_at
        ) VALUES (
          v_lote_desp.lote_id,
          'FARMACIA',
          v_devolver,
          now()
        )
        ON CONFLICT (lote_id, area_codigo)
        DO UPDATE SET
          cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad,
          updated_at = now();

        UPDATE public.dispensacion_item_lotes
           SET cantidad_reingresada = cantidad,
               reingresado_at = now()
         WHERE id = v_lote_desp.id;

        v_unidades_reingresadas := v_unidades_reingresadas + v_devolver;
        v_lotes_afectados := v_lotes_afectados + 1;

        INSERT INTO public.auditoria_trazabilidad(
          tipo_evento,
          entidad_referencia_id,
          tabla_referencia,
          usuario_id,
          area_origen,
          area_destino,
          medicamento_id,
          lote_id,
          cantidad,
          descripcion,
          detalles_extra
        ) VALUES (
          'REINGRESO_ANULACION_FICHA',
          p_ficha_id,
          'dispensaciones',
          v_usuario,
          v_ficha.area_origen,
          'FARMACIA',
          v_lote_desp.medicamento_id,
          v_lote_desp.lote_id,
          v_devolver,
          'Contra-asiento de reingreso a Farmacia de ' || v_devolver || ' und. de ' || v_lote_desp.nombre_comercial || ' (Lote ' || v_lote_desp.numero_lote || ') por anulación de ficha ' || v_ficha.numero_ficha,
          jsonb_build_object(
            'ficha_id', p_ficha_id,
            'numero_ficha', v_ficha.numero_ficha,
            'numero_lote', v_lote_desp.numero_lote,
            'motivo_anulacion', v_motivo,
            'operacion_id', p_operacion_id
          )
        );
      END LOOP;
    END IF;

    UPDATE public.dispensaciones
       SET estado = 'CANCELADO',
           anulado_por = v_usuario,
           motivo_anulacion = v_motivo,
           fecha_anulacion = now(),
           operacion_atencion_id = p_operacion_id,
           updated_at = now()
     WHERE id = p_ficha_id;

    INSERT INTO public.auditoria_trazabilidad(
      tipo_evento,
      entidad_referencia_id,
      tabla_referencia,
      usuario_id,
      area_origen,
      area_destino,
      cantidad,
      estado_anterior,
      estado_nuevo,
      descripcion,
      detalles_extra
    ) VALUES (
      CASE WHEN v_estado_anterior = 'ENTREGADO' THEN 'FICHA_ANULADA_CON_CONTRAASIENTO' ELSE 'FICHA_ANULADA' END,
      p_ficha_id,
      'dispensaciones',
      v_usuario,
      v_ficha.area_origen,
      'FARMACIA',
      CASE WHEN v_unidades_reingresadas > 0 THEN v_unidades_reingresadas ELSE NULL END,
      jsonb_build_object('estado', v_estado_anterior),
      jsonb_build_object(
        'estado', 'CANCELADO',
        'motivo_anulacion', v_motivo,
        'unidades_reingresadas', v_unidades_reingresadas,
        'lotes_reingresados', v_lotes_afectados
      ),
      CASE
        WHEN v_estado_anterior = 'ENTREGADO'
          THEN 'Anulación con contra-asiento de ficha ' || v_ficha.numero_ficha || ' (' || v_unidades_reingresadas || ' und. reingresadas a Farmacia). Motivo: ' || v_motivo
        ELSE 'Anulación de ficha ' || v_ficha.numero_ficha || ' desde estado ' || v_estado_anterior || '. Motivo: ' || v_motivo
      END,
      jsonb_build_object(
        'ficha_id', p_ficha_id,
        'numero_ficha', v_ficha.numero_ficha,
        'estado_previo', v_estado_anterior,
        'motivo_anulacion', v_motivo,
        'unidades_reingresadas', v_unidades_reingresadas,
        'lotes_reingresados', v_lotes_afectados,
        'operacion_id', p_operacion_id
      )
    );

    RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
  END IF;

  RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
END;
$$;

REVOKE ALL ON FUNCTION public.procesar_ficha_dispensacion_hu008_hu011(UUID, UUID, TEXT, JSONB, TEXT, TEXT, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.procesar_ficha_dispensacion_hu008_hu011(UUID, UUID, TEXT, JSONB, TEXT, TEXT, UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.consultar_kardex_medicamento_hu025(
  p_medicamento_id UUID,
  p_limite INTEGER DEFAULT 150
) RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 150), 1), 500);
  v_resultado JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el Kardex del producto.' USING ERRCODE = '42501';
  END IF;

  IF p_medicamento_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de medicamento inválido.';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'tipo_evento', a.tipo_evento,
        'naturaleza_movimiento', CASE
          WHEN a.tipo_evento IN ('INGRESO_ALMACEN', 'REGISTRO_MEDICAMENTO_LOTE', 'INGRESO_LOTE_EXISTENTE', 'REINGRESO_ANULACION_FICHA') THEN 'ENTRADA'
          WHEN a.tipo_evento IN ('CONSUMO_FICHA_AREA', 'DISPENSACION_AREA') THEN 'SALIDA'
          WHEN a.tipo_evento IN (
            'TRANSFERENCIA_FARMACIA',
            'TRANSFERENCIA_ALMACEN_FARMACIA',
            'ENVIO_ALMACEN_A_FARMACIA',
            'CONFIRMAR_RECEPCION_FARMACIA',
            'RECHAZAR_ENVIO_FARMACIA',
            'DESPACHO_PEDIDO_ABASTECIMIENTO',
            'CONFIRMAR_RECEPCION_PEDIDO_ABASTECIMIENTO',
            'DESPACHO_PEDIDO',
            'RECEPCION_PEDIDO'
          ) THEN 'TRANSFERENCIA'
          ELSE 'AJUSTE'
        END,
        'fecha_evento', a.fecha,
        'usuario_id', a.usuario_id,
        'usuario_nombre', COALESCE(u.nombre, 'Sistema'),
        'usuario_rol', u.rol,
        'area_origen', a.area_origen,
        'area_destino', a.area_destino,
        'lote_id', a.lote_id,
        'numero_lote', COALESCE(l.numero_lote, a.detalles_extra->>'numero_lote'),
        'fecha_vencimiento', l.fecha_vencimiento,
        'cantidad', a.cantidad,
        'entidad_referencia_id', a.entidad_referencia_id,
        'tabla_referencia', a.tabla_referencia,
        'numero_ficha', a.detalles_extra->>'numero_ficha',
        'descripcion', a.descripcion,
        'detalles_extra', a.detalles_extra
      )
      ORDER BY a.fecha DESC, a.id DESC
    ),
    '[]'::JSONB
  ) INTO v_resultado
  FROM (
    SELECT *
    FROM public.auditoria_trazabilidad a
    WHERE a.medicamento_id = p_medicamento_id
    ORDER BY a.fecha DESC, a.id DESC
    LIMIT v_limite
  ) a
  LEFT JOIN public.profiles u ON u.id = a.usuario_id
  LEFT JOIN public.lotes l ON l.id = a.lote_id;

  RETURN v_resultado;
END;
$$;

REVOKE ALL ON FUNCTION public.consultar_kardex_medicamento_hu025(UUID, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consultar_kardex_medicamento_hu025(UUID, INTEGER) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;


-- HU-003: receptor por identidad, rol activo y asignación real de área.
-- Incremental: no crea usuarios, no cambia contraseñas ni reescribe fichas históricas.
BEGIN;

CREATE OR REPLACE FUNCTION public.validar_receptor_ficha_hu003(p_receptor_id UUID, p_area TEXT)
RETURNS TEXT LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $receptor$
DECLARE
  v_rol TEXT;
  v_nombre TEXT;
BEGIN
  SELECT p.rol INTO v_rol FROM public.profiles p
  WHERE p.id = auth.uid() AND p.activo FOR SHARE;
  IF v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR', 'FARMACIA', 'ENFERMERIA') THEN
    RAISE EXCEPTION 'No tienes permisos para validar el receptor de esta ficha.' USING ERRCODE = '42501';
  END IF;
  IF v_rol = 'ENFERMERIA' AND NOT EXISTS (
    SELECT 1 FROM public.profile_areas pa JOIN public.areas a ON a.id = pa.area_id
    WHERE pa.profile_id = auth.uid() AND a.codigo = btrim(p_area) AND a.activo
  ) THEN
    RAISE EXCEPTION 'No tienes acceso al área de esta ficha.' USING ERRCODE = '42501';
  END IF;
  IF p_receptor_id IS NULL THEN
    RAISE EXCEPTION 'Selecciona al personal receptor activo del área solicitante.' USING ERRCODE = '22023';
  END IF;
  SELECT p.nombre INTO v_nombre
  FROM public.profiles p
  JOIN public.profile_areas pa ON pa.profile_id = p.id
  JOIN public.areas a ON a.id = pa.area_id
  WHERE p.id = p_receptor_id AND p.activo AND p.rol = 'ENFERMERIA'
    AND a.activo AND a.codigo = btrim(p_area)
  FOR SHARE OF p, pa, a;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El receptor debe ser personal de Enfermería/Técnico activo y asignado al área solicitante.' USING ERRCODE = '22023';
  END IF;
  RETURN v_nombre;
END;
$receptor$;
REVOKE ALL ON FUNCTION public.validar_receptor_ficha_hu003(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validar_receptor_ficha_hu003(UUID, TEXT) TO authenticated;

DO $patch_registro$
DECLARE
  v_oid REGPROCEDURE := to_regprocedure('public.registrar_ficha_hu003(uuid,uuid,jsonb)');
  v_def TEXT;
  v_old_simple TEXT;
  v_old TEXT := $registro_old$  -- Validación de Doctor a cargo
  IF NULLIF(btrim(COALESCE(p_datos->>'doctor_id', '')), '') IS NOT NULL THEN
    v_doctor_id := (p_datos->>'doctor_id')::UUID;
    SELECT * INTO v_doctor FROM public.doctores WHERE id = v_doctor_id AND activo;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'El médico seleccionado no está activo en el catálogo.';
    END IF;
    v_doctor_nombre := v_doctor.nombre;
  ELSE
    v_doctor_nombre := regexp_replace(btrim(COALESCE(p_datos->>'doctor_nombre', '')), '\s+', ' ', 'g');
    IF length(v_doctor_nombre) < 3 OR length(v_doctor_nombre) > 120 THEN
      RAISE EXCEPTION 'Indica el médico a cargo (3 a 120 caracteres).';
    END IF;
  END IF;

  -- Validación de personal receptor del área
  IF NULLIF(btrim(COALESCE(p_datos->>'receptor_id', '')), '') IS NOT NULL THEN
    v_receptor_id := (p_datos->>'receptor_id')::UUID;
    SELECT * INTO v_receptor FROM public.profiles WHERE id = v_receptor_id AND activo;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'El personal receptor seleccionado no está activo.';
    END IF;
    v_recibido_por := v_receptor.nombre;
  ELSE
    v_recibido_por := regexp_replace(btrim(COALESCE(p_datos->>'recibido_por', '')), '\s+', ' ', 'g');
    IF length(v_recibido_por) < 3 OR length(v_recibido_por) > 120 THEN
      RAISE EXCEPTION 'Selecciona o indica el personal receptor del área.';
    END IF;
  END IF;

$registro_old$;
  v_new TEXT := $registro_new$  -- HU-003: médico obligatorio del catálogo activo; nunca nombre libre.
  IF NULLIF(btrim(COALESCE(p_datos->>'doctor_id', '')), '') IS NULL THEN
    RAISE EXCEPTION 'Selecciona un médico activo del catálogo.' USING ERRCODE = '22023';
  END IF;
  v_doctor_id := (p_datos->>'doctor_id')::UUID;
  SELECT * INTO v_doctor FROM public.doctores WHERE id = v_doctor_id AND activo FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El médico seleccionado no está activo en el catálogo.' USING ERRCODE = '22023';
  END IF;
  v_doctor_nombre := v_doctor.nombre;

  v_receptor_id := NULLIF(btrim(COALESCE(p_datos->>'receptor_id', '')), '')::UUID;
  v_recibido_por := public.validar_receptor_ficha_hu003(v_receptor_id, v_area.codigo);

$registro_new$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'Falta instalar la función de registro HU-003 antes de esta migración.';
  END IF;
  v_def := replace(pg_get_functiondef(v_oid), chr(13), '');
  v_old_simple := regexp_replace(v_old, '^[[:blank:]]*--[^\n]*\n', '', 'gn');
  IF position(v_old IN v_def) > 0 THEN
    EXECUTE replace(v_def, v_old, v_new);
  ELSIF position(v_old_simple IN v_def) > 0 THEN
    EXECUTE replace(v_def, v_old_simple, v_new);
  ELSIF position(v_new IN v_def) = 0 THEN
    RAISE EXCEPTION 'La función registro tiene una versión no reconocida; revisar el parche sin reemplazar cambios ajenos.';
  END IF;
END;
$patch_registro$;

DO $patch_entrega$
DECLARE
  v_oid REGPROCEDURE := to_regprocedure('public.procesar_ficha_dispensacion_hu008_hu011(uuid,uuid,text,jsonb,text,text,uuid,text)');
  v_def TEXT;
  v_old_simple TEXT;
  v_old TEXT := $entrega_old$    -- Validar receptor que recibe la ficha
    v_receptor_id := COALESCE(p_receptor_id, v_ficha.receptor_id);
    v_recibido_por := COALESCE(NULLIF(btrim(COALESCE(p_recibido_por, '')), ''), v_ficha.recibido_por);

    IF v_receptor_id IS NOT NULL THEN
      SELECT * INTO v_receptor
      FROM public.profiles
      WHERE id = v_receptor_id;
      IF FOUND THEN
        v_recibido_por := v_receptor.nombre;
      END IF;
    END IF;

    IF v_recibido_por IS NULL OR char_length(btrim(v_recibido_por)) < 3 THEN
      RAISE EXCEPTION 'Indica el personal receptor que recibe los medicamentos e insumos.';
    END IF;

$entrega_old$;
  v_new TEXT := $entrega_new$    -- Revalidar identidad, rol y asignación vigente también al entregar.
    v_receptor_id := COALESCE(p_receptor_id, v_ficha.receptor_id);
    v_recibido_por := public.validar_receptor_ficha_hu003(v_receptor_id, v_ficha.area_origen);

$entrega_new$;
BEGIN
  IF v_oid IS NULL THEN
    RETURN; -- Sprint 7 aún no instalado: reaplicar esta migración después de instalarlo.
  END IF;
  v_def := replace(pg_get_functiondef(v_oid), chr(13), '');
  v_old_simple := regexp_replace(v_old, '^[[:blank:]]*--[^\n]*\n', '', 'gn');
  IF position(v_old IN v_def) > 0 THEN
    EXECUTE replace(v_def, v_old, v_new);
  ELSIF position(v_old_simple IN v_def) > 0 THEN
    EXECUTE replace(v_def, v_old_simple, v_new);
  ELSIF position(v_new IN v_def) = 0 THEN
    RAISE EXCEPTION 'La función entrega tiene una versión no reconocida; revisar el parche sin reemplazar cambios ajenos.';
  END IF;
END;
$patch_entrega$;

NOTIFY pgrst, 'reload schema';
COMMIT;


-- PROFESIONALES_ADMIN_2026_11_27
-- Catálogo administrativo. Conserva IDs y fichas históricas; no crea usuarios.
begin;
alter table public.colegios_profesionales add column if not exists sigla text;
update public.colegios_profesionales set sigla=codigo where sigla is null;
insert into public.colegios_profesionales(codigo,nombre,fuente_url,sigla) values
 ('COP_ODONTO','Colegio Odontológico del Perú','https://www.cop.org.pe/','COP'),
 ('COP_OBST','Colegio de Obstetras del Perú','https://colegiodeobstetras.pe/','COP')
on conflict(codigo) do nothing;

create or replace function public.normalizar_colegiatura(p_numero text)
returns text language sql immutable strict set search_path='' as $$
 select case when n ~ '^[0-9]+$' then coalesce(nullif(ltrim(n,'0'),''),'0') else n end
 from (select upper(regexp_replace(regexp_replace(btrim(p_numero),'^(CMP|CTMP|COP|CEP|CQFP)[[:space:]./-]*([0-9 ./-]+)$','\2','i'),'[^A-Za-z0-9]','','g')) n) x;
$$;
alter table public.doctores add column if not exists colegio_codigo text references public.colegios_profesionales(codigo);
alter table public.doctores add column if not exists numero_colegiatura text;
alter table public.doctores add column if not exists numero_normalizado text
 generated always as (public.normalizar_colegiatura(numero_colegiatura)) stored;
alter table public.doctores add column if not exists updated_at timestamptz not null default now();
create unique index if not exists profesionales_identidad_unica on public.doctores(colegio_codigo,numero_normalizado)
 where colegio_codigo is not null and numero_normalizado is not null;
create table if not exists public.doctor_areas (
 doctor_id uuid references public.doctores(id) on delete restrict,
 area_codigo text references public.areas(codigo) on delete restrict,
 primary key(doctor_id,area_codigo)
);
alter table public.doctor_areas enable row level security;
drop policy if exists doctor_areas_lectura on public.doctor_areas;
create policy doctor_areas_lectura on public.doctor_areas for select to authenticated
 using(public.sitra_rol_actual() is not null);
grant select on public.doctor_areas to authenticated;
revoke insert,update,delete on public.doctores,public.doctor_areas,public.colegios_profesionales from authenticated,anon;

create or replace function public.listar_profesionales_admin()
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if public.sitra_rol_actual() is distinct from 'ADMINISTRADOR' then
  raise exception 'Solo Administración puede gestionar profesionales' using errcode='42501';
 end if;
 return jsonb_build_object(
  'profesionales',coalesce((select jsonb_agg(to_jsonb(d)||jsonb_build_object('areas',
    coalesce((select jsonb_agg(area_codigo order by area_codigo) from public.doctor_areas where doctor_id=d.id),'[]'::jsonb)) order by lower(d.nombre),d.id)
    from public.doctores d),'[]'::jsonb),
  'colegios',coalesce((select jsonb_agg(to_jsonb(c) order by c.nombre) from public.colegios_profesionales c where c.activo),'[]'::jsonb),
  'areas',coalesce((select jsonb_agg(jsonb_build_object('codigo',a.codigo,'nombre',a.nombre,'activo',a.activo) order by a.nombre)
     from public.areas a),'[]'::jsonb));
end; $$;

create or replace function public.guardar_profesional_admin(p_id uuid,p_nombre text,p_colegio text,p_numero text,p_areas text[],p_version timestamptz default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare anterior jsonb; nuevo jsonb; d public.doctores; ids text[];
begin
 if public.sitra_rol_actual() is distinct from 'ADMINISTRADOR' then
  raise exception 'Solo Administración puede gestionar profesionales' using errcode='42501'; end if;
 if p_id is null or length(btrim(coalesce(p_nombre,''))) not between 3 and 160 then raise exception 'Ingresa el nombre completo (3 a 160 caracteres)'; end if;
 if not exists(select 1 from public.colegios_profesionales where codigo=p_colegio and activo) then raise exception 'Selecciona un colegio activo'; end if;
 if coalesce(p_numero,'') !~ '^[A-Za-z0-9 ./-]{1,40}$' or length(public.normalizar_colegiatura(p_numero)) not between 1 and 30 then raise exception 'Ingresa un número de colegiatura válido'; end if;
 select array_agg(distinct x) into ids from unnest(p_areas) x;
 if coalesce(cardinality(ids),0)=0 or exists(select 1 from unnest(ids) x where x is null or not exists(select 1 from public.areas a where a.codigo=x and a.activo)) then raise exception 'Selecciona una o varias áreas activas'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_id::text,0));
 select * into d from public.doctores where id=p_id for update;
 if found then
  -- Reintento idéntico de una creación cuya respuesta se perdió.
  if p_version is null and d.nombre=btrim(p_nombre) and d.colegio_codigo=p_colegio and d.numero_colegiatura=btrim(p_numero)
    and not exists((select unnest(ids) except select area_codigo from public.doctor_areas where doctor_id=p_id)
      union all (select area_codigo from public.doctor_areas where doctor_id=p_id except select unnest(ids))) then return p_id; end if;
  if p_version is null or d.updated_at<>p_version then raise exception 'El registro cambió. Actualiza la lista antes de editar'; end if;
  anterior:=to_jsonb(d)||jsonb_build_object('areas',(select jsonb_agg(area_codigo) from public.doctor_areas where doctor_id=p_id));
  update public.doctores set nombre=btrim(p_nombre),colegio_codigo=p_colegio,numero_colegiatura=btrim(p_numero),
   colegiatura=btrim(p_numero),updated_at=clock_timestamp() where id=p_id;
 else
  if p_version is not null then raise exception 'El profesional no existe'; end if;
  insert into public.doctores(id,nombre,colegio_codigo,numero_colegiatura,colegiatura)
   values(p_id,btrim(p_nombre),p_colegio,btrim(p_numero),btrim(p_numero));
 end if;
 delete from public.doctor_areas where doctor_id=p_id;
 insert into public.doctor_areas select p_id,unnest(ids);
 select to_jsonb(t)||jsonb_build_object('areas',to_jsonb(ids)) into nuevo from public.doctores t where id=p_id;
 insert into public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_anterior,estado_nuevo,descripcion)
 values(case when anterior is null then 'PROFESIONAL_CREAR' else 'PROFESIONAL_EDITAR' end,p_id,'doctores',auth.uid(),anterior,nuevo,'Catálogo administrativo de profesionales');
 return p_id;
exception when unique_violation then raise exception 'Ya existe un profesional con ese colegio y número de colegiatura' using errcode='23505';
end; $$;

create or replace function public.estado_profesional_admin(p_id uuid,p_activo boolean,p_version timestamptz)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare d public.doctores;
begin
 if public.sitra_rol_actual() is distinct from 'ADMINISTRADOR' then raise exception 'Solo Administración puede gestionar profesionales' using errcode='42501'; end if;
 select * into d from public.doctores where id=p_id for update;
 if not found or p_version is null or d.updated_at<>p_version then raise exception 'Actualiza la lista antes de cambiar el estado'; end if;
 if p_activo is null then raise exception 'Estado no válido'; end if;
 if p_activo and (d.colegio_codigo is null or d.numero_normalizado is null or not exists(select 1 from public.doctor_areas da join public.areas a on a.codigo=da.area_codigo where da.doctor_id=p_id and a.activo)) then raise exception 'Completa colegiatura y áreas antes de activar'; end if;
 if d.activo=p_activo then return; end if;
 update public.doctores set activo=p_activo,updated_at=clock_timestamp() where id=p_id;
 insert into public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_anterior,estado_nuevo,descripcion)
 values('PROFESIONAL_ESTADO',p_id,'doctores',auth.uid(),to_jsonb(d),jsonb_build_object('activo',p_activo),'Cambio de disponibilidad del profesional; historial conservado');
end; $$;

create or replace function public.agregar_colegio_admin(p_nombre text,p_sigla text)
returns text language plpgsql security definer set search_path=public,pg_temp as $$
declare clave text; nombre_limpio text:=regexp_replace(btrim(coalesce(p_nombre,'')),'\s+',' ','g');
begin
 if public.sitra_rol_actual() is distinct from 'ADMINISTRADOR' then raise exception 'Solo Administración puede gestionar colegios' using errcode='42501'; end if;
 if length(nombre_limpio) not between 5 and 160 or coalesce(p_sigla,'') !~ '^[A-Za-z0-9]{2,12}$' then raise exception 'Completa nombre oficial y sigla del colegio'; end if;
 perform pg_advisory_xact_lock(hashtextextended(lower(regexp_replace(translate(nombre_limpio,'ÁÉÍÓÚÜÑáéíóúüñ','AEIOUUNaeiouun'),'[^A-Za-z0-9]','','g')),0));
 select codigo into clave from public.colegios_profesionales where lower(regexp_replace(translate(nombre,'ÁÉÍÓÚÜÑáéíóúüñ','AEIOUUNaeiouun'),'[^A-Za-z0-9]','','g'))=lower(regexp_replace(translate(nombre_limpio,'ÁÉÍÓÚÜÑáéíóúüñ','AEIOUUNaeiouun'),'[^A-Za-z0-9]','','g'));
 if clave is not null and not exists(select 1 from public.colegios_profesionales where codigo=clave and activo) then raise exception 'Ese colegio ya existe y está inactivo'; end if;
 if clave is not null then return clave; end if;
 clave:='CP_'||gen_random_uuid()::text;
 insert into public.colegios_profesionales(codigo,nombre,sigla,fuente_url) values(clave,nombre_limpio,upper(p_sigla),'');
 insert into public.auditoria_trazabilidad(tipo_evento,tabla_referencia,usuario_id,estado_nuevo,descripcion)
 values('COLEGIO_CREAR','colegios_profesionales',auth.uid(),jsonb_build_object('codigo',clave,'nombre',nombre_limpio,'sigla',upper(p_sigla)),'Colegio registrado por Administración');
 return clave;
end; $$;

-- La restricción de área se aplica al guardar, aunque se altere el cliente.
create or replace function public.validar_profesional_area_ficha()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.doctor_id is null or not exists(select 1 from public.doctores d join public.doctor_areas da on da.doctor_id=d.id
    join public.areas a on a.codigo=da.area_codigo join public.colegios_profesionales c on c.codigo=d.colegio_codigo and c.activo where d.id=new.doctor_id and d.activo
    and d.colegio_codigo is not null and d.numero_normalizado is not null and a.activo and da.area_codigo=new.area_origen) then
  raise exception 'Selecciona un profesional activo registrado para el área solicitante'; end if;
 return new;
end; $$;
drop trigger if exists validar_profesional_area on public.dispensaciones;
create trigger validar_profesional_area before insert or update of doctor_id,area_origen on public.dispensaciones
 for each row execute function public.validar_profesional_area_ficha();

-- Extender contexto vigente sin reemplazar correcciones previas de receptor/stock.
do $patch$
declare def text; nuevo text;
begin
 def:=pg_get_functiondef('public.contexto_registro_ficha_hu003(text)'::regprocedure);
 if position('colegio_sigla' in def)>0 then return; end if;
 nuevo:=replace(def,'''especialidad'', d.especialidad',
   '''especialidad'', d.especialidad, ''colegio_codigo'', d.colegio_codigo, ''colegio_sigla'', (select c.sigla from public.colegios_profesionales c where c.codigo=d.colegio_codigo), ''areas'', coalesce((select jsonb_agg(da.area_codigo) from public.doctor_areas da where da.doctor_id=d.id),''[]''::jsonb)');
 if nuevo=def and position('colegio_sigla' in def)=0 then raise exception 'Versión de contexto no reconocida; revisar migración'; end if;
 execute nuevo;
end; $patch$;
revoke all on function public.listar_profesionales_admin(),public.guardar_profesional_admin(uuid,text,text,text,text[],timestamptz),public.estado_profesional_admin(uuid,boolean,timestamptz),public.agregar_colegio_admin(text,text) from public,anon;
grant execute on function public.listar_profesionales_admin(),public.guardar_profesional_admin(uuid,text,text,text,text[],timestamptz),public.estado_profesional_admin(uuid,boolean,timestamptz),public.agregar_colegio_admin(text,text) to authenticated;
notify pgrst,'reload schema';
commit;


-- Procedencias compartidas HU-003, 27/11/2026
begin;
create or replace function public.normalizar_procedencia(p_nombre text)
returns text language sql immutable strict set search_path='' as $$
 select lower(regexp_replace(translate(p_nombre,'ÁÉÍÓÚÜÑáéíóúüñ','AEIOUUNaeiouun'),'[^A-Za-z0-9]','','g'));
$$;
create table if not exists public.procedencias_paciente (
 codigo text primary key default ('PROC_'||gen_random_uuid()::text),
 nombre text not null check(length(nombre) between 2 and 120),
 normalizado text generated always as (public.normalizar_procedencia(nombre)) stored unique,
 activo boolean not null default true,
 creado_por uuid references public.profiles(id),
 creado_en timestamptz not null default now()
);
insert into public.procedencias_paciente(codigo,nombre) values
 ('EMERGENCIA','Emergencia'),('HOSPITALIZACION','Hospitalización') on conflict do nothing;
alter table public.procedencias_paciente enable row level security;
revoke all on public.procedencias_paciente from public,anon,authenticated;

create or replace function public.registrar_procedencia_ficha(p_nombre text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare limpio text:=regexp_replace(btrim(coalesce(p_nombre,'')),'\s+',' ','g'); r public.procedencias_paciente;
begin
 if coalesce(public.sitra_rol_actual(),'') not in ('ADMINISTRADOR','FARMACIA','ENFERMERIA') then
  raise exception 'No tienes permiso para registrar procedencias' using errcode='42501'; end if;
 if length(limpio) not between 2 and 120 or length(public.normalizar_procedencia(limpio))<2
   or public.normalizar_procedencia(limpio) in ('otro','otros') then raise exception 'Especifica el nombre de la procedencia (2 a 120 caracteres)'; end if;
 perform pg_advisory_xact_lock(hashtextextended(public.normalizar_procedencia(limpio),0));
 select * into r from public.procedencias_paciente where normalizado=public.normalizar_procedencia(limpio);
 if found then
  if not r.activo then raise exception 'Esa procedencia está desactivada. Consulta a Administración'; end if;
  return jsonb_build_object('codigo',r.codigo,'nombre',r.nombre);
 end if;
 insert into public.procedencias_paciente(nombre,creado_por) values(limpio,auth.uid()) returning * into r;
 insert into public.auditoria_trazabilidad(tipo_evento,tabla_referencia,usuario_id,estado_nuevo,descripcion)
 values('PROCEDENCIA_CREAR','procedencias_paciente',auth.uid(),jsonb_build_object('codigo',r.codigo,'nombre',r.nombre),'Procedencia compartida registrada');
 return jsonb_build_object('codigo',r.codigo,'nombre',r.nombre);
end; $$;
revoke all on function public.registrar_procedencia_ficha(text) from public,anon;
grant execute on function public.registrar_procedencia_ficha(text) to authenticated;

-- Conservar el contrato histórico EMERGENCIA/HOSPITALIZACION/OTRO + detalle.
-- Alta/reutilización y ficha quedan atómicas si se guarda directamente Otro.
create or replace function public.catalogar_procedencia_ficha()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare dato jsonb;
begin
 if new.tipo_ficha='GENERAL' and new.procedencia='OTRO' then
  dato:=public.registrar_procedencia_ficha(new.procedencia_detalle);
  if dato->>'codigo' in ('EMERGENCIA','HOSPITALIZACION') then
   new.procedencia:=dato->>'codigo'; new.procedencia_detalle:=null;
  else new.procedencia_detalle:=dato->>'nombre'; end if;
 end if;
 return new;
end; $$;
drop trigger if exists catalogar_procedencia on public.dispensaciones;
create trigger catalogar_procedencia before insert or update of procedencia,procedencia_detalle,tipo_ficha
 on public.dispensaciones for each row execute function public.catalogar_procedencia_ficha();

do $patch$
declare def text; nuevo text;
begin
 def:=pg_get_functiondef('public.contexto_registro_ficha_hu003(text)'::regprocedure);
 if position('procedencias_paciente' in def)>0 then return; end if;
 nuevo:=replace(def,'''doctores'', v_doctores,',
  '''doctores'', v_doctores, ''procedencias'', coalesce((select jsonb_agg(jsonb_build_object(''codigo'',p.codigo,''nombre'',p.nombre) order by p.nombre) from public.procedencias_paciente p where p.activo),''[]''::jsonb),');
 if nuevo=def then raise exception 'Versión de contexto no reconocida; revisar migración'; end if;
 execute nuevo;
end; $patch$;
notify pgrst,'reload schema';
commit;


-- Acciones de gestión y eliminación protegida, 27/11/2026
begin;
-- Conteo de uso real. Asignaciones de configuración y auditoría administrativa
-- se conservan como instantáneas; no constituyen uso clínico por sí solas.
create or replace function public.referencias_gestion_admin(p_entidad text,p_id uuid)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare tabla text; fila jsonb; fk record; valor text; n bigint; refs jsonb:='[]'; motivo text; audits bigint; desglose jsonb;
begin
 if public.sitra_rol_actual() is distinct from 'ADMINISTRADOR' then raise exception 'Solo Administración puede consultar relaciones' using errcode='42501'; end if;
 tabla:=case p_entidad when 'AREA' then 'areas' when 'FINANCIAMIENTO' then 'financiamientos' when 'PROFESIONAL' then 'doctores' when 'USUARIO' then 'profiles' end;
 if tabla is null then raise exception 'Tipo de registro inválido'; end if;
 execute format('select to_jsonb(t) from public.%I t where id=$1',tabla) into fila using p_id;
 if fila is null then raise exception 'El registro ya no existe'; end if;
 -- Una misma fila cuenta una sola vez aunque vincule varios roles (solicitante/receptor…).
 for fk in
  select c.conrelid::regclass as origen, string_agg(format('t.%I = %L::%s',a.attname,fila->>b.attname,format_type(a.atttypid,null)),' OR ') as condicion
  from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
  join pg_attribute b on b.attrelid=c.confrelid and b.attnum=c.confkey[1]
  join pg_class t on t.oid=c.conrelid join pg_namespace ns on ns.oid=t.relnamespace
  where c.contype='f' and c.confrelid=('public.'||tabla)::regclass and ns.nspname='public'
   and array_length(c.conkey,1)=1
   and not (tabla='doctores' and c.conrelid='public.doctor_areas'::regclass)
   and not (tabla='financiamientos' and c.conrelid='public.financiamiento_medicamentos'::regclass)
   and not (tabla='profiles' and c.conrelid='public.profile_areas'::regclass)
  group by c.conrelid
 loop
  execute format('select count(*) from %s t where %s',fk.origen,fk.condicion) into n;
  if n>0 then
   execute format('select coalesce(jsonb_agg(to_jsonb(g)),''[]''::jsonb) from (
     select a.nombre as area,count(distinct t.ctid) as cantidad from %s t
     cross join lateral (select distinct x.valor from (values
       (to_jsonb(t)->>''area_origen''),(to_jsonb(t)->>''area_destino''),
       (to_jsonb(t)->>''area_codigo''),(to_jsonb(t)->>''area_id'')) x(valor) where x.valor is not null) x
     join public.areas a on a.codigo=x.valor or a.id::text=x.valor
     where %s group by a.id,a.nombre order by a.nombre) g',fk.origen,fk.condicion) into desglose;
   refs:=refs||jsonb_build_array(jsonb_build_object('tabla',fk.origen::text,'cantidad',n,'areas',desglose));
  end if;
 end loop;
 if p_entidad='AREA' then
  if fila->>'codigo' in ('FARMACIA','ALMACEN') then motivo:='Área esencial para el abastecimiento'; end if;
  select count(*) into n from public.dispensaciones where area_origen=fila->>'codigo';
  if n>0 then refs:=refs||jsonb_build_array(jsonb_build_object('tabla','fichas del área','cantidad',n)); end if;
  select count(*) into n from public.kits where area_destino=fila->>'codigo';
  if n>0 then refs:=refs||jsonb_build_array(jsonb_build_object('tabla','kits del área','cantidad',n)); end if;
  select count(*) into n from public.profiles p where exists(select 1 from unnest(p.areas_asignadas) x where lower(btrim(x)) in(lower(fila->>'codigo'),lower(fila->>'codigo_interno'),lower(fila->>'nombre')));
  -- profile_areas ya está contado; este agregado refleja asignaciones históricas sin fila puente.
  if n>0 and not exists(select 1 from jsonb_array_elements(refs) x where x->>'tabla'='profile_areas') then refs:=refs||jsonb_build_array(jsonb_build_object('tabla','usuarios asignados','cantidad',n)); end if;
 end if;
 if p_entidad='AREA' then
  select coalesce(jsonb_agg(case when x ? 'areas' then x else x||jsonb_build_object('areas',jsonb_build_array(jsonb_build_object('area',fila->>'nombre','cantidad',x->'cantidad'))) end),'[]'::jsonb) into refs from jsonb_array_elements(refs) x;
 end if;
 select count(*) into audits from public.auditoria_trazabilidad where entidad_referencia_id=p_id and tabla_referencia=tabla and (tipo_evento like 'CATALOGO_%' or tipo_evento like 'PROFESIONAL_%' or tipo_evento like 'USUARIO_%' or tipo_evento like 'GESTION_%');
 select count(*) into n from public.auditoria_trazabilidad where entidad_referencia_id=p_id and tabla_referencia=tabla
  and tipo_evento not like 'CATALOGO_%' and tipo_evento not like 'PROFESIONAL_%' and tipo_evento not like 'USUARIO_%' and tipo_evento not like 'GESTION_%';
 if n>0 then refs:=refs||jsonb_build_array(jsonb_build_object('tabla','auditoría operativa','cantidad',n)); end if;
 if p_entidad='USUARIO' then
  if p_id=auth.uid() then motivo:='No puedes eliminar tu propia cuenta'; end if;
  if exists(select 1 from auth.users where id=p_id and last_sign_in_at is not null) then motivo:='La cuenta ya inició sesión; corresponde deshabilitarla'; end if;
  if fila->>'rol'='ADMINISTRADOR' and (fila->>'activo')::boolean and (select count(*) from public.profiles where rol='ADMINISTRADOR' and activo)<2 then motivo:='Debe conservarse al menos un administrador activo'; end if;
  select count(*) into n from storage.objects where owner_id=p_id::text;
  if n>0 then refs:=refs||jsonb_build_array(jsonb_build_object('tabla','archivos del usuario','cantidad',n)); end if;
 end if;
 if jsonb_array_length(refs)>0 and motivo is null then motivo:='Tiene registros relacionados. Desactívalo para conservar el historial'; end if;
 return jsonb_build_object('puede_eliminar',motivo is null,'motivo',motivo,'relaciones',refs,'auditoria_conservada',coalesce(audits,0),'version',fila->>'updated_at');
end; $$;

create or replace function public.relaciones_gestion_admin()
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare r record; resultado jsonb:='{}';
begin
 if public.sitra_rol_actual() is distinct from 'ADMINISTRADOR' then raise exception 'Solo Administración puede consultar relaciones' using errcode='42501'; end if;
 for r in select 'AREA' entidad,id from public.areas union all select 'FINANCIAMIENTO',id from public.financiamientos union all select 'PROFESIONAL',id from public.doctores union all select 'USUARIO',id from public.profiles
 loop resultado:=resultado||jsonb_build_object(r.entidad||':'||r.id,public.referencias_gestion_admin(r.entidad,r.id)); end loop;
 return resultado;
end; $$;

create or replace function public.eliminar_registro_gestion_admin(p_entidad text,p_id uuid,p_version text)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare tabla text; antes jsonb; estado jsonb; actor jsonb; nombre_actor text;
 nombre_registro text; tipo text; areas jsonb:='[]'; configuracion jsonb:='[]';
 resumen text; detalle jsonb; total_operativo bigint;
begin
 if public.sitra_rol_actual() is distinct from 'ADMINISTRADOR' then raise exception 'Solo Administración puede eliminar registros' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(12012,1);
 tabla:=case p_entidad when 'AREA' then 'areas' when 'FINANCIAMIENTO' then 'financiamientos' when 'PROFESIONAL' then 'doctores' when 'USUARIO' then 'profiles' end;
 if tabla is null then raise exception 'Tipo de registro inválido'; end if;
 if p_entidad='AREA' then lock table public.kits,public.dispensaciones in share mode; end if;
 if p_entidad='USUARIO' then perform 1 from auth.users where id=p_id for update; end if;
 execute format('select to_jsonb(t) from public.%I t where id=$1 for update',tabla) into antes using p_id;
 if antes is null then raise exception 'El registro ya no existe. Actualiza la lista'; end if;
 if (antes->>'updated_at')::timestamptz is distinct from p_version::timestamptz then raise exception 'El registro cambió. Actualiza y revisa los datos antes de eliminar'; end if;
 estado:=public.referencias_gestion_admin(p_entidad,p_id);
 if not (estado->>'puede_eliminar')::boolean then raise exception '%',estado->>'motivo'; end if;
 -- Auditar antes de borrar: se conserva identidad, instantánea y actor.
 select to_jsonb(p) into actor from public.profiles p where id=auth.uid();
 nombre_actor:=coalesce(nullif(btrim(actor->>'nombre'),''),nullif(btrim(concat_ws(' ',actor->>'nombres',actor->>'apellidos')),''),actor->>'email','Administrador');
 nombre_registro:=coalesce(nullif(btrim(antes->>'nombre'),''),nullif(btrim(concat_ws(' ',antes->>'nombres',antes->>'apellidos')),''),antes->>'email',p_id::text);
 tipo:=case p_entidad when 'USUARIO' then 'al usuario' when 'PROFESIONAL' then 'al profesional' when 'AREA' then 'el área' else case when antes->>'tipo'='SEGURO' then 'el seguro' else 'el convenio' end end;
 if p_entidad='PROFESIONAL' then
  select coalesce(jsonb_agg(jsonb_build_object('codigo',a.codigo,'nombre',a.nombre,'cantidad',1) order by a.nombre),'[]'::jsonb) into areas from public.doctor_areas da join public.areas a on a.codigo=da.area_codigo where da.doctor_id=p_id;
 elsif p_entidad='USUARIO' then
  select coalesce(jsonb_agg(jsonb_build_object('codigo',a.codigo,'nombre',a.nombre,'cantidad',1) order by a.nombre),'[]'::jsonb) into areas from public.areas a where exists(select 1 from public.profile_areas pa where pa.area_id=a.id and pa.profile_id=p_id)
   or exists(select 1 from jsonb_array_elements_text(case when jsonb_typeof(antes->'areas_asignadas')='array' then antes->'areas_asignadas' else '[]'::jsonb end) x where lower(btrim(x)) in(lower(a.codigo),lower(a.codigo_interno),lower(a.nombre)));
 elsif p_entidad='AREA' then
  areas:=jsonb_build_array(jsonb_build_object('codigo',antes->>'codigo','nombre',nombre_registro,'cantidad',0));
 elsif p_entidad='FINANCIAMIENTO' then
  configuracion:=jsonb_build_array(jsonb_build_object('tipo','Medicamentos de cobertura','cantidad',(select count(*) from public.financiamiento_medicamentos where financiamiento_id=p_id)));
 end if;
 if p_entidad in ('PROFESIONAL','USUARIO') then configuracion:=configuracion||jsonb_build_array(jsonb_build_object('tipo','Asignaciones de áreas','cantidad',jsonb_array_length(areas))); end if;
 select coalesce(sum((r->>'cantidad')::bigint),0) into total_operativo from jsonb_array_elements(estado->'relaciones') r;
 detalle:=jsonb_build_object(
  'accion','ELIMINAR','entidad',p_entidad,
  'administrador',jsonb_build_object('id',auth.uid(),'nombre',nombre_actor,'usuario',actor->>'usuario','correo',actor->>'email'),
  'registro',jsonb_build_object('id',p_id,'nombre',nombre_registro,'codigo',coalesce(antes->>'codigo_interno',antes->>'codigo'),'colegiatura',antes->>'numero_colegiatura'),
  'total_registros_operativos',total_operativo,'registros_por_tipo_y_area',estado->'relaciones',
  'areas_asignadas',areas,'configuracion_relacionada',configuracion,
  'auditoria_previa_conservada',estado->'auditoria_conservada');
 resumen:=format('%s eliminó %s «%s» (ID: %s). Registros operativos relacionados: %s. Áreas: %s. Configuración: %s. Auditoría previa conservada: %s registros.',
  nombre_actor,tipo,nombre_registro,p_id,total_operativo,
  coalesce((select string_agg(a->>'nombre',', ' order by a->>'nombre') from jsonb_array_elements(areas) a),'sin áreas asignadas'),
  coalesce((select string_agg((c->>'tipo')||': '||(c->>'cantidad'),'; ') from jsonb_array_elements(configuracion) c),'0 registros de configuración'),estado->>'auditoria_conservada');
 insert into public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_anterior,estado_nuevo,descripcion,detalles_extra)
 values('GESTION_ELIMINAR',p_id,tabla,auth.uid(),antes,estado,resumen,detalle);
 if p_entidad='USUARIO' then
  delete from auth.users where id=p_id;
  if exists(select 1 from public.profiles where id=p_id) then raise exception 'No se confirmó la eliminación de la cuenta y su perfil'; end if;
 elsif p_entidad='PROFESIONAL' then
  delete from public.doctor_areas where doctor_id=p_id;
  delete from public.doctores where id=p_id;
 elsif p_entidad='AREA' or p_entidad='FINANCIAMIENTO' then
  perform public.administrar_catalogo_hu012(p_entidad,'ELIMINAR',p_id);
 end if;
end; $$;
-- La vía previa de catálogo también debe respetar el mismo bloqueo de historial.
create or replace function public.proteger_borrado_gestion()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare e text; estado jsonb;
begin
 e:=case tg_table_name when 'areas' then 'AREA' when 'financiamientos' then 'FINANCIAMIENTO' when 'doctores' then 'PROFESIONAL' end;
 estado:=public.referencias_gestion_admin(e,old.id);
 if not (estado->>'puede_eliminar')::boolean then raise exception '%',estado->>'motivo'; end if;
 return old;
end; $$;
drop trigger if exists proteger_borrado_gestion on public.areas;
create trigger proteger_borrado_gestion before delete on public.areas for each row execute function public.proteger_borrado_gestion();
drop trigger if exists proteger_borrado_gestion on public.financiamientos;
create trigger proteger_borrado_gestion before delete on public.financiamientos for each row execute function public.proteger_borrado_gestion();
drop trigger if exists proteger_borrado_gestion on public.doctores;
create trigger proteger_borrado_gestion before delete on public.doctores for each row execute function public.proteger_borrado_gestion();
revoke all on function public.referencias_gestion_admin(text,uuid),public.relaciones_gestion_admin(),public.eliminar_registro_gestion_admin(text,uuid,text),public.proteger_borrado_gestion() from public,anon;
revoke all on function public.proteger_borrado_gestion() from authenticated;
grant execute on function public.referencias_gestion_admin(text,uuid),public.relaciones_gestion_admin(),public.eliminar_registro_gestion_admin(text,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;


-- Secciones manuales de componentes de kits, 29/11/2026.
-- Sección manual de cada componente; no reclasifica productos del catálogo.
-- Los componentes históricos empiezan en Medicamentos por acuerdo del usuario.
BEGIN;
ALTER TABLE public.kit_items
  ADD COLUMN IF NOT EXISTS seccion text NOT NULL DEFAULT 'MEDICAMENTO';
ALTER TABLE public.kit_items DROP CONSTRAINT IF EXISTS kit_items_seccion_check;
ALTER TABLE public.kit_items ADD CONSTRAINT kit_items_seccion_check
  CHECK (seccion IN ('MEDICAMENTO','DISPOSITIVO_MEDICO'));
COMMENT ON COLUMN public.kit_items.seccion IS
  'Sección elegida en este kit; independiente del tipo del catálogo maestro.';

CREATE OR REPLACE FUNCTION public.administrar_kit_hu018(p_accion text, p_id uuid DEFAULT NULL::uuid, p_datos jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid UUID:=auth.uid(); v_kit public.kits%ROWTYPE; v_area public.areas%ROWTYPE;
 v_origen public.kits%ROWTYPE; v_id UUID:=p_id; v_nombre TEXT; v_items JSONB; v_item JSONB;
 v_med UUID; v_cantidad INTEGER; v_ids UUID[]:='{}'; v_antes JSONB; v_despues JSONB; v_evento TEXT;
BEGIN
 -- Bloquea el perfil frente a una revocación concurrente y rechaza explícitamente NULL/inactivos.
 PERFORM 1 FROM public.profiles WHERE id=v_uid AND activo FOR SHARE;
 IF NOT FOUND OR public.sitra_rol_actual() IS NULL THEN
   RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501'; END IF;
 IF p_accion IS NULL OR p_accion NOT IN ('GUARDAR','ESTADO','ELIMINAR') OR p_datos IS NULL
 OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Operación de kit inválida.'; END IF;
 IF p_id IS NOT NULL THEN
   SELECT * INTO v_kit FROM public.kits WHERE id=p_id FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El kit ya no existe.'; END IF;
   IF NOT public.puede_gestionar_area_kits(v_kit.area_destino) THEN
     RAISE EXCEPTION 'No tienes permisos para gestionar kits de esta área.' USING ERRCODE='42501'; END IF;
   SELECT to_jsonb(v_kit)||jsonb_build_object('items',COALESCE(jsonb_agg(to_jsonb(ki)),'[]'))
   INTO v_antes FROM public.kit_items ki WHERE ki.kit_id=p_id;
 ELSIF p_accion<>'GUARDAR' THEN RAISE EXCEPTION 'Indica el kit.';
 END IF;
 IF p_accion='ELIMINAR' THEN
   IF EXISTS(SELECT 1 FROM public.dispensaciones WHERE kit_id=p_id) THEN
     RAISE EXCEPTION 'El kit tiene fichas y dispensaciones históricas asociadas. Inhabilítalo para conservarlo.'; END IF;
   DELETE FROM public.kit_items WHERE kit_id=p_id;
   DELETE FROM public.kits WHERE kits.id=p_id;
   v_evento:='KIT_ELIMINADO';
 ELSIF p_accion='ESTADO' THEN
   IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Estado inválido.'; END IF;
   SELECT * INTO STRICT v_area FROM public.areas WHERE codigo=v_kit.area_destino FOR SHARE;
   IF (p_datos->>'activo')::BOOLEAN AND NOT v_area.activo THEN RAISE EXCEPTION 'Habilita primero el área del kit.'; END IF;
   UPDATE public.kits SET activo=(p_datos->>'activo')::BOOLEAN,updated_at=now() WHERE kits.id=p_id;
   v_evento:='KIT_ESTADO';
 ELSE
   v_nombre:=regexp_replace(btrim(COALESCE(p_datos->>'nombre','')),'\s+',' ','g');
   IF length(v_nombre) NOT BETWEEN 3 AND 120 THEN RAISE EXCEPTION 'El nombre debe tener de 3 a 120 caracteres.'; END IF;
   IF length(COALESCE(p_datos->>'descripcion',''))>300 THEN RAISE EXCEPTION 'La descripción admite hasta 300 caracteres.'; END IF;
   -- Coincidencia exacta: nunca convertir UUID/alias operativos a mayúsculas.
   SELECT * INTO v_area FROM public.areas WHERE codigo=p_datos->>'area_destino' FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El área indicada no existe.'; END IF;
   IF NOT public.puede_gestionar_area_kits(v_area.codigo) THEN
     RAISE EXCEPTION 'No tienes permisos para gestionar kits de esta área.' USING ERRCODE='42501'; END IF;
   IF NOT v_area.activo AND (p_id IS NULL OR v_kit.area_destino IS DISTINCT FROM v_area.codigo) THEN
     RAISE EXCEPTION 'No se pueden asignar nuevos kits a un área deshabilitada.'; END IF;
   -- Serializa la comprobación de nombre por área sin imponer cambios a datos históricos.
   PERFORM pg_advisory_xact_lock(hashtextextended(v_area.id::TEXT,171819));
   IF EXISTS(SELECT 1 FROM public.kits k WHERE k.area_destino=v_area.codigo
     AND lower(btrim(k.nombre))=lower(v_nombre) AND k.id IS DISTINCT FROM p_id) THEN
     RAISE EXCEPTION 'Ya existe un kit con el nombre indicado en esta área.'; END IF;
   IF p_datos->>'kit_origen_id' IS NOT NULL THEN
     IF p_id IS NOT NULL THEN RAISE EXCEPTION 'Una variante debe crearse como otro kit.'; END IF;
     SELECT * INTO v_origen FROM public.kits WHERE kits.id=(p_datos->>'kit_origen_id')::UUID FOR SHARE;
     IF NOT FOUND OR NOT public.puede_gestionar_area_kits(v_origen.area_destino)
        OR v_origen.area_destino<>v_area.codigo THEN
       RAISE EXCEPTION 'La variante debe pertenecer al área del kit original.' USING ERRCODE='42501'; END IF;
   END IF;
   v_items:=p_datos->'items';
   IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Indica la composición del kit.'; END IF;
   IF jsonb_array_length(v_items) NOT BETWEEN 1 AND 500 THEN RAISE EXCEPTION 'Incluye entre 1 y 500 medicamentos.'; END IF;
   FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
     v_med:=(v_item->>'medicamento_id')::UUID;
     IF COALESCE(v_item->>'seccion','MEDICAMENTO') NOT IN ('MEDICAMENTO','DISPOSITIVO_MEDICO') THEN
       RAISE EXCEPTION 'Sección del producto inválida.'; END IF;
     IF jsonb_typeof(v_item->'cantidad') IS DISTINCT FROM 'number' OR COALESCE(v_item->>'cantidad','') !~ '^[0-9]+$' THEN
       RAISE EXCEPTION 'La cantidad debe ser un entero positivo.'; END IF;
     v_cantidad:=(v_item->>'cantidad')::INTEGER;
     IF v_cantidad<=0 OR v_med IS NULL OR v_med=ANY(v_ids) THEN RAISE EXCEPTION 'Cantidad inválida o medicamento repetido.'; END IF;
     -- Permite conservar un componente histórico inactivo; no incorporarlo a un kit nuevo.
     IF NOT EXISTS(SELECT 1 FROM public.medicamentos m WHERE m.id=v_med AND (m.activo OR
       EXISTS(SELECT 1 FROM public.kit_items ki WHERE ki.kit_id=p_id AND ki.medicamento_id=v_med AND ki.cantidad=v_cantidad))) THEN
       RAISE EXCEPTION 'Un medicamento está inactivo o ya no existe. Retíralo o conserva su cantidad histórica.'; END IF;
     v_ids:=array_append(v_ids,v_med);
   END LOOP;
   IF p_id IS NULL THEN
     INSERT INTO public.kits(nombre,descripcion,area_destino,activo)
     VALUES(v_nombre,NULLIF(btrim(p_datos->>'descripcion'),''),v_area.codigo,true) RETURNING kits.id INTO v_id;
     v_evento:=CASE WHEN v_origen.id IS NULL THEN 'KIT_CREADO' ELSE 'KIT_DUPLICADO' END;
   ELSE
     UPDATE public.kits SET nombre=v_nombre,descripcion=NULLIF(btrim(p_datos->>'descripcion'),''),
       area_destino=v_area.codigo,updated_at=now() WHERE kits.id=p_id;
     DELETE FROM public.kit_items WHERE kit_id=p_id;
     v_evento:='KIT_ACTUALIZADO';
   END IF;
   INSERT INTO public.kit_items(kit_id,medicamento_id,cantidad,seccion)
     SELECT v_id,(x->>'medicamento_id')::UUID,(x->>'cantidad')::INTEGER,COALESCE(x->>'seccion','MEDICAMENTO') FROM jsonb_array_elements(v_items) x;
 END IF;
 IF p_accion<>'ELIMINAR' THEN
   SELECT to_jsonb(k)||jsonb_build_object('items',(SELECT COALESCE(jsonb_agg(to_jsonb(ki)),'[]')
     FROM public.kit_items ki WHERE ki.kit_id=v_id)) INTO v_despues FROM public.kits k WHERE k.id=v_id;
 END IF;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
   estado_anterior,estado_nuevo,descripcion)
 VALUES(v_evento,v_id,'kits',v_uid,v_antes,v_despues||jsonb_build_object('kit_origen_id',v_origen.id),
   'Gestión de plantilla por área; no mueve stock ni modifica fichas anteriores.');
 RETURN v_id;
END; $function$
;
CREATE OR REPLACE FUNCTION public.listar_kits_hu017(p_area text DEFAULT NULL::text, p_solo_activos boolean DEFAULT NULL::boolean)
 RETURNS TABLE(id uuid, nombre text, descripcion text, area_destino text, area_nombre text, area_codigo_interno text, activo boolean, created_at timestamp with time zone, updated_at timestamp with time zone, total_items bigint, items jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public.contexto_kits_por_area();
 RETURN QUERY SELECT k.id,k.nombre,k.descripcion,k.area_destino,COALESCE(a.nombre,k.area_destino),
 COALESCE(a.codigo_interno,k.area_destino),k.activo,k.created_at,k.updated_at,count(ki.id),
 COALESCE(jsonb_agg(jsonb_build_object('id',ki.id,'medicamento_id',ki.medicamento_id,
 'nombre_comercial',m.nombre_comercial,'presentacion',m.presentacion,'laboratorio',m.laboratorio,
 'seccion',ki.seccion,'cantidad',ki.cantidad,'activo',m.activo) ORDER BY m.nombre_comercial,ki.id)
 FILTER(WHERE ki.id IS NOT NULL),'[]')
 FROM public.kits k LEFT JOIN public.areas a ON a.codigo=k.area_destino
 LEFT JOIN public.kit_items ki ON ki.kit_id=k.id LEFT JOIN public.medicamentos m ON m.id=ki.medicamento_id
 WHERE public.puede_consultar_area_kits(k.area_destino)
 AND (p_area IS NULL OR a.codigo=p_area OR a.id::TEXT=p_area)
 AND (p_solo_activos IS NULL OR k.activo=p_solo_activos)
 GROUP BY k.id,a.nombre,a.codigo_interno ORDER BY k.activo DESC,lower(k.nombre),k.id;
END; $function$
;
CREATE OR REPLACE FUNCTION public.contexto_registro_ficha_hu003(p_area text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_perfil public.profiles%ROWTYPE;
  v_areas JSONB;
  v_financiamientos JSONB;
  v_doctores JSONB;
  v_receptores JSONB;
  v_kits JSONB;
BEGIN
  SELECT * INTO v_perfil FROM public.profiles WHERE id = auth.uid() AND activo;
  IF NOT FOUND OR v_perfil.rol IS NULL OR v_perfil.rol NOT IN ('ADMINISTRADOR', 'ENFERMERIA', 'FARMACIA', 'JEFATURA_FARMACIA') THEN
    RAISE EXCEPTION 'No tienes permisos para acceder al registro de fichas.' USING ERRCODE = '42501';
  END IF;

  -- Áreas clínicas activas autorizadas para el usuario
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'codigo', a.codigo,
        'codigo_interno', a.codigo_interno,
        'nombre', a.nombre,
        'tema_color', a.tema_color,
        'activo', a.activo
      ) ORDER BY a.nombre
    ),
    '[]'::JSONB
  ) INTO v_areas
  FROM public.areas a
  WHERE a.activo
    AND upper(translate(btrim(a.codigo), 'ÁÉÍÓÚáéíóú', 'AEIOUaeiou')) !~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
    AND (
      v_perfil.rol IN ('ADMINISTRADOR', 'FARMACIA', 'JEFATURA_FARMACIA')
      OR EXISTS (
        SELECT 1 FROM public.profile_areas pa
        WHERE pa.profile_id = v_perfil.id AND pa.area_id = a.id
      )
    );

  -- Financiamientos activos y su lista de medicamentos cubiertos
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'nombre', f.nombre,
        'tipo', f.tipo,
        'descripcion', f.descripcion,
        'porcentaje_descuento', f.porcentaje_descuento,
        'medicamentos', COALESCE(
          (
            SELECT jsonb_agg(fm.medicamento_id)
            FROM public.financiamiento_medicamentos fm
            WHERE fm.financiamiento_id = f.id
          ),
          '[]'::JSONB
        )
      ) ORDER BY f.tipo, f.nombre
    ),
    '[]'::JSONB
  ) INTO v_financiamientos
  FROM public.financiamientos f
  WHERE f.activo;

  -- Doctores registrados activos en public.doctores
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', d.id,
        'nombre', d.nombre,
        'colegiatura', d.colegiatura,
        'especialidad', d.especialidad, 'colegio_codigo', d.colegio_codigo, 'colegio_sigla', (select c.sigla from public.colegios_profesionales c where c.codigo=d.colegio_codigo), 'areas', coalesce((select jsonb_agg(da.area_codigo) from public.doctor_areas da where da.doctor_id=d.id),'[]'::jsonb)
      ) ORDER BY lower(d.nombre), d.id
    ),
    '[]'::JSONB
  ) INTO v_doctores
  FROM public.doctores d
  WHERE d.activo;

  -- Personal receptor activo de Enfermería/Técnico asignado a las áreas clínicas
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', p.id,
        'nombre', p.nombre,
        'cargo', COALESCE(p.cargo, 'Enfermería / Técnico'),
        'areas', COALESCE(
          (
            SELECT jsonb_agg(a.codigo ORDER BY a.codigo)
            FROM public.profile_areas pa
            JOIN public.areas a ON a.id = pa.area_id
            WHERE pa.profile_id = p.id AND a.activo
          ),
          '[]'::JSONB
        )
      ) ORDER BY lower(p.nombre), p.id
    ),
    '[]'::JSONB
  ) INTO v_receptores
  FROM public.profiles p
  WHERE p.activo
    AND p.rol = 'ENFERMERIA'
    AND (
      p_area IS NULL
      OR EXISTS (
        SELECT 1 FROM public.profile_areas pa
        JOIN public.areas a ON a.id = pa.area_id
        WHERE pa.profile_id = p.id AND a.codigo = p_area
      )
    );

  -- Kits activos disponibles para el área con stock disponible actual en Farmacia por cada ítem
  WITH stock_actual AS (
    SELECT
      s.medicamento_id,
      s.farmacia_disponible,
      s.almacen_disponible,
      s.en_transito
    FROM public.consultar_stock_ubicaciones('', 0, 500) s
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', k.id,
        'nombre', k.nombre,
        'descripcion', k.descripcion,
        'area_destino', k.area_destino,
        'area_nombre', COALESCE(a.nombre, k.area_destino),
        'items', COALESCE(
          (
            SELECT jsonb_agg(
              jsonb_build_object(
                'medicamento_id', ki.medicamento_id,
                'nombre_comercial', m.nombre_comercial,
                'principio_activo', m.principio_activo,
                'presentacion', m.presentacion,
                'laboratorio', m.laboratorio,
                'unidad', m.unidad_presentacion,
                'categoria', ki.seccion,
                'precio_kairos', m.precio_kairos,
                'cantidad', ki.cantidad,
                'activo', m.activo,
                'farmacia_disponible', COALESCE(st.farmacia_disponible, 0),
                'almacen_disponible', COALESCE(st.almacen_disponible, 0),
                'en_transito', COALESCE(st.en_transito, 0)
              ) ORDER BY m.nombre_comercial, ki.id
            )
            FROM public.kit_items ki
            JOIN public.medicamentos m ON m.id = ki.medicamento_id
            LEFT JOIN stock_actual st ON st.medicamento_id = ki.medicamento_id
            WHERE ki.kit_id = k.id
          ),
          '[]'::JSONB
        )
      ) ORDER BY lower(k.nombre), k.id
    ),
    '[]'::JSONB
  ) INTO v_kits
  FROM public.kits k
  JOIN public.areas a ON a.codigo = k.area_destino
  WHERE k.activo
    AND a.activo
    AND public.puede_consultar_area_kits(k.area_destino)
    AND (p_area IS NULL OR k.area_destino = p_area);

  RETURN jsonb_build_object(
    'rol', v_perfil.rol,
    'usuario_id', v_perfil.id,
    'usuario_nombre', v_perfil.nombre,
    'areas', v_areas,
    'financiamientos', v_financiamientos,
    'doctores', v_doctores, 'procedencias', coalesce((select jsonb_agg(jsonb_build_object('codigo',p.codigo,'nombre',p.nombre) order by p.nombre) from public.procedencias_paciente p where p.activo),'[]'::jsonb),
    'receptores', v_receptores,
    'kits', v_kits
  );
END;
$function$
;
NOTIFY pgrst, 'reload schema';
COMMIT;


-- Detalle y sugerencia de preparación, 29/11/2026.
-- Proyección visual de Farmacia y consulta separada de Almacén.
-- Sin columnas nuevas ni movimientos de inventario; preserva permisos e idempotencia.
BEGIN;
CREATE OR REPLACE FUNCTION public.obtener_detalle_ficha_hu007(p_ficha_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_ficha RECORD;
  v_items JSONB;
  v_historial JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el detalle de la ficha.' USING ERRCODE = '42501';
  END IF;

  IF p_ficha_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de ficha inválido.';
  END IF;

  SELECT
    d.*,
    COALESCE(a.nombre, d.area_origen) AS area_nombre,
    COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
    k.nombre AS kit_nombre,
    ps.nombre AS solicitado_por_nombre,
    pp.nombre AS preparado_por_nombre,
    pe.nombre AS entregado_por_nombre,
    pa.nombre AS anulado_por_nombre
  INTO v_ficha
  FROM public.dispensaciones d
  LEFT JOIN public.areas a ON a.codigo = d.area_origen
  LEFT JOIN public.kits k ON k.id = d.kit_id
  LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
  LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
  LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
  LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
  WHERE d.id = p_ficha_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La ficha solicitada no existe.';
  END IF;

  IF v_rol = 'ENFERMERIA'
     AND NOT public.sitra_usuario_tiene_area(v_ficha.area_origen)
     AND v_ficha.solicitado_por IS DISTINCT FROM v_uid THEN
    RAISE EXCEPTION 'No tienes permiso para ver esta ficha del área %.', v_ficha.area_origen USING ERRCODE = '42501';
  END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ), stock_almacen AS (
    SELECT l.medicamento_id, COALESCE(SUM(s.cantidad),0)::integer AS almacen_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id=s.lote_id
    WHERE s.area_codigo='ALMACEN' AND s.cantidad>0
      AND l.activo=true AND l.fecha_vencimiento>=CURRENT_DATE
    GROUP BY l.medicamento_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', di.id,
        'medicamento_id', di.medicamento_id,
        'nombre_comercial', m.nombre_comercial,
        'principio_activo', m.principio_activo,
        'presentacion', m.presentacion,
        'laboratorio', m.laboratorio,
        'unidad', m.unidad_presentacion,
        'categoria_item', di.categoria_item,
        'cantidad_solicitada', di.cantidad_solicitada,
        'cantidad_entregada', di.cantidad_entregada,
        'observacion_item', di.observacion_item,
        'origen_kit', di.origen_kit,
        'precio_kairos_aplicado', di.precio_kairos_aplicado,
        'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
        'precio_unitario_aplicado', di.precio_unitario_aplicado,
        'costo_unitario_aplicado', di.costo_unitario_aplicado,
        'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0),
        'almacen_disponible', COALESCE(sa.almacen_disponible, 0),
        'lotes_despachados', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', dil.id,
              'lote_id', dil.lote_id,
              'numero_lote', l.numero_lote,
              'fecha_vencimiento', l.fecha_vencimiento,
              'cantidad', dil.cantidad,
              'cantidad_reingresada', dil.cantidad_reingresada,
              'costo_compra_lote', dil.costo_compra_lote,
              'precio_venta_lote', dil.precio_venta_lote,
              'created_at', dil.created_at,
              'reingresado_at', dil.reingresado_at
            )
            ORDER BY l.fecha_vencimiento ASC, dil.created_at ASC
          )
          FROM public.dispensacion_item_lotes dil
          JOIN public.lotes l ON l.id = dil.lote_id
          WHERE dil.dispensacion_item_id = di.id
        ), '[]'::JSONB)
      )
      ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
    ),
    '[]'::JSONB
  ) INTO v_items
  FROM public.dispensacion_items di
  JOIN public.medicamentos m ON m.id = di.medicamento_id
  LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
  LEFT JOIN stock_almacen sa ON sa.medicamento_id = di.medicamento_id
  WHERE di.dispensacion_id = p_ficha_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'tipo_evento', a.tipo_evento,
        'fecha_evento', a.fecha,
        'usuario_id', a.usuario_id,
        'usuario_nombre', COALESCE(u.nombre, 'Sistema'),
        'usuario_rol', u.rol,
        'area_origen', a.area_origen,
        'area_destino', a.area_destino,
        'medicamento_id', a.medicamento_id,
        'medicamento_nombre', m.nombre_comercial,
        'lote_id', a.lote_id,
        'numero_lote', l.numero_lote,
        'cantidad', a.cantidad,
        'descripcion', a.descripcion,
        'detalles_extra', a.detalles_extra
      )
      ORDER BY a.fecha ASC, a.id ASC
    ),
    '[]'::JSONB
  ) INTO v_historial
  FROM public.auditoria_trazabilidad a
  LEFT JOIN public.profiles u ON u.id = a.usuario_id
  LEFT JOIN public.medicamentos m ON m.id = a.medicamento_id
  LEFT JOIN public.lotes l ON l.id = a.lote_id
  WHERE (a.tabla_referencia = 'dispensaciones' AND a.entidad_referencia_id = p_ficha_id)
     OR (a.detalles_extra->>'ficha_id' = p_ficha_id::text);

  RETURN jsonb_build_object(
    'id', v_ficha.id,
    'numero_ficha', v_ficha.numero_ficha,
    'tipo', v_ficha.tipo,
    'tipo_ficha', v_ficha.tipo_ficha,
    'kit_id', v_ficha.kit_id,
    'kit_nombre', v_ficha.kit_nombre,
    'area_origen', v_ficha.area_origen,
    'area_nombre', v_ficha.area_nombre,
    'area_tema_color', v_ficha.area_tema_color,
    'turno', v_ficha.turno,
    'prioridad', v_ficha.prioridad,
    'estado', v_ficha.estado,
    'tipo_atencion', v_ficha.tipo_atencion,
    'financiamiento_id', v_ficha.financiamiento_id,
    'financiamiento_nombre_aplicado', v_ficha.financiamiento_nombre_aplicado,
    'doctor_id', v_ficha.doctor_id,
    'doctor_nombre', v_ficha.doctor_nombre,
    'receptor_id', v_ficha.receptor_id,
    'recibido_por', v_ficha.recibido_por,
    'paciente_nombre', v_ficha.paciente_nombre,
    'procedencia', v_ficha.procedencia,
    'procedencia_detalle', v_ficha.procedencia_detalle,
    'diagnostico_motivo', v_ficha.diagnostico_motivo,
    'madre_nombre', v_ficha.madre_nombre,
    'habitacion', v_ficha.habitacion,
    'recien_nacido_apellidos', v_ficha.recien_nacido_apellidos,
    'tipo_parto', v_ficha.tipo_parto,
    'observaciones', v_ficha.observaciones,
    'notas_farmacia', v_ficha.notas_farmacia,
    'observacion_entrega', v_ficha.observacion_entrega,
    'solicitado_por', v_ficha.solicitado_por,
    'solicitado_por_nombre', v_ficha.solicitado_por_nombre,
    'preparado_por', v_ficha.preparado_por,
    'preparado_por_nombre', v_ficha.preparado_por_nombre,
    'entregado_por', v_ficha.entregado_por,
    'entregado_por_nombre', v_ficha.entregado_por_nombre,
    'anulado_por', v_ficha.anulado_por,
    'anulado_por_nombre', v_ficha.anulado_por_nombre,
    'motivo_anulacion', v_ficha.motivo_anulacion,
    'fecha_creacion', v_ficha.fecha_creacion,
    'fecha_preparacion', v_ficha.fecha_preparacion,
    'fecha_listo_recojo', v_ficha.fecha_listo_recojo,
    'fecha_entrega', v_ficha.fecha_entrega,
    'fecha_anulacion', v_ficha.fecha_anulacion,
    'updated_at', v_ficha.updated_at,
    'items', v_items,
    'historial', v_historial
  );
END;
$function$
;

DO $migration$
DECLARE
  v_firma regprocedure := 'public.procesar_ficha_dispensacion_hu008_hu011(uuid,uuid,text,jsonb,text,text,uuid,text)'::regprocedure;
  v_def text;
  v_antes text := 'SET cantidad_entregada = LEAST(v_item_row.cantidad_solicitada, v_stock_disp),';
  v_despues text := 'SET cantidad_entregada = v_item_row.cantidad_solicitada,';
BEGIN
  SELECT pg_get_functiondef(v_firma) INTO v_def;
  IF position(v_antes in v_def)>0 THEN
    EXECUTE replace(v_def,v_antes,v_despues);
  ELSIF position(v_despues in v_def)=0 THEN
    RAISE EXCEPTION 'La función de atención cambió: revisar la sugerencia inicial antes de migrar.';
  END IF;
END;
$migration$;

NOTIFY pgrst, 'reload schema';
COMMIT;


-- migracion_hu004_stock_por_producto_2026_11_29.sql
-- HU-004: consulta por identidad y paginación del catálogo antes de consultar stock.
-- Misma definición vigente de stock utilizable: excluye vencidos, inactivos y tránsito.
BEGIN;
CREATE OR REPLACE FUNCTION public.stock_ficha_productos_hu004(p_ids uuid[])
RETURNS TABLE(id uuid,nombre text,principio_activo text,presentacion text,laboratorio text,
  unidad text,categoria text,precio_kairos numeric,activo boolean,
  farmacia_disponible bigint,almacen_disponible bigint,en_transito bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $func$
BEGIN
  IF public.sitra_rol_actual() IS NULL THEN
    RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501';
  END IF;
  IF p_ids IS NULL OR cardinality(p_ids)>500 THEN
    RAISE EXCEPTION 'Consulta entre cero y 500 productos por identidad.' USING ERRCODE='22023';
  END IF;
  RETURN QUERY
  WITH mov AS (
    SELECT d.lote_id,
      COALESCE(sum(CASE WHEN p.despacho_en_transito
        THEN d.cantidad-d.cantidad_recibida-d.cantidad_devuelta ELSE 0 END),0)::BIGINT nuevo,
      COALESCE(sum(CASE WHEN NOT p.despacho_en_transito
        THEN d.cantidad-d.cantidad_devuelta ELSE 0 END),0)::BIGINT legado
    FROM public.pedido_abastecimiento_despachos d
    JOIN public.pedidos_abastecimiento_items i ON i.id=d.item_id
    JOIN public.pedidos_abastecimiento p ON p.id=i.pedido_id
    WHERE p.estado='LISTO' AND NOT p.confirmado_farmacia GROUP BY d.lote_id
  ), saldos AS (
    SELECT s.lote_id,
      COALESCE(sum(s.cantidad) FILTER(WHERE s.area_codigo='ALMACEN'),0)::BIGINT almacen,
      COALESCE(sum(s.cantidad) FILTER(WHERE s.area_codigo='FARMACIA'),0)::BIGINT farmacia
    FROM public.inventario_stock s WHERE s.area_codigo IN ('ALMACEN','FARMACIA') GROUP BY s.lote_id
  ), por_producto AS (
    SELECT l.medicamento_id,
      COALESCE(sum(CASE WHEN l.activo AND l.fecha_vencimiento>CURRENT_DATE THEN COALESCE(s.almacen,0) ELSE 0 END),0)::BIGINT ad,
      COALESCE(sum(CASE WHEN l.activo AND l.fecha_vencimiento>CURRENT_DATE
        THEN GREATEST(COALESCE(s.farmacia,0)-COALESCE(mv.legado,0),0) ELSE 0 END),0)::BIGINT fd,
      COALESCE(sum(COALESCE(mv.nuevo,0)+COALESCE(mv.legado,0)),0)::BIGINT tr,
      COALESCE(sum(COALESCE(s.almacen,0)),0)::BIGINT af,
      COALESCE(sum(GREATEST(COALESCE(s.farmacia,0)-COALESCE(mv.legado,0),0)),0)::BIGINT ff,
      COALESCE(bool_or(COALESCE(mv.legado,0)>COALESCE(s.farmacia,0)),false) conciliar
    FROM public.lotes l LEFT JOIN saldos s ON s.lote_id=l.id LEFT JOIN mov mv ON mv.lote_id=l.id
    WHERE l.medicamento_id = ANY(p_ids)
    GROUP BY l.medicamento_id
  )
  SELECT m.id,m.nombre_comercial,m.principio_activo,m.presentacion,m.laboratorio,
    m.unidad_presentacion,m.categoria,m.precio_kairos,m.activo,
    CASE WHEN m.activo THEN COALESCE(pp.fd,0) ELSE 0 END,
    CASE WHEN m.activo THEN COALESCE(pp.ad,0) ELSE 0 END,COALESCE(pp.tr,0)
  FROM public.medicamentos m LEFT JOIN por_producto pp ON pp.medicamento_id=m.id
  WHERE m.id=ANY(p_ids) ORDER BY lower(m.nombre_comercial),m.id;
END;
$func$;
REVOKE ALL ON FUNCTION public.stock_ficha_productos_hu004(uuid[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.stock_ficha_productos_hu004(uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.catalogo_stock_ficha_hu004(
  p_busqueda text DEFAULT '',p_desde integer DEFAULT 0,p_limite integer DEFAULT 100)
RETURNS TABLE(id uuid,nombre text,principio_activo text,presentacion text,laboratorio text,
  unidad text,categoria text,precio_kairos numeric,activo boolean,
  farmacia_disponible bigint,almacen_disponible bigint,en_transito bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $func$
DECLARE v_ids uuid[];
BEGIN
  IF public.sitra_rol_actual() IS NULL THEN
    RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501';
  END IF;
  IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite<1 OR p_limite>500 THEN
    RAISE EXCEPTION 'Paginación inválida.' USING ERRCODE='22023';
  END IF;
  SELECT COALESCE(array_agg(p.id),'{}'::uuid[]) INTO v_ids FROM (
    SELECT m.id FROM public.medicamentos m
    WHERE m.activo AND (COALESCE(btrim(p_busqueda),'')=''
      OR m.nombre_comercial ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.principio_activo ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.presentacion ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.laboratorio ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.gtin ILIKE '%'||btrim(p_busqueda)||'%')
    ORDER BY lower(m.nombre_comercial),m.id OFFSET p_desde LIMIT p_limite
  ) p;
  RETURN QUERY SELECT s.* FROM public.stock_ficha_productos_hu004(v_ids) s
    ORDER BY lower(s.nombre),s.id;
END;
$func$;

DO $patch$
DECLARE
  v_firma regprocedure:='public.registrar_ficha_hu003(uuid,uuid,jsonb)'::regprocedure;
  v_def text;
  v_antes text := $old$    FROM public.consultar_stock_ubicaciones('', 0, 500) s
    WHERE s.medicamento_id = v_med_id;$old$;
  v_despues text := $new$    FROM public.stock_ficha_productos_hu004(ARRAY[v_med_id]) s
    WHERE s.id = v_med_id;$new$;
BEGIN
  SELECT replace(pg_get_functiondef(v_firma),E'\r','') INTO v_def;
  v_antes:=replace(v_antes,chr(13),'');
  v_despues:=replace(v_despues,chr(13),'');
  IF position(v_antes in v_def)>0 THEN EXECUTE replace(v_def,v_antes,v_despues);
  ELSIF position(v_despues in v_def)=0 THEN
    RAISE EXCEPTION 'Registro HU-003 no reconocido: revisar el bloque de stock antes de migrar.';
  END IF;
END;
$patch$;
NOTIFY pgrst,'reload schema';
COMMIT;


-- migracion_hu004_origen_kit_por_item_2026_11_29.sql
-- HU-004: procedencia por componente autorizada en servidor; no mueve stock.
BEGIN;
ALTER TABLE public.dispensacion_items ADD COLUMN IF NOT EXISTS kit_origen_id uuid
  REFERENCES public.kits(id) ON DELETE RESTRICT;
CREATE INDEX IF NOT EXISTS dispensacion_items_kit_origen_idx
  ON public.dispensacion_items(kit_origen_id) WHERE kit_origen_id IS NOT NULL;
COMMENT ON COLUMN public.dispensacion_items.kit_origen_id IS
  'Plantilla origen validada del componente; independiente de su sección y cantidad editable.';

CREATE OR REPLACE FUNCTION public.validar_origen_item_ficha_hu004(
  p_item jsonb,p_medicamento uuid,p_area text,p_ficha uuid,p_kit_cabecera uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $func$
DECLARE v_origen uuid; v_kit public.kits%ROWTYPE;
BEGIN
  IF NOT public.puede_registrar_ficha_area(p_area) THEN
    RAISE EXCEPTION 'No tienes permiso para registrar productos en esta área.' USING ERRCODE='42501';
  END IF;
  v_origen:=NULLIF(p_item->>'kit_origen_id','')::uuid;
  IF NOT COALESCE((p_item->>'origen_kit')::boolean,false) THEN
    IF v_origen IS NOT NULL THEN
      RAISE EXCEPTION 'Un producto individual no puede declarar un kit de origen.' USING ERRCODE='22023';
    END IF;
    RETURN NULL;
  END IF;
  v_origen:=COALESCE(v_origen,p_kit_cabecera);
  IF v_origen IS NULL THEN
    RAISE EXCEPTION 'El producto marcado como kit no identifica una plantilla válida.' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_kit FROM public.kits WHERE id=v_origen FOR SHARE;
  IF NOT FOUND OR v_kit.area_destino<>p_area THEN
    RAISE EXCEPTION 'El kit de origen no pertenece al área solicitante.' USING ERRCODE='22023';
  END IF;
  -- Una copia ya acreditada conserva su origen al cambiar/inactivar la plantilla.
  IF p_ficha IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.dispensacion_items i JOIN public.dispensaciones d ON d.id=i.dispensacion_id
    WHERE d.id=p_ficha AND d.area_origen=p_area AND d.estado='SOLICITADO'
      AND i.medicamento_id=p_medicamento AND i.origen_kit
      AND (i.kit_origen_id=v_origen OR (i.kit_origen_id IS NULL AND d.kit_id=v_origen
        AND EXISTS(SELECT 1 FROM public.kit_items ki WHERE ki.kit_id=v_origen AND ki.medicamento_id=p_medicamento)))
  ) THEN RETURN v_origen; END IF;
  IF NOT v_kit.activo THEN
    RAISE EXCEPTION 'El kit de origen está inactivo para incorporar nuevos productos.' USING ERRCODE='22023';
  END IF;
  PERFORM ki.id FROM public.kit_items ki
    WHERE ki.kit_id=v_origen AND ki.medicamento_id=p_medicamento FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El producto no pertenece al kit de origen declarado.' USING ERRCODE='22023';
  END IF;
  RETURN v_origen;
END;
$func$;
REVOKE ALL ON FUNCTION public.validar_origen_item_ficha_hu004(jsonb,uuid,text,uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.validar_origen_item_ficha_hu004(jsonb,uuid,text,uuid,uuid) TO authenticated;

DO $patch$
DECLARE v_def text; v_firma regprocedure;
  v_marca text:=$old$    v_origen_kit := COALESCE((v_item->>'origen_kit')::BOOLEAN, false);$old$;
  v_reemplazo text:=$new$    v_kit_origen_id := public.validar_origen_item_ficha_hu004(v_item,v_med_id,v_area.codigo,p_id,v_kit_id);
    v_origen_kit := v_kit_origen_id IS NOT NULL;
    v_items_validados := v_items_validados || jsonb_build_array(v_item ||
      jsonb_build_object('kit_origen_id',v_kit_origen_id,'origen_kit',v_origen_kit));$new$;
  v_pos integer;
BEGIN
  v_firma:='public.registrar_ficha_hu003(uuid,uuid,jsonb)'::regprocedure;
  SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
  v_marca:=replace(v_marca,chr(13),''); v_reemplazo:=replace(v_reemplazo,chr(13),'');
  IF position('v_items_validados JSONB' in v_def)=0 THEN
    IF position(v_marca in v_def)=0 OR position('  -- Persistencia de cabecera (INSERT o UPDATE)' in v_def)=0 THEN
      RAISE EXCEPTION 'Registro HU-003 no reconocido: revisar contrato antes de migrar.';
    END IF;
    v_def:=replace(v_def,'  v_origen_kit BOOLEAN;',E'  v_origen_kit BOOLEAN;\n  v_kit_origen_id UUID;\n  v_items_validados JSONB := ''[]''::jsonb;');
    v_pos:=position(v_marca in v_def);
    v_def:=overlay(v_def placing v_reemplazo from v_pos for length(v_marca));
    v_def:=replace(v_def,v_marca,E'    v_kit_origen_id := NULLIF(v_item->>''kit_origen_id'','''')::uuid;\n    v_origen_kit := v_kit_origen_id IS NOT NULL;');
    v_def:=replace(v_def,'  -- Persistencia de cabecera (INSERT o UPDATE)',E'  v_items := v_items_validados;\n  p_datos := jsonb_set(p_datos,''{items}'',v_items);\n\n  -- Persistencia de cabecera (INSERT o UPDATE)');
    v_def:=replace(v_def,E'      origen_kit,\n      precio_kairos_aplicado,',E'      origen_kit,\n      kit_origen_id,\n      precio_kairos_aplicado,');
    v_def:=replace(v_def,E'      v_origen_kit,\n      v_med.precio_kairos,',E'      v_origen_kit,\n      v_kit_origen_id,\n      v_med.precio_kairos,');
    IF position(E'      kit_origen_id,\n' in v_def)=0 THEN RAISE EXCEPTION 'No se pudo ampliar la persistencia por ítem.'; END IF;
    EXECUTE v_def;
  END IF;
  FOR v_firma IN SELECT oid::regprocedure FROM pg_proc
    WHERE pronamespace='public'::regnamespace AND proname IN
      ('obtener_detalle_ficha_hu007','listar_fichas_hu006','listar_fichas_recientes_hu003') LOOP
    SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
    IF position('''kit_origen_id''' in v_def)=0 THEN
      IF position('''origen_kit'', di.origen_kit,' in v_def)>0 THEN
        EXECUTE replace(v_def,'''origen_kit'', di.origen_kit,',E'''origen_kit'', di.origen_kit,\n          ''kit_origen_id'', di.kit_origen_id,');
      ELSIF position('to_jsonb(i)' in v_def)=0 THEN
        RAISE EXCEPTION 'Revisar respuesta de % para conservar procedencia por producto.',v_firma;
      END IF;
    END IF;
  END LOOP;
  v_firma:='public.administrar_kit_hu018(text,uuid,jsonb)'::regprocedure;
  SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
  IF position('kit_origen_id=p_id' in v_def)=0 THEN
    v_def:=replace(v_def,
      'IF EXISTS(SELECT 1 FROM public.dispensaciones WHERE kit_id=p_id) THEN',
      'IF EXISTS(SELECT 1 FROM public.dispensaciones WHERE kit_id=p_id) OR EXISTS(SELECT 1 FROM public.dispensacion_items WHERE kit_origen_id=p_id) THEN');
    IF position('kit_origen_id=p_id' in v_def)=0 THEN
      RAISE EXCEPTION 'Revisar protección de borrado del kit antes de migrar.';
    END IF;
    EXECUTE v_def;
  END IF;
END;
$patch$;
NOTIFY pgrst,'reload schema';
COMMIT;


-- HU-005: confirmación final y fotografía calculada por servidor. Sin cambio de stock.
BEGIN;
CREATE OR REPLACE FUNCTION public.previsualizar_pedido_kit_hu005(p_datos jsonb,p_ficha uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE
  v_area text:=p_datos->>'area_origen'; v_kit uuid:=NULLIF(p_datos->>'kit_id','')::uuid;
  v_nombre text; v_original jsonb; v_base jsonb; v_items jsonb; v_excluidos jsonb;
  v_actual jsonb; v_item jsonb; v_med uuid; v_origen uuid; v_kit_fuentes uuid[];
BEGIN
  IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ENFERMERIA','ADMINISTRADOR')
    OR NOT public.puede_registrar_ficha_area(v_area) THEN
    RAISE EXCEPTION 'No tienes permiso para confirmar un pedido de esta área.' USING ERRCODE='42501'; END IF;
  IF p_ficha IS NOT NULL THEN
    SELECT d.solicitud_datos->'confirmacion_kit' INTO v_original FROM public.dispensaciones d
      WHERE d.id=p_ficha AND d.area_origen=v_area AND d.estado='SOLICITADO';
    IF NOT FOUND THEN RAISE EXCEPTION 'La ficha no está disponible para editar en esta área.' USING ERRCODE='42501'; END IF;
  END IF;
  IF jsonb_typeof(p_datos->'items') IS DISTINCT FROM 'array'
    OR jsonb_array_length(p_datos->'items') NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'Selecciona entre 1 y 500 productos.' USING ERRCODE='22023'; END IF;
  IF (SELECT count(DISTINCT i->>'medicamento_id') FROM jsonb_array_elements(p_datos->'items') i)
    <>jsonb_array_length(p_datos->'items') THEN
    RAISE EXCEPTION 'No se permiten productos duplicados.' USING ERRCODE='22023'; END IF;
  IF v_kit IS NOT NULL THEN
    SELECT k.nombre INTO v_nombre FROM public.kits k WHERE k.id=v_kit AND k.area_destino=v_area
      AND (k.activo OR EXISTS(SELECT 1 FROM public.dispensaciones d WHERE d.id=p_ficha AND d.kit_id=k.id));
    IF NOT FOUND THEN RAISE EXCEPTION 'Selecciona un kit activo de esta área.' USING ERRCODE='22023'; END IF;
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_datos->'items') LOOP
    v_med:=(v_item->>'medicamento_id')::uuid;
    IF COALESCE((v_item->>'cantidad')::integer,0)<=0 THEN
      RAISE EXCEPTION 'Las cantidades deben ser mayores que cero.' USING ERRCODE='22023'; END IF;
    v_origen:=public.validar_origen_item_ficha_hu004(v_item,v_med,v_area,p_ficha,v_kit);
    IF v_origen IS NOT NULL THEN v_kit_fuentes:=array_append(v_kit_fuentes,v_origen); END IF;
  END LOOP;
  v_kit_fuentes:=array_append(v_kit_fuentes,v_kit);
  IF v_original->>'kit_id' IS NOT DISTINCT FROM v_kit::text THEN
    v_nombre:=COALESCE(v_original->>'kit_nombre',v_nombre);
    v_base:=v_original->'contenido_base';
  END IF;
  IF v_base IS NULL THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object('medicamento_id',ki.medicamento_id,
      'cantidad',ki.cantidad,'categoria_item',ki.seccion) ORDER BY ki.medicamento_id),'[]'::jsonb)
      INTO v_base FROM public.kit_items ki JOIN public.medicamentos m ON m.id=ki.medicamento_id
      WHERE ki.kit_id=v_kit AND m.activo;
  END IF;
  SELECT jsonb_agg(jsonb_build_object('medicamento_id',m.id,'nombre',m.nombre_comercial,
      'laboratorio',m.laboratorio,'categoria_item',i->>'categoria_item','solicitado',(i->>'cantidad')::integer,
      'disponible',CASE WHEN m.activo THEN COALESCE(s.farmacia_disponible,0) ELSE 0 END,
      'faltante',GREATEST((i->>'cantidad')::integer-CASE WHEN m.activo THEN COALESCE(s.farmacia_disponible,0) ELSE 0 END,0),
      'activo',m.activo,'origen_kit',COALESCE((i->>'origen_kit')::boolean,false)) ORDER BY m.id)
    INTO v_items FROM jsonb_array_elements(p_datos->'items') i JOIN public.medicamentos m ON m.id=(i->>'medicamento_id')::uuid
    LEFT JOIN public.stock_ficha_productos_hu004(ARRAY(SELECT (x->>'medicamento_id')::uuid
      FROM jsonb_array_elements(p_datos->'items') x)) s ON s.id=m.id;
  IF jsonb_array_length(COALESCE(v_items,'[]'))<>jsonb_array_length(p_datos->'items') THEN
    RAISE EXCEPTION 'Uno de los productos ya no existe.' USING ERRCODE='22023'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('kit_id',ki.kit_id,'medicamento_id',m.id,
    'nombre',m.nombre_comercial,'cantidad',ki.cantidad,'solicitado',ki.cantidad,'disponible',0,'faltante',ki.cantidad,'motivo','Producto deshabilitado')
    ORDER BY ki.kit_id,m.id),'[]'::jsonb) INTO v_excluidos
    FROM public.kit_items ki JOIN public.medicamentos m ON m.id=ki.medicamento_id
    WHERE ki.kit_id=ANY(v_kit_fuentes) AND NOT m.activo;
  SELECT jsonb_agg(jsonb_build_object('medicamento_id',(i->>'medicamento_id')::uuid,
    'cantidad',(i->>'cantidad')::integer,'categoria_item',i->>'categoria_item') ORDER BY (i->>'medicamento_id')::uuid)
    INTO v_actual FROM jsonb_array_elements(p_datos->'items') i;
  RETURN jsonb_build_object('version',1,'kit_id',v_kit,'kit_nombre',v_nombre,
    'contenido_base',v_base,'pedido_personalizado',v_actual IS DISTINCT FROM v_base,
    'items',v_items,'excluidos',v_excluidos,'completo',
    NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v_items) i WHERE (i->>'faltante')::integer>0)
      AND jsonb_array_length(v_excluidos)=0,'generada_en',clock_timestamp());
END;
$fn$;
REVOKE ALL ON FUNCTION public.previsualizar_pedido_kit_hu005(jsonb,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.previsualizar_pedido_kit_hu005(jsonb,uuid) TO authenticated;

DO $patch$
DECLARE v_def text; v_firma regprocedure;
  v_marca text:=$old$  p_datos := jsonb_set(p_datos,'{items}',v_items);$old$;
  v_nuevo text:=$new$  p_datos := jsonb_set(p_datos,'{items}',v_items);
  -- HU005_CONFIRMACION_FINAL: recomputar y comparar antes de persistir.
  IF v_kit_id IS NOT NULL OR EXISTS(SELECT 1 FROM jsonb_array_elements(v_items) i WHERE (i->>'origen_kit')::boolean) THEN
    v_confirmacion_hu005:=public.previsualizar_pedido_kit_hu005(p_datos,p_id);
    IF p_datos->'confirmacion_kit' IS NULL OR p_datos->'confirmacion_kit'='null'::jsonb THEN
      RAISE EXCEPTION 'Revisa la confirmación final del kit antes de enviar el pedido.' USING ERRCODE='22023'; END IF;
    IF ((p_datos->'confirmacion_kit')-'generada_en') IS DISTINCT FROM (v_confirmacion_hu005-'generada_en') THEN
      RAISE EXCEPTION 'La disponibilidad o el kit cambió. Revisa y confirma nuevamente el pedido.' USING ERRCODE='40001'; END IF;
    v_confirmacion_hu005:=v_confirmacion_hu005||jsonb_build_object('confirmada_en',clock_timestamp(),'confirmada_por',auth.uid());
    p_datos:=jsonb_set(p_datos,'{confirmacion_kit}',v_confirmacion_hu005);
  ELSE
    p_datos:=p_datos-'confirmacion_kit';
  END IF;$new$;
BEGIN
  v_firma:='public.registrar_ficha_hu003(uuid,uuid,jsonb)'::regprocedure;
  SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
  v_marca:=replace(v_marca,chr(13),''); v_nuevo:=replace(v_nuevo,chr(13),'');
  IF position('HU005_CONFIRMACION_FINAL' in v_def)=0 THEN
    IF position(v_marca in v_def)=0 OR position('  v_items JSONB;' in v_def)=0 THEN
      RAISE EXCEPTION 'Revisar contrato de registro antes de aplicar HU-005'; END IF;
    v_def:=replace(v_def,'  v_items JSONB;',E'  v_items JSONB;\n  v_confirmacion_hu005 JSONB;');
    v_def:=replace(v_def,v_marca,v_nuevo);
  END IF;
  IF position('''confirmacion_kit'', p_datos->''confirmacion_kit''' in v_def)=0 THEN
    IF position('''total_items'', jsonb_array_length(v_items)' in v_def)=0 THEN
      RAISE EXCEPTION 'Revisar contrato de auditoría HU-005'; END IF;
    v_def:=replace(v_def,'''total_items'', jsonb_array_length(v_items)',
      '''total_items'', jsonb_array_length(v_items), ''confirmacion_kit'', p_datos->''confirmacion_kit''');
  END IF;
  EXECUTE v_def;
  FOR v_firma IN SELECT oid::regprocedure FROM pg_proc WHERE pronamespace='public'::regnamespace
    AND proname IN ('obtener_detalle_ficha_hu007','listar_fichas_hu006','listar_fichas_recientes_hu003') LOOP
    SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
    v_def:=replace(v_def,'COALESCE(k.nombre, '''') ILIKE',
      'COALESCE(d.solicitud_datos #>> ''{confirmacion_kit,kit_nombre}'',k.nombre, '''') ILIKE');
    v_def:=replace(v_def,'k.nombre AS kit_nombre',
      'COALESCE(d.solicitud_datos #>> ''{confirmacion_kit,kit_nombre}'',k.nombre) AS kit_nombre');
    v_def:=replace(v_def,'''kit_nombre'', k.nombre,',
      '''kit_nombre'', COALESCE(d.solicitud_datos #>> ''{confirmacion_kit,kit_nombre}'',k.nombre),');
    IF position('''confirmacion_kit''' in v_def)=0 AND position('''kit_id'', v_ficha.kit_id,' in v_def)>0 THEN
      v_def:=replace(v_def,'''kit_id'', v_ficha.kit_id,',
        E'''kit_id'', v_ficha.kit_id,\n    ''confirmacion_kit'', v_ficha.solicitud_datos->''confirmacion_kit'',');
    END IF;
    EXECUTE v_def;
  END LOOP;
END;
$patch$;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Métricas de SITRA-Luz: no son el saldo/cuota global del proyecto de Google.
BEGIN;
CREATE TABLE IF NOT EXISTS public.uso_claves_ia (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 clave_id uuid NOT NULL,
 usuario_id uuid NOT NULL,
 fecha timestamptz NOT NULL DEFAULT clock_timestamp(),
 accion text NOT NULL CHECK (accion IN ('modelos','generar','comprobar')),
 modelo text,
 estado_http integer NOT NULL CHECK (estado_http BETWEEN 100 AND 599),
 tokens_entrada bigint CHECK (tokens_entrada >= 0),
 tokens_salida bigint CHECK (tokens_salida >= 0),
 tokens_total bigint CHECK (tokens_total >= 0),
 duracion_ms integer NOT NULL CHECK (duracion_ms >= 0),
 reintentar_segundos integer CHECK (reintentar_segundos BETWEEN 0 AND 86400)
);
COMMENT ON TABLE public.uso_claves_ia IS
 'Métricas sin claves, fotografías ni prompts. Referencias históricas conservadas al eliminar la llave.';
CREATE INDEX IF NOT EXISTS uso_claves_ia_clave_fecha ON public.uso_claves_ia(clave_id,fecha DESC);
ALTER TABLE public.uso_claves_ia ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.uso_claves_ia FROM anon,authenticated;

CREATE OR REPLACE FUNCTION public.registrar_uso_clave_ia(
 p_clave uuid,p_usuario uuid,p_accion text,p_modelo text,p_estado integer,
 p_entrada bigint,p_salida bigint,p_total bigint,p_duracion integer,p_reintento integer DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
  RAISE EXCEPTION 'Registro reservado al servidor.' USING ERRCODE='42501'; END IF;
 INSERT INTO public.uso_claves_ia(clave_id,usuario_id,accion,modelo,estado_http,
  tokens_entrada,tokens_salida,tokens_total,duracion_ms,reintentar_segundos)
 VALUES(p_clave,p_usuario,p_accion,left(p_modelo,100),p_estado,p_entrada,p_salida,p_total,
  GREATEST(p_duracion,0),p_reintento);
END;
$fn$;
REVOKE ALL ON FUNCTION public.registrar_uso_clave_ia(uuid,uuid,text,text,integer,bigint,bigint,bigint,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_uso_clave_ia(uuid,uuid,text,text,integer,bigint,bigint,bigint,integer,integer) TO service_role;

CREATE OR REPLACE FUNCTION public.credencial_ia_por_id_servidor(p_id uuid)
RETURNS TABLE(id uuid,clave text) LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
  RAISE EXCEPTION 'Acceso reservado al servidor.' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT c.id,s.decrypted_secret FROM public.claves_ia c
  JOIN vault.decrypted_secrets s ON s.id=c.id WHERE c.id=p_id;
END;
$fn$;
REVOKE ALL ON FUNCTION public.credencial_ia_por_id_servidor(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.credencial_ia_por_id_servidor(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.resumen_uso_clave_ia(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_clave public.claves_ia%ROWTYPE;v_dias jsonb;v_totales jsonb;v_ultima jsonb;v_ocr jsonb;
BEGIN
 PERFORM public.exigir_admin_claves_ia();
 SELECT * INTO v_clave FROM public.claves_ia WHERE id=p_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'La llave ya no está disponible.' USING ERRCODE='22023'; END IF;
 SELECT jsonb_build_object('solicitudes',count(*),
  'correctas',count(*) FILTER(WHERE estado_http BETWEEN 200 AND 299),
  'errores',count(*) FILTER(WHERE estado_http NOT BETWEEN 200 AND 299),
  'tokens',COALESCE(sum(tokens_total),0),
  'con_tokens',count(*) FILTER(WHERE tokens_total IS NOT NULL),
  'reconocimientos',count(*) FILTER(WHERE accion='generar')) INTO v_totales
 FROM public.uso_claves_ia WHERE clave_id=p_id AND fecha>=(((now() AT TIME ZONE 'America/Lima')::date-6)::timestamp AT TIME ZONE 'America/Lima');
 SELECT COALESCE(jsonb_agg(to_jsonb(d) ORDER BY d.fecha),'[]') INTO v_dias FROM (
  SELECT dia::date AS fecha,count(u.id) AS solicitudes,
   count(u.id) FILTER(WHERE u.estado_http NOT BETWEEN 200 AND 299) AS errores,
   COALESCE(sum(u.tokens_total),0) AS tokens
  FROM generate_series((now() AT TIME ZONE 'America/Lima')::date-6,
    (now() AT TIME ZONE 'America/Lima')::date,interval '1 day') dia
  LEFT JOIN public.uso_claves_ia u ON u.clave_id=p_id
   AND (u.fecha AT TIME ZONE 'America/Lima')::date=dia::date
  GROUP BY dia
 ) d;
 SELECT jsonb_build_object('fecha',fecha,'accion',accion,'modelo',modelo,'estado_http',estado_http,
   'reintentar_segundos',reintentar_segundos) INTO v_ultima
 FROM public.uso_claves_ia WHERE clave_id=p_id AND fecha>=v_clave.actualizado_en ORDER BY fecha DESC,id DESC LIMIT 1;
 SELECT jsonb_build_object('fecha',fecha,'estado_http',estado_http,'modelo',modelo) INTO v_ocr
 FROM public.uso_claves_ia WHERE clave_id=p_id AND fecha>=v_clave.actualizado_en AND accion='generar' ORDER BY fecha DESC,id DESC LIMIT 1;
 RETURN jsonb_build_object('clave',to_jsonb(v_clave),'totales',v_totales,'dias',v_dias,
  'ultima',v_ultima,'ultimo_ocr',v_ocr,'desde',((now() AT TIME ZONE 'America/Lima')::date-6),
  'cuota_restante',null,'alcance','SITRA-Luz');
END;
$fn$;
REVOKE ALL ON FUNCTION public.resumen_uso_clave_ia(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resumen_uso_clave_ia(uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Cierre HU-014/HU-015, 29/11/2026: rotación de llaves e ingreso atómico.
-- HU-014/HU-015: rotación segura y registro completo en una transacción.
BEGIN;
CREATE OR REPLACE FUNCTION public.credenciales_gemini_rotacion_servidor()
RETURNS TABLE(id uuid,clave text) LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
  RAISE EXCEPTION 'Acceso reservado al servidor.' USING ERRCODE='42501'; END IF;
 -- La activa es la preferida; las demás son alternativas guardadas, no deshabilitadas.
 RETURN QUERY SELECT c.id,s.decrypted_secret FROM public.claves_ia c
  JOIN vault.decrypted_secrets s ON s.id=c.id
  ORDER BY c.activa DESC,c.creado_en,c.id;
END;
$fn$;
REVOKE ALL ON FUNCTION public.credenciales_gemini_rotacion_servidor() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.credenciales_gemini_rotacion_servidor() TO service_role;

-- Disponible con cualquier llave guardada, aun si se eliminó la preferida.
CREATE OR REPLACE FUNCTION public.estado_clave_ia() RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=auth.uid() AND activo AND rol IN ('ADMINISTRADOR','ALMACEN')) THEN
  RAISE EXCEPTION 'Sin permiso para consultar el servicio IA.' USING ERRCODE='42501'; END IF;
 RETURN EXISTS(SELECT 1 FROM public.claves_ia);
END;
$fn$;
REVOKE ALL ON FUNCTION public.estado_clave_ia() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.estado_clave_ia() TO authenticated;

CREATE OR REPLACE FUNCTION public.registrar_ingreso_lote_hu024(p_operacion_id uuid, p_datos jsonb, p_medicamento jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_actor UUID:=auth.uid();v_rol TEXT;v_med UUID;v_lote public.lotes%ROWTYPE;
 v_op RECORD;v_cantidad INTEGER;v_datos JSONB;v_numero TEXT;v_frio BOOLEAN;v_anterior JSONB;v_gtin TEXT;v_categoria TEXT;
BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=v_actor AND activo;
 IF v_actor IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ALMACEN','ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Solo Almacén puede registrar ingresos.'; END IF;
 IF p_operacion_id IS NULL OR p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Ingreso no válido.'; END IF;
 v_datos:=jsonb_build_object('ingreso',p_datos,'medicamento',p_medicamento);
 PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||p_operacion_id::text,0));
 SELECT * INTO v_op FROM public.operaciones_ingreso_lote WHERE usuario_id=v_actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_op.datos<>v_datos OR v_op.accion<>'INGRESO' THEN RAISE EXCEPTION 'La clave de envío corresponde a otro contenido.'; END IF;
  RETURN v_op.resultado;
 END IF;
 IF COALESCE(p_datos->>'cantidad','') !~ '^[0-9]+$' OR (p_datos->>'cantidad')::numeric NOT BETWEEN 1 AND 2147483647 THEN
  RAISE EXCEPTION 'La cantidad debe ser un entero positivo.'; END IF;
 v_cantidad:=(p_datos->>'cantidad')::integer;v_numero:=upper(btrim(p_datos->>'numero_lote'));
 IF v_numero IS NULL OR length(v_numero) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Ingrese un número de lote válido.'; END IF;
 IF p_datos->>'fecha_vencimiento' IS NULL OR (p_datos->>'fecha_vencimiento')::date<=CURRENT_DATE THEN
  RAISE EXCEPTION 'El vencimiento debe ser posterior a hoy.'; END IF;
 IF NULLIF(p_datos->>'fecha_fabricacion','')::date>(p_datos->>'fecha_vencimiento')::date THEN RAISE EXCEPTION 'Fabricación posterior al vencimiento.'; END IF;
 IF p_datos->>'justificacion' IS NULL OR p_datos->>'justificacion' NOT IN ('Compra','Donacion') THEN RAISE EXCEPTION 'Seleccione Compra o Donación.'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_datos) e WHERE e.key IN ('precio_compra','precio_venta') AND e.value<>'null'
  AND (jsonb_typeof(e.value)<>'number' OR e.value::numeric<0 OR e.value::numeric>99999999.99)) THEN
  RAISE EXCEPTION 'El precio debe ser un número entre cero y 99999999.99.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.areas WHERE codigo='ALMACEN' AND activo) THEN RAISE EXCEPTION 'Almacén no está habilitado.'; END IF;
 IF p_medicamento IS NOT NULL THEN
  IF jsonb_typeof(p_medicamento)<>'object' OR NULLIF(btrim(p_medicamento->>'gtin'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'nombre_comercial'),'') IS NULL OR NULLIF(btrim(p_medicamento->>'principio_activo'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'presentacion'),'') IS NULL THEN RAISE EXCEPTION 'Complete los datos del medicamento nuevo.'; END IF;
  IF COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1)<=0
   OR COALESCE((p_medicamento->>'precio_kairos')::numeric,0)<0
   OR COALESCE((p_medicamento->>'temperatura_min')::numeric,2)>COALESCE((p_medicamento->>'temperatura_max')::numeric,8) THEN
   RAISE EXCEPTION 'Revise presentación, precio y rango de temperatura del medicamento.'; END IF;
  v_gtin:=btrim(p_medicamento->>'gtin');
  v_categoria:=COALESCE(p_medicamento->>'categoria','MEDICAMENTO');
  IF v_categoria NOT IN ('MEDICAMENTO','DISPOSITIVO_MEDICO') THEN RAISE EXCEPTION 'Categoría no válida.'; END IF;
  -- Serializa también códigos equivalentes EAN-13 / GTIN-14 con cero inicial.
  PERFORM pg_advisory_xact_lock(hashtextextended('medicamento:'||CASE WHEN length(v_gtin)=14 AND left(v_gtin,1)='0' THEN substr(v_gtin,2) ELSE v_gtin END,0));
  v_med:=NULLIF(p_datos->>'medicamento_id','')::uuid;
  IF v_med IS NULL THEN
   SELECT id INTO v_med FROM public.medicamentos WHERE gtin=v_gtin
    OR (length(v_gtin)=13 AND gtin='0'||v_gtin)
    OR (length(v_gtin)=14 AND left(v_gtin,1)='0' AND gtin=substr(v_gtin,2));
  END IF;
  IF v_med IS NOT NULL THEN
   SELECT to_jsonb(m) INTO v_anterior FROM public.medicamentos m WHERE id=v_med AND activo FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no existe o está inhabilitado.'; END IF;
   IF v_anterior->>'gtin' NOT IN (v_gtin,CASE WHEN length(v_gtin)=13 THEN '0'||v_gtin WHEN length(v_gtin)=14 AND left(v_gtin,1)='0' THEN substr(v_gtin,2) ELSE v_gtin END) THEN
    RAISE EXCEPTION 'El GTIN no corresponde al medicamento seleccionado.'; END IF;
   UPDATE public.medicamentos SET
    nombre_comercial=btrim(p_medicamento->>'nombre_comercial'),principio_activo=btrim(p_medicamento->>'principio_activo'),
    presentacion=btrim(p_medicamento->>'presentacion'),laboratorio=NULLIF(btrim(p_medicamento->>'laboratorio'),''),
    cod_art=NULLIF(btrim(p_medicamento->>'cod_art'),''),registro_sanitario=NULLIF(btrim(p_medicamento->>'registro_sanitario'),''),
    unidad_presentacion=COALESCE(NULLIF(btrim(p_medicamento->>'unidad_presentacion'),''),'unidad'),
    cantidad_por_presentacion=COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1),
    requiere_cadena_frio=COALESCE((p_medicamento->>'requiere_cadena_frio')::boolean,false),
    temperatura_min=COALESCE((p_medicamento->>'temperatura_min')::numeric,2),temperatura_max=COALESCE((p_medicamento->>'temperatura_max')::numeric,8),
    precio_kairos=(p_medicamento->>'precio_kairos')::numeric,categoria=v_categoria WHERE id=v_med;
  ELSE
  INSERT INTO public.medicamentos(gtin,nombre_comercial,principio_activo,presentacion,laboratorio,cod_art,
   registro_sanitario,unidad_presentacion,cantidad_por_presentacion,requiere_cadena_frio,temperatura_min,temperatura_max,precio_kairos,categoria)
  VALUES(btrim(p_medicamento->>'gtin'),btrim(p_medicamento->>'nombre_comercial'),btrim(p_medicamento->>'principio_activo'),
   btrim(p_medicamento->>'presentacion'),NULLIF(btrim(p_medicamento->>'laboratorio'),''),NULLIF(btrim(p_medicamento->>'cod_art'),''),
   NULLIF(btrim(p_medicamento->>'registro_sanitario'),''),COALESCE(NULLIF(btrim(p_medicamento->>'unidad_presentacion'),''),'unidad'),
   COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1),COALESCE((p_medicamento->>'requiere_cadena_frio')::boolean,false),
   COALESCE((p_medicamento->>'temperatura_min')::numeric,2),COALESCE((p_medicamento->>'temperatura_max')::numeric,8),
   (p_medicamento->>'precio_kairos')::numeric,v_categoria) RETURNING id INTO v_med;
  END IF;
 ELSE v_med:=(p_datos->>'medicamento_id')::uuid;
 END IF;
 SELECT requiere_cadena_frio INTO v_frio FROM public.medicamentos WHERE id=v_med AND activo FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no existe o está inhabilitado.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(v_med::text||':'||v_numero,0));
 IF EXISTS(SELECT 1 FROM public.lotes WHERE medicamento_id=v_med AND upper(btrim(numero_lote))=v_numero) THEN
  RAISE EXCEPTION 'Este lote ya existe para el producto. Consulte Ingresos y correcciones; no registre otro ingreso.'; END IF;
 INSERT INTO public.lotes(medicamento_id,numero_lote,fecha_fabricacion,fecha_vencimiento,laboratorio,proveedor,
  precio_compra,precio_venta,num_boleta,justificacion,temperatura_recepcion,observaciones)
 VALUES(v_med,v_numero,NULLIF(p_datos->>'fecha_fabricacion','')::date,(p_datos->>'fecha_vencimiento')::date,
  NULLIF(btrim(p_datos->>'laboratorio'),''),NULLIF(btrim(p_datos->>'proveedor'),''),
  (p_datos->>'precio_compra')::numeric,(p_datos->>'precio_venta')::numeric,NULLIF(btrim(p_datos->>'num_boleta'),''),
  p_datos->>'justificacion',(p_datos->>'temperatura_recepcion')::numeric,NULLIF(btrim(p_datos->>'observaciones'),'')) RETURNING * INTO v_lote;
 INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad) VALUES(v_lote.id,'ALMACEN',v_cantidad);
 INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
  VALUES(v_lote.id,v_cantidad,v_cantidad,to_jsonb(v_lote));
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
  medicamento_id,lote_id,area_destino,cantidad,descripcion,estado_nuevo,detalles_extra)
 VALUES('INGRESO_ALMACEN',v_lote.id,'lotes',v_actor,v_med,v_lote.id,'ALMACEN',v_cantidad,
  'Ingreso completo de lote y stock en Almacén',to_jsonb(v_lote),jsonb_build_object('cantidad',v_cantidad,
  'documento',v_lote.num_boleta,'precio_compra',v_lote.precio_compra,'justificacion',v_lote.justificacion,
  'medicamento_anterior',v_anterior,'medicamento_nuevo',(SELECT to_jsonb(m) FROM public.medicamentos m WHERE id=v_med)));
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(v_actor,p_operacion_id,v_lote.id,'INGRESO',v_datos,to_jsonb(v_lote));
 RETURN to_jsonb(v_lote);
END $function$
;
COMMIT;

-- Consolidación HU-006/HU-007, 30/11/2026: consulta completa y alcance clínico.
-- HU-006/HU-007: consultas completas, páginas y alcance clínico.
-- Incremental sobre las funciones vigentes: no modifica estados, cantidades ni movimientos.
-- Almacén conserva su abastecimiento; las fichas clínicas corresponden al área,
-- Farmacia, Jefatura y Administración. Las políticas restrictivas cubren accesos directos.
BEGIN;
CREATE OR REPLACE FUNCTION public.puede_consultar_ficha_hu006(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.activo AND (
   p.rol IN ('ADMINISTRADOR','FARMACIA','JEFATURA_FARMACIA') OR (p.rol='ENFERMERIA' AND (
     EXISTS(SELECT 1 FROM unnest(COALESCE(p.areas_asignadas,'{}'::text[])) a(codigo) WHERE lower(a.codigo)=lower(btrim(p_area)))
     OR EXISTS(SELECT 1 FROM public.profile_areas pa JOIN public.areas a ON a.id=pa.area_id
       WHERE pa.profile_id=p.id AND a.activo AND lower(a.codigo)=lower(btrim(p_area)))))));
$fn$;
REVOKE ALL ON FUNCTION public.puede_consultar_ficha_hu006(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.puede_consultar_ficha_hu006(text) TO authenticated;
CREATE OR REPLACE FUNCTION public.consultar_fichas_hu006(p_area text DEFAULT NULL::text, p_estado text DEFAULT NULL::text, p_tipo_ficha text DEFAULT NULL::text, p_prioridad text DEFAULT NULL::text, p_turno text DEFAULT NULL::text, p_busqueda text DEFAULT NULL::text, p_limite integer DEFAULT 40, p_desde integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_area TEXT := NULLIF(btrim(COALESCE(p_area, '')), '');
  v_estado TEXT := NULLIF(upper(btrim(COALESCE(p_estado, ''))), '');
  v_tipo_ficha TEXT := NULLIF(upper(btrim(COALESCE(p_tipo_ficha, ''))), '');
  v_prioridad TEXT := NULLIF(upper(btrim(COALESCE(p_prioridad, ''))), '');
  v_turno TEXT := NULLIF(upper(btrim(COALESCE(p_turno, ''))), '');
  v_busqueda TEXT := NULLIF(btrim(COALESCE(p_busqueda, '')), '');
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 40), 1), 300);
  v_resultado JSONB;
  v_desde INTEGER := GREATEST(COALESCE(p_desde,0),0);
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','FARMACIA','JEFATURA_FARMACIA','ENFERMERIA') THEN
    RAISE EXCEPTION 'Sin permiso para consultar pedidos clínicos.' USING ERRCODE='42501'; END IF;
  IF upper(COALESCE(v_area,''))='TODAS' THEN v_area:=NULL; END IF;
  IF v_area IS NOT NULL THEN
    SELECT codigo INTO v_area FROM public.areas WHERE lower(codigo)=lower(v_area);
    IF NOT FOUND THEN RAISE EXCEPTION 'El área solicitada no existe.' USING ERRCODE='22023'; END IF;
    IF NOT public.puede_consultar_ficha_hu006(v_area) THEN
      RAISE EXCEPTION 'No tienes permiso para consultar pedidos de esa área.' USING ERRCODE='42501'; END IF;
  END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ),
  fichas_contexto AS (
    SELECT
      d.*,
      COALESCE(a.nombre, d.area_origen) AS area_nombre,
      COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
      COALESCE(d.solicitud_datos #>> '{confirmacion_kit,kit_nombre}',k.nombre) AS kit_nombre,
      ps.nombre AS solicitado_por_nombre,
      pp.nombre AS preparado_por_nombre,
      pe.nombre AS entregado_por_nombre,
      pa.nombre AS anulado_por_nombre
    FROM public.dispensaciones d
    LEFT JOIN public.areas a ON a.codigo = d.area_origen
    LEFT JOIN public.kits k ON k.id = d.kit_id
    LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
    LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
    LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
    LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
    WHERE public.puede_consultar_ficha_hu006(d.area_origen)
      AND (v_area IS NULL OR d.area_origen=v_area)
  ), fichas_filtradas AS (
    SELECT d.* FROM fichas_contexto d
    WHERE true
      AND (v_estado IS NULL OR v_estado = 'TODOS' OR d.estado = v_estado)
      AND (v_tipo_ficha IS NULL OR v_tipo_ficha = 'TODOS' OR d.tipo_ficha = v_tipo_ficha)
      AND (v_prioridad IS NULL OR v_prioridad = 'TODAS' OR d.prioridad = v_prioridad)
      AND (v_turno IS NULL OR v_turno = 'TODOS' OR d.turno = v_turno)
      AND (
        v_busqueda IS NULL
        OR COALESCE(d.numero_ficha, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.paciente_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.madre_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recien_nacido_apellidos, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.doctor_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recibido_por, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.diagnostico_motivo, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.kit_nombre, '') ILIKE '%' || v_busqueda || '%'
      )
  ), pagina AS (
    SELECT * FROM fichas_filtradas ORDER BY fecha_creacion DESC,id DESC LIMIT v_limite OFFSET v_desde
  )
  SELECT jsonb_build_object('fichas', COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'numero_ficha', f.numero_ficha,
        'tipo', f.tipo,
        'tipo_ficha', f.tipo_ficha,
        'kit_id', f.kit_id,
        'kit_nombre', f.kit_nombre,
        'area_origen', f.area_origen,
        'area_nombre', f.area_nombre,
        'area_tema_color', f.area_tema_color,
        'turno', f.turno,
        'prioridad', f.prioridad,
        'estado', f.estado,
        'tipo_atencion', f.tipo_atencion,
        'financiamiento_id', f.financiamiento_id,
        'financiamiento_nombre_aplicado', f.financiamiento_nombre_aplicado,
        'doctor_id', f.doctor_id,
        'doctor_nombre', f.doctor_nombre,
        'receptor_id', f.receptor_id,
        'recibido_por', f.recibido_por,
        'paciente_nombre', f.paciente_nombre,
        'procedencia', f.procedencia,
        'procedencia_detalle', f.procedencia_detalle,
        'diagnostico_motivo', f.diagnostico_motivo,
        'madre_nombre', f.madre_nombre,
        'habitacion', f.habitacion,
        'recien_nacido_apellidos', f.recien_nacido_apellidos,
        'tipo_parto', f.tipo_parto,
        'observaciones', f.observaciones,
        'notas_farmacia', f.notas_farmacia,
        'observacion_entrega', f.observacion_entrega,
        'solicitado_por', f.solicitado_por,
        'solicitado_por_nombre', f.solicitado_por_nombre,
        'preparado_por', f.preparado_por,
        'preparado_por_nombre', f.preparado_por_nombre,
        'entregado_por', f.entregado_por,
        'entregado_por_nombre', f.entregado_por_nombre,
        'anulado_por', f.anulado_por,
        'anulado_por_nombre', f.anulado_por_nombre,
        'motivo_anulacion', f.motivo_anulacion,
        'fecha_creacion', f.fecha_creacion,
        'fecha_preparacion', f.fecha_preparacion,
        'fecha_listo_recojo', f.fecha_listo_recojo,
        'fecha_entrega', f.fecha_entrega,
        'fecha_anulacion', f.fecha_anulacion,
        'updated_at', f.updated_at,
        'items', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', di.id,
              'medicamento_id', di.medicamento_id,
              'nombre_comercial', m.nombre_comercial,
              'principio_activo', m.principio_activo,
              'presentacion', m.presentacion,
              'laboratorio', m.laboratorio,
              'unidad', m.unidad_presentacion,
              'categoria_item', di.categoria_item,
              'cantidad_solicitada', di.cantidad_solicitada,
              'cantidad_entregada', di.cantidad_entregada,
              'observacion_item', di.observacion_item,
              'origen_kit', di.origen_kit,
          'kit_origen_id', di.kit_origen_id,
              'precio_kairos_aplicado', di.precio_kairos_aplicado,
              'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
              'precio_unitario_aplicado', di.precio_unitario_aplicado,
              'costo_unitario_aplicado', di.costo_unitario_aplicado,
              'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0)
            )
            ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
          )
          FROM public.dispensacion_items di
          JOIN public.medicamentos m ON m.id = di.medicamento_id
          LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
          WHERE di.dispensacion_id = f.id
        ), '[]'::JSONB)
      )
      ORDER BY f.fecha_creacion DESC, f.id DESC
    ),
    '[]'::JSONB
  ), 'total',(SELECT count(*) FROM fichas_filtradas),
    'resumen',jsonb_build_object('ACTIVAS_URGENTES',(SELECT count(*) FROM fichas_contexto WHERE prioridad='URGENTE' AND estado IN ('SOLICITADO','EN_PREPARACION','LISTO_PARA_RECOJO')),'TODOS',(SELECT count(*) FROM fichas_contexto),'SOLICITADO',(SELECT count(*) FROM fichas_contexto WHERE estado='SOLICITADO'),'EN_PREPARACION',(SELECT count(*) FROM fichas_contexto WHERE estado='EN_PREPARACION'),'LISTO_PARA_RECOJO',(SELECT count(*) FROM fichas_contexto WHERE estado='LISTO_PARA_RECOJO'),'ENTREGADO',(SELECT count(*) FROM fichas_contexto WHERE estado='ENTREGADO'),'CANCELADO',(SELECT count(*) FROM fichas_contexto WHERE estado='CANCELADO')), 'desde',v_desde,'limite',v_limite) INTO v_resultado
  FROM pagina f;

  RETURN v_resultado;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.obtener_detalle_ficha_hu007(p_ficha_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_ficha RECORD;
  v_items JSONB;
  v_historial JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','FARMACIA','JEFATURA_FARMACIA','ENFERMERIA') THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el detalle de la ficha.' USING ERRCODE = '42501';
  END IF;

  IF p_ficha_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de ficha inválido.';
  END IF;

  SELECT
    d.*,
    COALESCE(a.nombre, d.area_origen) AS area_nombre,
    COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
    COALESCE(d.solicitud_datos #>> '{confirmacion_kit,kit_nombre}',k.nombre) AS kit_nombre,
    ps.nombre AS solicitado_por_nombre,
    pp.nombre AS preparado_por_nombre,
    pe.nombre AS entregado_por_nombre,
    pa.nombre AS anulado_por_nombre
  INTO v_ficha
  FROM public.dispensaciones d
  LEFT JOIN public.areas a ON a.codigo = d.area_origen
  LEFT JOIN public.kits k ON k.id = d.kit_id
  LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
  LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
  LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
  LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
  WHERE d.id = p_ficha_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La ficha solicitada no existe.';
  END IF;

  IF NOT public.puede_consultar_ficha_hu006(v_ficha.area_origen) THEN
    RAISE EXCEPTION 'No tienes permiso para ver esta ficha.' USING ERRCODE='42501'; END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ), stock_almacen AS (
    SELECT l.medicamento_id, COALESCE(SUM(s.cantidad),0)::integer AS almacen_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id=s.lote_id
    WHERE s.area_codigo='ALMACEN' AND s.cantidad>0
      AND l.activo=true AND l.fecha_vencimiento>=CURRENT_DATE
    GROUP BY l.medicamento_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', di.id,
        'medicamento_id', di.medicamento_id,
        'nombre_comercial', m.nombre_comercial,
        'principio_activo', m.principio_activo,
        'presentacion', m.presentacion,
        'laboratorio', m.laboratorio,
        'unidad', m.unidad_presentacion,
        'categoria_item', di.categoria_item,
        'cantidad_solicitada', di.cantidad_solicitada,
        'cantidad_entregada', di.cantidad_entregada,
        'observacion_item', di.observacion_item,
        'origen_kit', di.origen_kit,
          'kit_origen_id', di.kit_origen_id,
        'precio_kairos_aplicado', di.precio_kairos_aplicado,
        'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
        'precio_unitario_aplicado', di.precio_unitario_aplicado,
        'costo_unitario_aplicado', di.costo_unitario_aplicado,
        'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0),
        'almacen_disponible', COALESCE(sa.almacen_disponible, 0),
        'lotes_despachados', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', dil.id,
              'lote_id', dil.lote_id,
              'numero_lote', l.numero_lote,
              'fecha_vencimiento', l.fecha_vencimiento,
              'cantidad', dil.cantidad,
              'cantidad_reingresada', dil.cantidad_reingresada,
              'costo_compra_lote', dil.costo_compra_lote,
              'precio_venta_lote', dil.precio_venta_lote,
              'created_at', dil.created_at,
              'reingresado_at', dil.reingresado_at
            )
            ORDER BY l.fecha_vencimiento ASC, dil.created_at ASC
          )
          FROM public.dispensacion_item_lotes dil
          JOIN public.lotes l ON l.id = dil.lote_id
          WHERE dil.dispensacion_item_id = di.id
        ), '[]'::JSONB)
      )
      ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
    ),
    '[]'::JSONB
  ) INTO v_items
  FROM public.dispensacion_items di
  JOIN public.medicamentos m ON m.id = di.medicamento_id
  LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
  LEFT JOIN stock_almacen sa ON sa.medicamento_id = di.medicamento_id
  WHERE di.dispensacion_id = p_ficha_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'tipo_evento', a.tipo_evento,
        'fecha_evento', a.fecha,
        'usuario_id', a.usuario_id,
        'usuario_nombre', COALESCE(u.nombre, 'Sistema'),
        'usuario_rol', u.rol,
        'area_origen', a.area_origen,
        'area_destino', a.area_destino,
        'medicamento_id', a.medicamento_id,
        'medicamento_nombre', m.nombre_comercial,
        'lote_id', a.lote_id,
        'numero_lote', l.numero_lote,
        'cantidad', a.cantidad,
        'descripcion', a.descripcion,
        'detalles_extra', a.detalles_extra
      )
      ORDER BY a.fecha ASC, a.id ASC
    ),
    '[]'::JSONB
  ) INTO v_historial
  FROM public.auditoria_trazabilidad a
  LEFT JOIN public.profiles u ON u.id = a.usuario_id
  LEFT JOIN public.medicamentos m ON m.id = a.medicamento_id
  LEFT JOIN public.lotes l ON l.id = a.lote_id
  WHERE (a.tabla_referencia = 'dispensaciones' AND a.entidad_referencia_id = p_ficha_id)
     OR (a.detalles_extra->>'ficha_id' = p_ficha_id::text);

  RETURN jsonb_build_object(
    'id', v_ficha.id,
    'numero_ficha', v_ficha.numero_ficha,
    'tipo', v_ficha.tipo,
    'tipo_ficha', v_ficha.tipo_ficha,
    'kit_id', v_ficha.kit_id,
    'confirmacion_kit', v_ficha.solicitud_datos->'confirmacion_kit',
    'kit_nombre', v_ficha.kit_nombre,
    'area_origen', v_ficha.area_origen,
    'area_nombre', v_ficha.area_nombre,
    'area_tema_color', v_ficha.area_tema_color,
    'turno', v_ficha.turno,
    'prioridad', v_ficha.prioridad,
    'estado', v_ficha.estado,
    'tipo_atencion', v_ficha.tipo_atencion,
    'financiamiento_id', v_ficha.financiamiento_id,
    'financiamiento_nombre_aplicado', v_ficha.financiamiento_nombre_aplicado,
    'doctor_id', v_ficha.doctor_id,
    'doctor_nombre', v_ficha.doctor_nombre,
    'receptor_id', v_ficha.receptor_id,
    'recibido_por', v_ficha.recibido_por,
    'paciente_nombre', v_ficha.paciente_nombre,
    'procedencia', v_ficha.procedencia,
    'procedencia_detalle', v_ficha.procedencia_detalle,
    'diagnostico_motivo', v_ficha.diagnostico_motivo,
    'madre_nombre', v_ficha.madre_nombre,
    'habitacion', v_ficha.habitacion,
    'recien_nacido_apellidos', v_ficha.recien_nacido_apellidos,
    'tipo_parto', v_ficha.tipo_parto,
    'observaciones', v_ficha.observaciones,
    'notas_farmacia', v_ficha.notas_farmacia,
    'observacion_entrega', v_ficha.observacion_entrega,
    'solicitado_por', v_ficha.solicitado_por,
    'solicitado_por_nombre', v_ficha.solicitado_por_nombre,
    'preparado_por', v_ficha.preparado_por,
    'preparado_por_nombre', v_ficha.preparado_por_nombre,
    'entregado_por', v_ficha.entregado_por,
    'entregado_por_nombre', v_ficha.entregado_por_nombre,
    'anulado_por', v_ficha.anulado_por,
    'anulado_por_nombre', v_ficha.anulado_por_nombre,
    'motivo_anulacion', v_ficha.motivo_anulacion,
    'fecha_creacion', v_ficha.fecha_creacion,
    'fecha_preparacion', v_ficha.fecha_preparacion,
    'fecha_listo_recojo', v_ficha.fecha_listo_recojo,
    'fecha_entrega', v_ficha.fecha_entrega,
    'fecha_anulacion', v_ficha.fecha_anulacion,
    'updated_at', v_ficha.updated_at,
    'items', v_items,
    'historial', v_historial
  );
END;
$function$
;
CREATE OR REPLACE FUNCTION public.listar_fichas_hu006(p_area text DEFAULT NULL,p_estado text DEFAULT NULL,
 p_tipo_ficha text DEFAULT NULL,p_prioridad text DEFAULT NULL,p_turno text DEFAULT NULL,p_busqueda text DEFAULT NULL,p_limite integer DEFAULT 80)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT public.consultar_fichas_hu006(p_area,p_estado,p_tipo_ficha,p_prioridad,p_turno,p_busqueda,p_limite,0)->'fichas';
$fn$;
CREATE OR REPLACE FUNCTION public.listar_fichas_recientes_hu003(p_area text DEFAULT NULL,p_limite integer DEFAULT 30)
-- Conservar SETOF jsonb para clientes existentes; no cambiar el contrato de HU-003.
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT jsonb_array_elements(public.consultar_fichas_hu006(p_area,NULL,NULL,NULL,NULL,NULL,p_limite,0)->'fichas');
$fn$;
REVOKE ALL ON FUNCTION public.consultar_fichas_hu006(text,text,text,text,text,text,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_fichas_hu006(text,text,text,text,text,text,integer,integer) TO authenticated;
DROP POLICY IF EXISTS hu006_alcance_clinico ON public.dispensaciones;
CREATE POLICY hu006_alcance_clinico ON public.dispensaciones AS RESTRICTIVE FOR SELECT TO authenticated USING (public.puede_consultar_ficha_hu006(area_origen));
DROP POLICY IF EXISTS hu006_alcance_clinico ON public.dispensacion_items;
CREATE POLICY hu006_alcance_clinico ON public.dispensacion_items AS RESTRICTIVE FOR SELECT TO authenticated USING (EXISTS(SELECT 1 FROM public.dispensaciones d WHERE d.id=dispensacion_items.dispensacion_id AND public.puede_consultar_ficha_hu006(d.area_origen)));
DROP POLICY IF EXISTS hu006_alcance_clinico ON public.dispensacion_item_lotes;
CREATE POLICY hu006_alcance_clinico ON public.dispensacion_item_lotes AS RESTRICTIVE FOR SELECT TO authenticated USING (EXISTS(SELECT 1 FROM public.dispensaciones d WHERE d.id=dispensacion_item_lotes.dispensacion_id AND public.puede_consultar_ficha_hu006(d.area_origen)));
DROP POLICY IF EXISTS hu007_auditoria_clinica ON public.auditoria_trazabilidad;
CREATE POLICY hu007_auditoria_clinica ON public.auditoria_trazabilidad AS RESTRICTIVE FOR SELECT TO authenticated USING (
 CASE WHEN tabla_referencia='dispensaciones' THEN EXISTS(SELECT 1 FROM public.dispensaciones d
   WHERE d.id=entidad_referencia_id AND public.puede_consultar_ficha_hu006(d.area_origen))
 WHEN detalles_extra ? 'ficha_id' THEN EXISTS(SELECT 1 FROM public.dispensaciones d
   WHERE d.id::text=detalles_extra->>'ficha_id' AND public.puede_consultar_ficha_hu006(d.area_origen))
 ELSE true END);
NOTIFY pgrst,'reload schema';
COMMIT;


-- HU-006: fechas de creación inclusivas, calendario de Perú; conserva permisos y firmas previas.
BEGIN;
CREATE OR REPLACE FUNCTION public.consultar_fichas_por_fecha_hu006(p_area text DEFAULT NULL::text, p_estado text DEFAULT NULL::text, p_tipo_ficha text DEFAULT NULL::text, p_prioridad text DEFAULT NULL::text, p_turno text DEFAULT NULL::text, p_busqueda text DEFAULT NULL::text, p_limite integer DEFAULT 40, p_desde integer DEFAULT 0, p_fecha_inicio date DEFAULT NULL, p_fecha_fin date DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_area TEXT := NULLIF(btrim(COALESCE(p_area, '')), '');
  v_estado TEXT := NULLIF(upper(btrim(COALESCE(p_estado, ''))), '');
  v_tipo_ficha TEXT := NULLIF(upper(btrim(COALESCE(p_tipo_ficha, ''))), '');
  v_prioridad TEXT := NULLIF(upper(btrim(COALESCE(p_prioridad, ''))), '');
  v_turno TEXT := NULLIF(upper(btrim(COALESCE(p_turno, ''))), '');
  v_busqueda TEXT := NULLIF(btrim(COALESCE(p_busqueda, '')), '');
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 40), 1), 300);
  v_resultado JSONB;
  v_desde INTEGER := GREATEST(COALESCE(p_desde,0),0);
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','FARMACIA','JEFATURA_FARMACIA','ENFERMERIA') THEN
    RAISE EXCEPTION 'Sin permiso para consultar pedidos clínicos.' USING ERRCODE='42501'; END IF;
  IF upper(COALESCE(v_area,''))='TODAS' THEN v_area:=NULL; END IF;
  IF v_area IS NOT NULL THEN
    SELECT codigo INTO v_area FROM public.areas WHERE lower(codigo)=lower(v_area);
    IF NOT FOUND THEN RAISE EXCEPTION 'El área solicitada no existe.' USING ERRCODE='22023'; END IF;
    IF NOT public.puede_consultar_ficha_hu006(v_area) THEN
      RAISE EXCEPTION 'No tienes permiso para consultar pedidos de esa área.' USING ERRCODE='42501'; END IF;
  END IF;

  IF p_fecha_inicio IS NOT NULL AND p_fecha_fin IS NOT NULL AND p_fecha_inicio > p_fecha_fin THEN
    RAISE EXCEPTION 'La fecha de inicio no puede ser posterior a la fecha de fin.' USING ERRCODE='22023';
  END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ),
  fichas_contexto AS (
    SELECT
      d.*,
      COALESCE(a.nombre, d.area_origen) AS area_nombre,
      COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
      COALESCE(d.solicitud_datos #>> '{confirmacion_kit,kit_nombre}',k.nombre) AS kit_nombre,
      ps.nombre AS solicitado_por_nombre,
      pp.nombre AS preparado_por_nombre,
      pe.nombre AS entregado_por_nombre,
      pa.nombre AS anulado_por_nombre
    FROM public.dispensaciones d
    LEFT JOIN public.areas a ON a.codigo = d.area_origen
    LEFT JOIN public.kits k ON k.id = d.kit_id
    LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
    LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
    LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
    LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
    WHERE public.puede_consultar_ficha_hu006(d.area_origen)
      AND (v_area IS NULL OR d.area_origen=v_area)
  ), fichas_filtradas AS (
    SELECT d.* FROM fichas_contexto d
    WHERE (p_fecha_inicio IS NULL OR d.fecha_creacion >= (p_fecha_inicio::timestamp AT TIME ZONE 'America/Lima'))
      AND (p_fecha_fin IS NULL OR d.fecha_creacion < ((p_fecha_fin + 1)::timestamp AT TIME ZONE 'America/Lima'))
      AND (v_estado IS NULL OR v_estado = 'TODOS' OR d.estado = v_estado)
      AND (v_tipo_ficha IS NULL OR v_tipo_ficha = 'TODOS' OR d.tipo_ficha = v_tipo_ficha)
      AND (v_prioridad IS NULL OR v_prioridad = 'TODAS' OR d.prioridad = v_prioridad)
      AND (v_turno IS NULL OR v_turno = 'TODOS' OR d.turno = v_turno)
      AND (
        v_busqueda IS NULL
        OR COALESCE(d.numero_ficha, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.paciente_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.madre_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recien_nacido_apellidos, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.doctor_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recibido_por, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.diagnostico_motivo, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.kit_nombre, '') ILIKE '%' || v_busqueda || '%'
      )
  ), pagina AS (
    SELECT * FROM fichas_filtradas ORDER BY fecha_creacion DESC,id DESC LIMIT v_limite OFFSET v_desde
  )
  SELECT jsonb_build_object('fichas', COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'numero_ficha', f.numero_ficha,
        'tipo', f.tipo,
        'tipo_ficha', f.tipo_ficha,
        'kit_id', f.kit_id,
        'kit_nombre', f.kit_nombre,
        'area_origen', f.area_origen,
        'area_nombre', f.area_nombre,
        'area_tema_color', f.area_tema_color,
        'turno', f.turno,
        'prioridad', f.prioridad,
        'estado', f.estado,
        'tipo_atencion', f.tipo_atencion,
        'financiamiento_id', f.financiamiento_id,
        'financiamiento_nombre_aplicado', f.financiamiento_nombre_aplicado,
        'doctor_id', f.doctor_id,
        'doctor_nombre', f.doctor_nombre,
        'receptor_id', f.receptor_id,
        'recibido_por', f.recibido_por,
        'paciente_nombre', f.paciente_nombre,
        'procedencia', f.procedencia,
        'procedencia_detalle', f.procedencia_detalle,
        'diagnostico_motivo', f.diagnostico_motivo,
        'madre_nombre', f.madre_nombre,
        'habitacion', f.habitacion,
        'recien_nacido_apellidos', f.recien_nacido_apellidos,
        'tipo_parto', f.tipo_parto,
        'observaciones', f.observaciones,
        'notas_farmacia', f.notas_farmacia,
        'observacion_entrega', f.observacion_entrega,
        'solicitado_por', f.solicitado_por,
        'solicitado_por_nombre', f.solicitado_por_nombre,
        'preparado_por', f.preparado_por,
        'preparado_por_nombre', f.preparado_por_nombre,
        'entregado_por', f.entregado_por,
        'entregado_por_nombre', f.entregado_por_nombre,
        'anulado_por', f.anulado_por,
        'anulado_por_nombre', f.anulado_por_nombre,
        'motivo_anulacion', f.motivo_anulacion,
        'fecha_creacion', f.fecha_creacion,
        'fecha_preparacion', f.fecha_preparacion,
        'fecha_listo_recojo', f.fecha_listo_recojo,
        'fecha_entrega', f.fecha_entrega,
        'fecha_anulacion', f.fecha_anulacion,
        'updated_at', f.updated_at,
        'items', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', di.id,
              'medicamento_id', di.medicamento_id,
              'nombre_comercial', m.nombre_comercial,
              'principio_activo', m.principio_activo,
              'presentacion', m.presentacion,
              'laboratorio', m.laboratorio,
              'unidad', m.unidad_presentacion,
              'categoria_item', di.categoria_item,
              'cantidad_solicitada', di.cantidad_solicitada,
              'cantidad_entregada', di.cantidad_entregada,
              'observacion_item', di.observacion_item,
              'origen_kit', di.origen_kit,
          'kit_origen_id', di.kit_origen_id,
              'precio_kairos_aplicado', di.precio_kairos_aplicado,
              'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
              'precio_unitario_aplicado', di.precio_unitario_aplicado,
              'costo_unitario_aplicado', di.costo_unitario_aplicado,
              'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0)
            )
            ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
          )
          FROM public.dispensacion_items di
          JOIN public.medicamentos m ON m.id = di.medicamento_id
          LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
          WHERE di.dispensacion_id = f.id
        ), '[]'::JSONB)
      )
      ORDER BY f.fecha_creacion DESC, f.id DESC
    ),
    '[]'::JSONB
  ), 'total',(SELECT count(*) FROM fichas_filtradas),
    'resumen',jsonb_build_object('ACTIVAS_URGENTES',(SELECT count(*) FROM fichas_contexto WHERE prioridad='URGENTE' AND estado IN ('SOLICITADO','EN_PREPARACION','LISTO_PARA_RECOJO')),'TODOS',(SELECT count(*) FROM fichas_contexto),'SOLICITADO',(SELECT count(*) FROM fichas_contexto WHERE estado='SOLICITADO'),'EN_PREPARACION',(SELECT count(*) FROM fichas_contexto WHERE estado='EN_PREPARACION'),'LISTO_PARA_RECOJO',(SELECT count(*) FROM fichas_contexto WHERE estado='LISTO_PARA_RECOJO'),'ENTREGADO',(SELECT count(*) FROM fichas_contexto WHERE estado='ENTREGADO'),'CANCELADO',(SELECT count(*) FROM fichas_contexto WHERE estado='CANCELADO')), 'desde',v_desde,'limite',v_limite) INTO v_resultado
  FROM pagina f;

  RETURN v_resultado;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.consultar_fichas_hu006(p_area text DEFAULT NULL, p_estado text DEFAULT NULL,
 p_tipo_ficha text DEFAULT NULL, p_prioridad text DEFAULT NULL, p_turno text DEFAULT NULL, p_busqueda text DEFAULT NULL,
 p_limite integer DEFAULT 40, p_desde integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT public.consultar_fichas_por_fecha_hu006(p_area,p_estado,p_tipo_ficha,p_prioridad,p_turno,p_busqueda,p_limite,p_desde,NULL,NULL);
$fn$;
REVOKE ALL ON FUNCTION public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Consolidación: migracion_hu008_hu011_preparacion_stock_2026_11_30.sql
-- Acuerdo 30/11: salida FEFO al marcar listo, recepción sin segundo descuento,
-- cancelación de listo con existencia física confirmada; recibido queda cerrado.
BEGIN;
CREATE TABLE public.operaciones_atencion_ficha(
 operacion_id uuid PRIMARY KEY, ficha_id uuid NOT NULL REFERENCES public.dispensaciones(id),
 usuario_id uuid NOT NULL REFERENCES public.profiles(id), accion text NOT NULL, datos jsonb NOT NULL,
 creado_en timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.operaciones_atencion_ficha ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.operaciones_atencion_ficha FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.operaciones_atencion_ficha TO service_role;
-- Todas las escrituras de la app usan RPC SECURITY DEFINER; impedir saltarse la transacción.
REVOKE INSERT,UPDATE,DELETE ON public.dispensaciones,public.dispensacion_items,public.dispensacion_item_lotes FROM authenticated,anon;
CREATE OR REPLACE FUNCTION public.procesar_atencion_ficha_hu008(
 p_operacion_id uuid,p_ficha_id uuid,p_accion text,p_items jsonb DEFAULT '[]',p_notas text DEFAULT NULL,
 p_motivo text DEFAULT NULL,p_receptor_id uuid DEFAULT NULL,p_recibido_por text DEFAULT NULL,
 p_confirmar_existencia boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT := public.sitra_rol_actual();
  v_accion TEXT := upper(btrim(COALESCE(p_accion, '')));
  v_notas TEXT := NULLIF(btrim(COALESCE(p_notas, '')), '');
  v_motivo TEXT := NULLIF(btrim(COALESCE(p_motivo, '')), '');
  v_ficha public.dispensaciones%ROWTYPE;
  v_estado_anterior TEXT;
  v_item_json JSONB;
  v_item_id UUID;
  v_med_id UUID;
  v_cant_entregada INTEGER;
  v_obs_item TEXT;
  v_item_row RECORD;
  v_stock_disp INTEGER;
  v_total_entregado INTEGER := 0;
  v_total_solicitado INTEGER := 0;
  v_receptor_id UUID;
  v_recibido_por TEXT;
  v_receptor public.profiles%ROWTYPE;
  v_restante INTEGER;
  v_tomar INTEGER;
  v_costo_acumulado NUMERIC(14, 4);
  v_stock_lote RECORD;
  v_lote_desp RECORD;
  v_devolver INTEGER;
  v_unidades_reingresadas INTEGER := 0;
  v_lotes_afectados INTEGER := 0;
  v_operacion public.operaciones_atencion_ficha%ROWTYPE;
  v_datos jsonb;
  v_ids uuid[]:='{}';
  v_resultado jsonb;
BEGIN
 IF v_usuario IS NULL OR v_rol IS NULL OR v_rol NOT IN('ADMINISTRADOR','FARMACIA','ENFERMERIA') THEN
  RAISE EXCEPTION 'Sin permiso para operar este pedido.' USING ERRCODE='42501'; END IF;
 IF p_operacion_id IS NULL OR p_ficha_id IS NULL THEN RAISE EXCEPTION 'Falta identificar la operación y el pedido.' USING ERRCODE='22023'; END IF;
 IF v_accion NOT IN('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO','CONFIRMAR_ENTREGA','ANULAR_FICHA') THEN
  RAISE EXCEPTION 'Usa Iniciar preparación o Marcar listo para recojo; no se guarda un avance separado.' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(700812,hashtext(p_operacion_id::text));
 PERFORM pg_advisory_xact_lock(700811,hashtext(p_ficha_id::text));
 SELECT * INTO STRICT v_ficha FROM public.dispensaciones WHERE id=p_ficha_id FOR UPDATE;
 IF NOT public.puede_consultar_ficha_hu006(v_ficha.area_origen) THEN RAISE EXCEPTION 'Pedido de un área no autorizada.' USING ERRCODE='42501'; END IF;
 v_datos:=jsonb_build_object('items',coalesce(p_items,'[]'),'notas',v_notas,'motivo',v_motivo,
   'receptor_id',p_receptor_id,'existencia',coalesce(p_confirmar_existencia,false));
 SELECT * INTO v_operacion FROM public.operaciones_atencion_ficha WHERE operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_operacion.ficha_id<>p_ficha_id OR v_operacion.usuario_id<>v_usuario OR v_operacion.accion<>v_accion OR v_operacion.datos<>v_datos THEN
   RAISE EXCEPTION 'El identificador ya corresponde a otra operación. Actualiza el pedido.' USING ERRCODE='40001'; END IF;
  RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
 END IF;
 IF v_ficha.estado IN('ENTREGADO','CANCELADO') THEN RAISE EXCEPTION 'El pedido está cerrado; solo permite consulta.' USING ERRCODE='22023'; END IF;
 v_estado_anterior:=v_ficha.estado;
 IF v_accion IN('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO') AND v_rol NOT IN('FARMACIA','ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Solo Farmacia puede preparar este pedido.' USING ERRCODE='42501'; END IF;
 IF v_accion='INICIAR_PREPARACION' THEN
  IF v_ficha.estado NOT IN('SOLICITADO','EN_PREPARACION') THEN RAISE EXCEPTION 'Este pedido ya está listo.'; END IF;
  IF v_ficha.estado='SOLICITADO' THEN
   UPDATE public.dispensacion_items SET cantidad_entregada=cantidad_solicitada WHERE dispensacion_id=p_ficha_id;
   UPDATE public.dispensaciones SET estado='EN_PREPARACION',preparado_por=v_usuario,fecha_preparacion=now(),updated_at=now() WHERE id=p_ficha_id;
  END IF;
 ELSIF v_accion='MARCAR_LISTO_RECOJO' THEN
  IF v_ficha.estado NOT IN('EN_PREPARACION','LISTO_PARA_RECOJO') OR EXISTS(SELECT 1 FROM public.dispensacion_item_lotes WHERE dispensacion_id=p_ficha_id) THEN
   RAISE EXCEPTION 'Inicia la preparación antes de marcar listo. Un pedido listo no permite editar cantidades.'; END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_items)<>(SELECT count(*) FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id) THEN
   RAISE EXCEPTION 'Revisa todos los productos del pedido antes de marcar listo.'; END IF;
  FOR v_item_json IN SELECT value FROM jsonb_array_elements(p_items) LOOP
   v_item_id:=nullif(v_item_json->>'item_id','')::uuid;
   IF v_item_id IS NULL OR v_item_id=ANY(v_ids) THEN RAISE EXCEPTION 'Producto duplicado o sin identificar.'; END IF;
   v_ids:=array_append(v_ids,v_item_id);
   SELECT * INTO STRICT v_item_row FROM public.dispensacion_items WHERE id=v_item_id AND dispensacion_id=p_ficha_id FOR UPDATE;
   v_cant_entregada:=(v_item_json->>'cantidad_entregada')::integer;
   v_obs_item:=nullif(btrim(v_item_json->>'observacion_item'),'');
   IF v_cant_entregada IS NULL OR v_cant_entregada<0 THEN RAISE EXCEPTION 'La cantidad a preparar no puede ser negativa.'; END IF;
   IF v_cant_entregada<>v_item_row.cantidad_solicitada AND v_obs_item IS NULL THEN
    RAISE EXCEPTION 'Cada cantidad distinta de lo solicitado requiere una observación en ese producto.'; END IF;
   IF length(v_obs_item)>500 THEN RAISE EXCEPTION 'La observación admite hasta 500 caracteres.'; END IF;
   UPDATE public.dispensacion_items SET cantidad_entregada=v_cant_entregada,observacion_item=v_obs_item WHERE id=v_item_id;
  END LOOP;
  -- Orden común de bloqueo para dos pedidos que compiten por los mismos lotes.
  PERFORM s.id FROM public.inventario_stock s JOIN public.lotes l ON l.id=s.lote_id
   WHERE s.area_codigo='FARMACIA' AND l.medicamento_id IN(SELECT medicamento_id FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id)
   ORDER BY s.lote_id FOR UPDATE OF s;
    -- Recorrer ítems, verificar totales y ejecutar descuento único FEFO por lote en FARMACIA
    FOR v_item_row IN
      SELECT
        di.*,
        m.nombre_comercial,
        m.precio_kairos
      FROM public.dispensacion_items di
      JOIN public.medicamentos m ON m.id = di.medicamento_id
      WHERE di.dispensacion_id = p_ficha_id
      ORDER BY di.id ASC
      FOR UPDATE OF di
    LOOP
      v_total_solicitado := v_total_solicitado + v_item_row.cantidad_solicitada;
      v_total_entregado := v_total_entregado + v_item_row.cantidad_entregada;

      IF v_item_row.cantidad_entregada <> v_item_row.cantidad_solicitada
         AND NULLIF(btrim(COALESCE(v_item_row.observacion_item, '')), '') IS NULL THEN
        RAISE EXCEPTION 'El ítem "%" tiene entrega parcial (% de % solicitados). Debe contar con observación justificativa.',
          v_item_row.nombre_comercial, v_item_row.cantidad_entregada, v_item_row.cantidad_solicitada;
      END IF;

      IF v_item_row.cantidad_entregada > 0 THEN
        v_restante := v_item_row.cantidad_entregada;
        v_costo_acumulado := 0;

        FOR v_stock_lote IN
          SELECT
            s.id AS stock_id,
            s.lote_id,
            s.cantidad AS cantidad_actual,
            l.numero_lote,
            l.fecha_vencimiento,
            COALESCE(l.precio_compra, 0) AS costo_lote,
            COALESCE(l.precio_venta, v_item_row.precio_unitario_aplicado, v_item_row.precio_kairos, 0) AS precio_lote
          FROM public.inventario_stock s
          JOIN public.lotes l ON l.id = s.lote_id
          WHERE l.medicamento_id = v_item_row.medicamento_id
            AND s.area_codigo = 'FARMACIA'
            AND s.cantidad > 0
            AND l.activo = true
            AND l.fecha_vencimiento >= CURRENT_DATE
          ORDER BY l.fecha_vencimiento ASC, l.created_at ASC, l.id ASC
          FOR UPDATE OF s
        LOOP
          EXIT WHEN v_restante <= 0;

          v_tomar := LEAST(v_restante, v_stock_lote.cantidad_actual);

          UPDATE public.inventario_stock
             SET cantidad = cantidad - v_tomar,
                 updated_at = now()
           WHERE id = v_stock_lote.stock_id;

          INSERT INTO public.dispensacion_item_lotes(
            dispensacion_id,
            dispensacion_item_id,
            medicamento_id,
            lote_id,
            cantidad,
            cantidad_reingresada,
            costo_compra_lote,
            precio_venta_lote
          ) VALUES (
            p_ficha_id,
            v_item_row.id,
            v_item_row.medicamento_id,
            v_stock_lote.lote_id,
            v_tomar,
            0,
            v_stock_lote.costo_lote,
            v_stock_lote.precio_lote
          );

          v_costo_acumulado := v_costo_acumulado + (v_tomar * v_stock_lote.costo_lote);
          v_restante := v_restante - v_tomar;
          v_lotes_afectados := v_lotes_afectados + 1;

          INSERT INTO public.auditoria_trazabilidad(
            tipo_evento,
            entidad_referencia_id,
            tabla_referencia,
            usuario_id,
            area_origen,
            area_destino,
            medicamento_id,
            lote_id,
            cantidad,
            descripcion,
            detalles_extra
          ) VALUES (
            'SALIDA_FARMACIA_PREPARACION',
            p_ficha_id,
            'dispensaciones',
            v_usuario,
            'FARMACIA',
            v_ficha.area_origen,
            v_item_row.medicamento_id,
            v_stock_lote.lote_id,
            v_tomar,
            'Despacho FEFO de ' || v_tomar || ' und. de ' || v_item_row.nombre_comercial || ' (Lote ' || v_stock_lote.numero_lote || ') en ficha ' || v_ficha.numero_ficha || ' hacia ' || v_ficha.area_origen,
            jsonb_build_object(
              'ficha_id', p_ficha_id,
              'numero_ficha', v_ficha.numero_ficha,
              'dispensacion_item_id', v_item_row.id,
              'tipo_ficha', v_ficha.tipo_ficha,
              'numero_lote', v_stock_lote.numero_lote,
              'fecha_vencimiento', v_stock_lote.fecha_vencimiento,
              'costo_compra_lote', v_stock_lote.costo_lote,
              'precio_venta_lote', v_stock_lote.precio_lote,
              'precio_unitario_aplicado', v_item_row.precio_unitario_aplicado
            )
          );
        END LOOP;

        IF v_restante > 0 THEN
          RAISE EXCEPTION 'Stock vigente insuficiente en Farmacia para "%" al marcar listo para recojo (faltan % unidades). Ajusta la cantidad despachada.',
            v_item_row.nombre_comercial, v_restante;
        END IF;

        UPDATE public.dispensacion_items
           SET costo_unitario_aplicado = round(v_costo_acumulado / v_item_row.cantidad_entregada, 2)
         WHERE id = v_item_row.id;
      END IF;
    END LOOP;

    IF v_total_entregado <= 0 THEN
      RAISE EXCEPTION 'No se puede marcar listo con 0 unidades despachadas en total.';
    END IF;


  UPDATE public.dispensaciones SET estado='LISTO_PARA_RECOJO',fecha_listo_recojo=now(),
   preparado_por=coalesce(preparado_por,v_usuario),notas_farmacia=v_notas,updated_at=now() WHERE id=p_ficha_id;
 ELSIF v_accion='CONFIRMAR_ENTREGA' THEN
  IF v_rol<>'ENFERMERIA' OR NOT public.puede_consultar_ficha_hu006(v_ficha.area_origen) THEN
   RAISE EXCEPTION 'La recepción física la confirma el personal del área solicitante.' USING ERRCODE='42501'; END IF;
  IF v_ficha.estado<>'LISTO_PARA_RECOJO' OR NOT EXISTS(SELECT 1 FROM public.dispensacion_item_lotes WHERE dispensacion_id=p_ficha_id) THEN
   RAISE EXCEPTION 'Farmacia debe revisar y marcar listo este pedido antes de recibirlo.'; END IF;
  IF p_receptor_id IS DISTINCT FROM v_usuario THEN RAISE EXCEPTION 'Debes confirmar tu propia recepción.' USING ERRCODE='42501'; END IF;
  v_recibido_por:=public.validar_receptor_ficha_hu003(v_usuario,v_ficha.area_origen);
  UPDATE public.dispensaciones SET estado='ENTREGADO',entregado_por=v_usuario,receptor_id=v_usuario,
   recibido_por=v_recibido_por,observacion_entrega=v_notas,fecha_entrega=now(),updated_at=now() WHERE id=p_ficha_id;
 ELSIF v_accion='ANULAR_FICHA' THEN
  IF length(coalesce(v_motivo,'')) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'El motivo es obligatorio (5 a 500 caracteres).'; END IF;
  IF v_rol='ENFERMERIA' AND (v_ficha.estado<>'SOLICITADO' OR v_ficha.solicitado_por<>v_usuario) THEN
   RAISE EXCEPTION 'Solo puedes cancelar tu pedido antes de que Farmacia lo tome.' USING ERRCODE='42501'; END IF;
  IF v_ficha.estado='LISTO_PARA_RECOJO' AND EXISTS(SELECT 1 FROM public.dispensacion_item_lotes WHERE dispensacion_id=p_ficha_id) THEN
   IF v_rol NOT IN('FARMACIA','ADMINISTRADOR') OR NOT coalesce(p_confirmar_existencia,false) THEN
    RAISE EXCEPTION 'Farmacia debe confirmar que conserva físicamente todos los productos antes de reincorporarlos.' USING ERRCODE='22023'; END IF;
      -- Contra-asiento: reingresar cada lote descontado al stock de FARMACIA sin borrar movimientos históricos
      FOR v_lote_desp IN
        SELECT
          dil.id,
          dil.medicamento_id,
          dil.lote_id,
          dil.cantidad,
          dil.cantidad_reingresada,
          l.numero_lote,
          m.nombre_comercial
        FROM public.dispensacion_item_lotes dil
        JOIN public.lotes l ON l.id = dil.lote_id
        JOIN public.medicamentos m ON m.id = dil.medicamento_id
        WHERE dil.dispensacion_id = p_ficha_id
          AND dil.cantidad > dil.cantidad_reingresada
        ORDER BY dil.id ASC
        FOR UPDATE OF dil
      LOOP
        v_devolver := v_lote_desp.cantidad - v_lote_desp.cantidad_reingresada;

        INSERT INTO public.inventario_stock(
          lote_id,
          area_codigo,
          cantidad,
          updated_at
        ) VALUES (
          v_lote_desp.lote_id,
          'FARMACIA',
          v_devolver,
          now()
        )
        ON CONFLICT (lote_id, area_codigo)
        DO UPDATE SET
          cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad,
          updated_at = now();

        UPDATE public.dispensacion_item_lotes
           SET cantidad_reingresada = cantidad,
               reingresado_at = now()
         WHERE id = v_lote_desp.id;

        v_unidades_reingresadas := v_unidades_reingresadas + v_devolver;
        v_lotes_afectados := v_lotes_afectados + 1;

        INSERT INTO public.auditoria_trazabilidad(
          tipo_evento,
          entidad_referencia_id,
          tabla_referencia,
          usuario_id,
          area_origen,
          area_destino,
          medicamento_id,
          lote_id,
          cantidad,
          descripcion,
          detalles_extra
        ) VALUES (
          'REINGRESO_ANULACION_FICHA',
          p_ficha_id,
          'dispensaciones',
          v_usuario,
          v_ficha.area_origen,
          'FARMACIA',
          v_lote_desp.medicamento_id,
          v_lote_desp.lote_id,
          v_devolver,
          'Contra-asiento de reingreso a Farmacia de ' || v_devolver || ' und. de ' || v_lote_desp.nombre_comercial || ' (Lote ' || v_lote_desp.numero_lote || ') por anulación de ficha ' || v_ficha.numero_ficha,
          jsonb_build_object(
            'ficha_id', p_ficha_id,
            'numero_ficha', v_ficha.numero_ficha,
            'numero_lote', v_lote_desp.numero_lote,
            'motivo_anulacion', v_motivo,
            'operacion_id', p_operacion_id
          )
        );
      END LOOP;

  END IF;
  UPDATE public.dispensaciones SET estado='CANCELADO',anulado_por=v_usuario,motivo_anulacion=v_motivo,fecha_anulacion=now(),updated_at=now() WHERE id=p_ficha_id;
 END IF;
 SELECT * INTO v_ficha FROM public.dispensaciones WHERE id=p_ficha_id;
 -- Una segunda toma con otro identificador no produce otra transición ni otro aviso.
 IF v_estado_anterior IS DISTINCT FROM v_ficha.estado THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,area_origen,area_destino,cantidad,
    estado_anterior,estado_nuevo,descripcion,detalles_extra)
  VALUES(CASE v_accion WHEN 'INICIAR_PREPARACION' THEN 'FICHA_EN_PREPARACION' WHEN 'MARCAR_LISTO_RECOJO' THEN 'FICHA_LISTA_PARA_RECOJO'
    WHEN 'CONFIRMAR_ENTREGA' THEN 'FICHA_ENTREGADA' ELSE 'FICHA_ANULADA' END,p_ficha_id,'dispensaciones',v_usuario,
    'FARMACIA',v_ficha.area_origen,(SELECT sum(cantidad_entregada) FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id),
    jsonb_build_object('estado',v_estado_anterior),jsonb_build_object('estado',v_ficha.estado),
    CASE v_accion WHEN 'MARCAR_LISTO_RECOJO' THEN 'Pedido listo; unidades separadas y descontadas de Farmacia'
     WHEN 'CONFIRMAR_ENTREGA' THEN 'Recepción física confirmada por el área, sin nuevo descuento'
     WHEN 'ANULAR_FICHA' THEN v_motivo ELSE 'Farmacia inició la preparación' END,
    jsonb_build_object('ficha_id',p_ficha_id,'operacion_id',p_operacion_id,'motivo',v_motivo,
     'existencia_fisica_confirmada',coalesce(p_confirmar_existencia,false),'unidades_reintegradas',v_unidades_reingresadas,
     'accion',CASE WHEN v_accion='ANULAR_FICHA' AND v_rol='FARMACIA' AND v_estado_anterior='SOLICITADO' THEN 'RECHAZO_FARMACIA' ELSE v_accion END,
     'productos',(SELECT jsonb_agg(jsonb_build_object('medicamento_id',medicamento_id,'solicitado',cantidad_solicitada,
      'preparado',cantidad_entregada,'observacion',observacion_item)) FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id)));
 END IF;
 INSERT INTO public.operaciones_atencion_ficha(operacion_id,ficha_id,usuario_id,accion,datos) VALUES(p_operacion_id,p_ficha_id,v_usuario,v_accion,v_datos);
 UPDATE public.dispensaciones SET operacion_atencion_id=p_operacion_id WHERE id=p_ficha_id;
 RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
END;$function$;
REVOKE ALL ON FUNCTION public.procesar_atencion_ficha_hu008(uuid,uuid,text,jsonb,text,text,uuid,text,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.procesar_atencion_ficha_hu008(uuid,uuid,text,jsonb,text,text,uuid,text,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION public.procesar_ficha_dispensacion_hu008_hu011(p_operacion_id uuid,p_ficha_id uuid,p_accion text,
 p_items jsonb DEFAULT '[]',p_notas text DEFAULT NULL,p_motivo text DEFAULT NULL,p_receptor_id uuid DEFAULT NULL,p_recibido_por text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $fn$
 SELECT public.procesar_atencion_ficha_hu008(p_operacion_id,p_ficha_id,p_accion,p_items,p_notas,p_motivo,p_receptor_id,p_recibido_por,false);
$fn$;
CREATE OR REPLACE FUNCTION public.consultar_kardex_medicamento_hu025(p_medicamento_id uuid, p_limite integer DEFAULT 150)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 150), 1), 500);
  v_resultado JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el Kardex del producto.' USING ERRCODE = '42501';
  END IF;

  IF p_medicamento_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de medicamento inválido.';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'tipo_evento', a.tipo_evento,
        'naturaleza_movimiento', CASE
          WHEN a.tipo_evento IN ('INGRESO_ALMACEN', 'REGISTRO_MEDICAMENTO_LOTE', 'INGRESO_LOTE_EXISTENTE', 'REINGRESO_ANULACION_FICHA') THEN 'ENTRADA'
          WHEN a.tipo_evento IN ('CONSUMO_FICHA_AREA', 'SALIDA_FARMACIA_PREPARACION', 'DISPENSACION_AREA') THEN 'SALIDA'
          WHEN a.tipo_evento IN (
            'TRANSFERENCIA_FARMACIA',
            'TRANSFERENCIA_ALMACEN_FARMACIA',
            'ENVIO_ALMACEN_A_FARMACIA',
            'CONFIRMAR_RECEPCION_FARMACIA',
            'RECHAZAR_ENVIO_FARMACIA',
            'DESPACHO_PEDIDO_ABASTECIMIENTO',
            'CONFIRMAR_RECEPCION_PEDIDO_ABASTECIMIENTO',
            'DESPACHO_PEDIDO',
            'RECEPCION_PEDIDO'
          ) THEN 'TRANSFERENCIA'
          ELSE 'AJUSTE'
        END,
        'fecha_evento', a.fecha,
        'usuario_id', a.usuario_id,
        'usuario_nombre', COALESCE(u.nombre, 'Sistema'),
        'usuario_rol', u.rol,
        'area_origen', a.area_origen,
        'area_destino', a.area_destino,
        'lote_id', a.lote_id,
        'numero_lote', COALESCE(l.numero_lote, a.detalles_extra->>'numero_lote'),
        'fecha_vencimiento', l.fecha_vencimiento,
        'cantidad', a.cantidad,
        'entidad_referencia_id', a.entidad_referencia_id,
        'tabla_referencia', a.tabla_referencia,
        'numero_ficha', a.detalles_extra->>'numero_ficha',
        'descripcion', a.descripcion,
        'detalles_extra', a.detalles_extra
      )
      ORDER BY a.fecha DESC, a.id DESC
    ),
    '[]'::JSONB
  ) INTO v_resultado
  FROM (
    SELECT *
    FROM public.auditoria_trazabilidad a
    WHERE a.medicamento_id = p_medicamento_id
    ORDER BY a.fecha DESC, a.id DESC
    LIMIT v_limite
  ) a
  LEFT JOIN public.profiles u ON u.id = a.usuario_id
  LEFT JOIN public.lotes l ON l.id = a.lote_id;

  RETURN v_resultado;
END;
$function$
;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Consolidación: migracion_avisos_operativos_2026_11_30.sql
-- Bandeja transaccional + cola duradera. FCM se envía tras commit, nunca desde Flutter.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
ALTER TABLE public.notificaciones ALTER COLUMN instalacion_id DROP NOT NULL;
ALTER TABLE public.notificaciones DROP CONSTRAINT notificaciones_tipo_check;
ALTER TABLE public.notificaciones ADD CONSTRAINT notificaciones_tipo_check CHECK(tipo IN
 ('PRUEBA','PEDIDO_AREA','PEDIDO_LISTO','ABASTECIMIENTO_SOLICITADO','ABASTECIMIENTO_LISTO'));
ALTER TABLE public.notificaciones ADD COLUMN destino_tipo text CHECK(destino_tipo IN('FICHA','ABASTECIMIENTO')),
 ADD COLUMN destino_id uuid, ADD COLUMN area_codigo text;
CREATE TABLE public.notificaciones_envios(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), notificacion_id uuid NOT NULL REFERENCES public.notificaciones(id) ON DELETE CASCADE,
 instalacion_id uuid NOT NULL REFERENCES public.dispositivos_push(instalacion_id) ON DELETE CASCADE,
 estado text NOT NULL DEFAULT 'pendiente' CHECK(estado IN('pendiente','enviando','enviado','error')),
 intentos integer NOT NULL DEFAULT 0, proximo_intento timestamptz NOT NULL DEFAULT now(),
 reclamado_en timestamptz, reclamacion uuid, enviado_en timestamptz,
 UNIQUE(notificacion_id,instalacion_id)
);
CREATE INDEX avisos_cola_pendientes ON public.notificaciones_envios(proximo_intento) WHERE estado<>'enviado';
ALTER TABLE public.notificaciones_envios ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notificaciones_envios FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.notificaciones_envios TO service_role;

CREATE FUNCTION public.destinatario_aviso_operativo(p_usuario uuid,p_tipo text,p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=p_usuario AND p.activo AND (
  (p_tipo IN('PEDIDO_AREA','ABASTECIMIENTO_LISTO') AND p.rol='FARMACIA') OR
  (p_tipo='ABASTECIMIENTO_SOLICITADO' AND p.rol='ALMACEN') OR
  (p_tipo='PEDIDO_LISTO' AND p.rol='ENFERMERIA' AND (
   EXISTS(SELECT 1 FROM unnest(coalesce(p.areas_asignadas,'{}'::text[])) a(codigo) WHERE lower(a.codigo)=lower(p_area)) OR
   EXISTS(SELECT 1 FROM public.profile_areas pa JOIN public.areas a ON a.id=pa.area_id WHERE pa.profile_id=p.id AND lower(a.codigo)=lower(p_area))))));
$fn$;
REVOKE ALL ON FUNCTION public.destinatario_aviso_operativo(uuid,text,text) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.solicitar_envio_avisos() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_secreto text;
BEGIN
 WITH agotados AS (
  UPDATE public.notificaciones_envios SET estado='error',reclamacion=NULL
   WHERE estado='enviando' AND intentos>=5 AND reclamado_en<now()-interval '5 minutes' RETURNING notificacion_id
 ) UPDATE public.notificaciones SET envio_estado='error' WHERE id IN(SELECT notificacion_id FROM agotados);
 IF NOT EXISTS(SELECT 1 FROM public.notificaciones_envios WHERE intentos<5 AND (
  estado IN('pendiente','error') AND proximo_intento<=now()
  OR estado='enviando' AND reclamado_en<now()-interval '5 minutes')) THEN RETURN; END IF;
 SELECT decrypted_secret INTO v_secreto FROM vault.decrypted_secrets WHERE name='sitra_avisos_despacho' LIMIT 1;
 IF v_secreto IS NULL THEN RETURN; END IF;
 PERFORM net.http_post(url:='https://nedeqnvpkalrchswrapr.supabase.co/functions/v1/despachar-avisos',
  headers:=jsonb_build_object('Content-Type','application/json','x-sitra-dispatch',v_secreto),body:='{}'::jsonb,timeout_milliseconds:=5000);
END;$fn$;
REVOKE ALL ON FUNCTION public.solicitar_envio_avisos() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.crear_aviso_operativo(p_tipo text,p_entidad uuid,p_area text,p_titulo text,p_mensaje text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE u record; v_id uuid; v_evento uuid:=md5(p_tipo||':'||p_entidad::text)::uuid;
BEGIN
 FOR u IN SELECT p.id FROM public.profiles p WHERE public.destinatario_aviso_operativo(p.id,p_tipo,p_area) LOOP
  v_id:=NULL;
  INSERT INTO public.notificaciones(usuario_id,solicitud_id,tipo,titulo,mensaje,origen,destino_tipo,destino_id,area_codigo)
   VALUES(u.id,v_evento,p_tipo,p_titulo,p_mensaje,'SITRA-Luz · Pedidos',
     CASE WHEN p_tipo IN('PEDIDO_AREA','PEDIDO_LISTO') THEN 'FICHA' ELSE 'ABASTECIMIENTO' END,p_entidad,p_area)
   ON CONFLICT(usuario_id,solicitud_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NOT NULL THEN
   INSERT INTO public.notificaciones_envios(notificacion_id,instalacion_id)
    SELECT v_id,d.instalacion_id FROM public.dispositivos_push d WHERE d.usuario_id=u.id AND d.activo ON CONFLICT DO NOTHING;
  END IF;
 END LOOP;
 PERFORM public.solicitar_envio_avisos();
END;$fn$;
REVOKE ALL ON FUNCTION public.crear_aviso_operativo(text,uuid,text,text,text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.avisar_cambio_ficha() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_area text;
BEGIN
 SELECT nombre INTO v_area FROM public.areas WHERE codigo=NEW.area_origen;
 IF TG_OP='INSERT' AND NEW.estado='SOLICITADO' THEN
  PERFORM public.crear_aviso_operativo('PEDIDO_AREA',NEW.id,NEW.area_origen,'Nuevo pedido de '||coalesce(v_area,NEW.area_origen),
   'Pedido '||NEW.numero_ficha||'. Revisa los productos solicitados.');
 ELSIF TG_OP='UPDATE' AND NEW.estado='LISTO_PARA_RECOJO' AND OLD.estado IS DISTINCT FROM NEW.estado THEN
  PERFORM public.crear_aviso_operativo('PEDIDO_LISTO',NEW.id,NEW.area_origen,'Pedido listo para recojo',
   'Farmacia preparó el pedido '||NEW.numero_ficha||' de '||coalesce(v_area,NEW.area_origen)||'. Confirma la recepción después de recogerlo.');
 END IF;
 RETURN NEW;
END;$fn$;
REVOKE ALL ON FUNCTION public.avisar_cambio_ficha() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER avisos_ficha AFTER INSERT OR UPDATE OF estado ON public.dispensaciones FOR EACH ROW EXECUTE FUNCTION public.avisar_cambio_ficha();

CREATE FUNCTION public.avisar_cambio_abastecimiento() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF TG_OP='INSERT' AND NEW.estado='PENDIENTE' AND NEW.iniciativa='SOLICITUD_FARMACIA' THEN
  PERFORM public.crear_aviso_operativo('ABASTECIMIENTO_SOLICITADO',NEW.id,'FARMACIA','Farmacia solicita abastecimiento',
   'Solicitud '||coalesce(NEW.codigo,NEW.id::text)||'. Revisa los productos y prepara el abastecimiento.');
 ELSIF NEW.estado='LISTO' AND (TG_OP='INSERT' OR OLD.estado IS DISTINCT FROM NEW.estado) THEN
  PERFORM public.crear_aviso_operativo('ABASTECIMIENTO_LISTO',NEW.id,'FARMACIA','Abastecimiento listo desde Almacén',
   'Solicitud '||coalesce(NEW.codigo,NEW.id::text)||'. Revisa el despacho y confirma las cantidades cuando lo recibas.');
 END IF;
 RETURN NEW;
END;$fn$;
REVOKE ALL ON FUNCTION public.avisar_cambio_abastecimiento() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER avisos_abastecimiento AFTER INSERT OR UPDATE OF estado ON public.pedidos_abastecimiento FOR EACH ROW EXECUTE FUNCTION public.avisar_cambio_abastecimiento();

CREATE FUNCTION public.reclamar_envios_avisos(p_limite integer DEFAULT 20) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_resultado jsonb;
BEGIN
 WITH candidatos AS (
  SELECT e.id FROM public.notificaciones_envios e JOIN public.notificaciones n ON n.id=e.notificacion_id
   JOIN public.dispositivos_push d ON d.instalacion_id=e.instalacion_id AND d.usuario_id=n.usuario_id AND d.activo
   WHERE public.destinatario_aviso_operativo(n.usuario_id,n.tipo,n.area_codigo) AND e.intentos<5 AND (
    e.estado IN('pendiente','error') AND e.proximo_intento<=now() OR e.estado='enviando' AND e.reclamado_en<now()-interval '5 minutes')
   ORDER BY e.proximo_intento,e.id LIMIT least(greatest(p_limite,1),50) FOR UPDATE OF e SKIP LOCKED
 ), reclamados AS (
  UPDATE public.notificaciones_envios e SET estado='enviando',intentos=intentos+1,reclamado_en=now(),reclamacion=gen_random_uuid()
   FROM candidatos c WHERE e.id=c.id RETURNING e.*
 ) SELECT coalesce(jsonb_agg(jsonb_build_object('id',e.id,'reclamacion',e.reclamacion,'notificacion_id',n.id,
   'instalacion_id',d.instalacion_id,'usuario_id',n.usuario_id,'token',d.token,'titulo',n.titulo,'mensaje',n.mensaje,'tipo',n.tipo)),'[]')
   INTO v_resultado FROM reclamados e JOIN public.notificaciones n ON n.id=e.notificacion_id JOIN public.dispositivos_push d ON d.instalacion_id=e.instalacion_id;
 RETURN v_resultado;
END;$fn$;
REVOKE ALL ON FUNCTION public.reclamar_envios_avisos(integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.reclamar_envios_avisos(integer) TO service_role;

CREATE FUNCTION public.finalizar_envio_aviso(p_id uuid,p_reclamacion uuid,p_exito boolean,p_token_invalido boolean DEFAULT false,p_token text DEFAULT NULL) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE e public.notificaciones_envios%ROWTYPE; n public.notificaciones%ROWTYPE;
BEGIN
 SELECT * INTO e FROM public.notificaciones_envios WHERE id=p_id AND reclamacion=p_reclamacion AND estado='enviando' FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO STRICT n FROM public.notificaciones WHERE id=e.notificacion_id;
 IF p_token_invalido THEN
  UPDATE public.dispositivos_push SET activo=false WHERE instalacion_id=e.instalacion_id AND usuario_id=n.usuario_id AND token=p_token;
 END IF;
 UPDATE public.notificaciones_envios SET estado=CASE WHEN p_exito THEN 'enviado' ELSE 'error' END,
  reclamacion=NULL,enviado_en=CASE WHEN p_exito THEN now() ELSE NULL END,
  intentos=CASE WHEN p_token_invalido THEN 5 ELSE intentos END,
  proximo_intento=now()+least(e.intentos*e.intentos,30)*interval '1 minute' WHERE id=p_id;
 UPDATE public.notificaciones SET envio_estado=CASE
  WHEN NOT EXISTS(SELECT 1 FROM public.notificaciones_envios WHERE notificacion_id=n.id AND estado<>'enviado') THEN 'enviado'
  WHEN EXISTS(SELECT 1 FROM public.notificaciones_envios WHERE notificacion_id=n.id AND estado='error') THEN 'error' ELSE 'enviando' END,intento_en=now() WHERE id=n.id;
 RETURN true;
END;$fn$;
REVOKE ALL ON FUNCTION public.finalizar_envio_aviso(uuid,uuid,boolean,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.finalizar_envio_aviso(uuid,uuid,boolean,boolean,text) TO service_role;
SELECT cron.schedule('sitra-despachar-avisos','* * * * *','select public.solicitar_envio_avisos()');
DO $publication$
BEGIN
 IF EXISTS(SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime')
  AND NOT EXISTS(SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='notificaciones') THEN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.notificaciones;
 END IF;
END;$publication$;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Fuente incremental: migracion_historial_personal_farmacia_2026_12_01.sql
-- Historial personal de Farmacia, solo consulta y alcance validado en servidor.
-- Conserva UTC de almacenamiento y límites de calendario America/Lima.
BEGIN;
CREATE OR REPLACE FUNCTION public.consultar_historial_farmacia_hu006(p_historial text, p_area text DEFAULT NULL::text, p_estado text DEFAULT NULL::text, p_tipo_ficha text DEFAULT NULL::text, p_prioridad text DEFAULT NULL::text, p_turno text DEFAULT NULL::text, p_busqueda text DEFAULT NULL::text, p_limite integer DEFAULT 40, p_desde integer DEFAULT 0, p_fecha_inicio date DEFAULT NULL, p_fecha_fin date DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET TimeZone TO 'America/Lima'
AS $function$
DECLARE
  v_historial text := upper(btrim(coalesce(p_historial,'')));
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_area TEXT := NULLIF(btrim(COALESCE(p_area, '')), '');
  v_estado TEXT := NULLIF(upper(btrim(COALESCE(p_estado, ''))), '');
  v_tipo_ficha TEXT := NULLIF(upper(btrim(COALESCE(p_tipo_ficha, ''))), '');
  v_prioridad TEXT := NULLIF(upper(btrim(COALESCE(p_prioridad, ''))), '');
  v_turno TEXT := NULLIF(upper(btrim(COALESCE(p_turno, ''))), '');
  v_busqueda TEXT := NULLIF(btrim(COALESCE(p_busqueda, '')), '');
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 40), 1), 300);
  v_resultado JSONB;
  v_desde INTEGER := GREATEST(COALESCE(p_desde,0),0);
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','FARMACIA') THEN
    RAISE EXCEPTION 'Sin permiso para consultar pedidos clínicos.' USING ERRCODE='42501'; END IF;
  IF v_historial NOT IN ('REGISTRADAS','ATENDIDAS') THEN RAISE EXCEPTION 'Seleccione un historial válido.' USING ERRCODE='22023'; END IF;
  IF upper(COALESCE(v_area,''))='TODAS' THEN v_area:=NULL; END IF;
  IF v_area IS NOT NULL THEN
    SELECT codigo INTO v_area FROM public.areas WHERE lower(codigo)=lower(v_area);
    IF NOT FOUND THEN RAISE EXCEPTION 'El área solicitada no existe.' USING ERRCODE='22023'; END IF;
    IF NOT public.puede_consultar_ficha_hu006(v_area) THEN
      RAISE EXCEPTION 'No tienes permiso para consultar pedidos de esa área.' USING ERRCODE='42501'; END IF;
  END IF;

  IF p_fecha_inicio IS NOT NULL AND p_fecha_fin IS NOT NULL AND p_fecha_inicio > p_fecha_fin THEN
    RAISE EXCEPTION 'La fecha de inicio no puede ser posterior a la fecha de fin.' USING ERRCODE='22023';
  END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ),
  fichas_contexto AS (
    SELECT
      d.*,
      COALESCE(a.nombre, d.area_origen) AS area_nombre,
      COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
      COALESCE(d.solicitud_datos #>> '{confirmacion_kit,kit_nombre}',k.nombre) AS kit_nombre,
      ps.nombre AS solicitado_por_nombre,
      pp.nombre AS preparado_por_nombre,
      pe.nombre AS entregado_por_nombre,
      pa.nombre AS anulado_por_nombre
    FROM public.dispensaciones d
    LEFT JOIN public.areas a ON a.codigo = d.area_origen
    LEFT JOIN public.kits k ON k.id = d.kit_id
    LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
    LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
    LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
    LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
    WHERE public.puede_consultar_ficha_hu006(d.area_origen)
      AND (v_area IS NULL OR d.area_origen=v_area)
      AND (
        (v_historial='REGISTRADAS' AND d.solicitado_por=v_uid)
        OR (v_historial='ATENDIDAS' AND (
          d.preparado_por=v_uid OR d.anulado_por=v_uid
          OR EXISTS(SELECT 1 FROM public.operaciones_atencion_ficha op
            WHERE op.ficha_id=d.id AND op.usuario_id=v_uid
              AND op.accion IN ('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO','ANULAR_FICHA'))
          OR EXISTS(SELECT 1 FROM public.auditoria_trazabilidad au
            WHERE au.entidad_referencia_id=d.id AND au.tabla_referencia='dispensaciones'
              AND au.usuario_id=v_uid AND au.tipo_evento IN
                ('FICHA_EN_PREPARACION','FICHA_DESPACHO_ACTUALIZADO','FICHA_LISTA_PARA_RECOJO',
                 'FICHA_ANULADA','FICHA_ANULADA_CON_CONTRAASIENTO'))
        ))
      )
  ), fichas_filtradas AS (
    SELECT d.* FROM fichas_contexto d
    WHERE (p_fecha_inicio IS NULL OR d.fecha_creacion >= (p_fecha_inicio::timestamp AT TIME ZONE 'America/Lima'))
      AND (p_fecha_fin IS NULL OR d.fecha_creacion < ((p_fecha_fin + 1)::timestamp AT TIME ZONE 'America/Lima'))
      AND (v_estado IS NULL OR v_estado = 'TODOS' OR d.estado = v_estado)
      AND (v_tipo_ficha IS NULL OR v_tipo_ficha = 'TODOS' OR d.tipo_ficha = v_tipo_ficha)
      AND (v_prioridad IS NULL OR v_prioridad = 'TODAS' OR d.prioridad = v_prioridad)
      AND (v_turno IS NULL OR v_turno = 'TODOS' OR d.turno = v_turno)
      AND (
        v_busqueda IS NULL
        OR COALESCE(d.numero_ficha, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.paciente_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.madre_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recien_nacido_apellidos, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.doctor_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recibido_por, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.diagnostico_motivo, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.kit_nombre, '') ILIKE '%' || v_busqueda || '%'
      )
  ), pagina AS (
    SELECT * FROM fichas_filtradas ORDER BY fecha_creacion DESC,id DESC LIMIT v_limite OFFSET v_desde
  )
  SELECT jsonb_build_object('fichas', COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'numero_ficha', f.numero_ficha,
        'tipo', f.tipo,
        'tipo_ficha', f.tipo_ficha,
        'kit_id', f.kit_id,
        'kit_nombre', f.kit_nombre,
        'area_origen', f.area_origen,
        'area_nombre', f.area_nombre,
        'area_tema_color', f.area_tema_color,
        'turno', f.turno,
        'prioridad', f.prioridad,
        'estado', f.estado,
        'tipo_atencion', f.tipo_atencion,
        'financiamiento_id', f.financiamiento_id,
        'financiamiento_nombre_aplicado', f.financiamiento_nombre_aplicado,
        'doctor_id', f.doctor_id,
        'doctor_nombre', f.doctor_nombre,
        'receptor_id', f.receptor_id,
        'recibido_por', f.recibido_por,
        'paciente_nombre', f.paciente_nombre,
        'procedencia', f.procedencia,
        'procedencia_detalle', f.procedencia_detalle,
        'diagnostico_motivo', f.diagnostico_motivo,
        'madre_nombre', f.madre_nombre,
        'habitacion', f.habitacion,
        'recien_nacido_apellidos', f.recien_nacido_apellidos,
        'tipo_parto', f.tipo_parto,
        'observaciones', f.observaciones,
        'notas_farmacia', f.notas_farmacia,
        'observacion_entrega', f.observacion_entrega,
        'solicitado_por', f.solicitado_por,
        'solicitado_por_nombre', f.solicitado_por_nombre,
        'preparado_por', f.preparado_por,
        'preparado_por_nombre', f.preparado_por_nombre,
        'entregado_por', f.entregado_por,
        'entregado_por_nombre', f.entregado_por_nombre,
        'anulado_por', f.anulado_por,
        'anulado_por_nombre', f.anulado_por_nombre,
        'motivo_anulacion', f.motivo_anulacion,
        'fecha_creacion', f.fecha_creacion,
        'fecha_preparacion', f.fecha_preparacion,
        'fecha_listo_recojo', f.fecha_listo_recojo,
        'fecha_entrega', f.fecha_entrega,
        'fecha_anulacion', f.fecha_anulacion,
        'updated_at', f.updated_at,
        'items', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', di.id,
              'medicamento_id', di.medicamento_id,
              'nombre_comercial', m.nombre_comercial,
              'principio_activo', m.principio_activo,
              'presentacion', m.presentacion,
              'laboratorio', m.laboratorio,
              'unidad', m.unidad_presentacion,
              'categoria_item', di.categoria_item,
              'cantidad_solicitada', di.cantidad_solicitada,
              'cantidad_entregada', di.cantidad_entregada,
              'observacion_item', di.observacion_item,
              'origen_kit', di.origen_kit,
          'kit_origen_id', di.kit_origen_id,
              'precio_kairos_aplicado', di.precio_kairos_aplicado,
              'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
              'precio_unitario_aplicado', di.precio_unitario_aplicado,
              'costo_unitario_aplicado', di.costo_unitario_aplicado,
              'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0)
            )
            ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
          )
          FROM public.dispensacion_items di
          JOIN public.medicamentos m ON m.id = di.medicamento_id
          LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
          WHERE di.dispensacion_id = f.id
        ), '[]'::JSONB)
      )
      ORDER BY f.fecha_creacion DESC, f.id DESC
    ),
    '[]'::JSONB
  ), 'total',(SELECT count(*) FROM fichas_filtradas),
    'resumen',jsonb_build_object('ACTIVAS_URGENTES',(SELECT count(*) FROM fichas_contexto WHERE prioridad='URGENTE' AND estado IN ('SOLICITADO','EN_PREPARACION','LISTO_PARA_RECOJO')),'TODOS',(SELECT count(*) FROM fichas_contexto),'SOLICITADO',(SELECT count(*) FROM fichas_contexto WHERE estado='SOLICITADO'),'EN_PREPARACION',(SELECT count(*) FROM fichas_contexto WHERE estado='EN_PREPARACION'),'LISTO_PARA_RECOJO',(SELECT count(*) FROM fichas_contexto WHERE estado='LISTO_PARA_RECOJO'),'ENTREGADO',(SELECT count(*) FROM fichas_contexto WHERE estado='ENTREGADO'),'CANCELADO',(SELECT count(*) FROM fichas_contexto WHERE estado='CANCELADO')), 'desde',v_desde,'limite',v_limite) INTO v_resultado
  FROM pagina f;

  RETURN v_resultado;
END;
$function$;
REVOKE ALL ON FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) TO authenticated;
COMMENT ON FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) IS 'Historial personal de fichas registradas o atendidas. Fechas de creación inclusivas de Perú. No registra movimientos.';
NOTIFY pgrst,'reload schema';
COMMIT;


-- Fuente incremental: migracion_calendario_peru_2026_12_01.sql
-- Conservar UTC del servidor y timestamptz. Las reglas que usan CURRENT_DATE
-- deben evaluar el día civil peruano, no el cambio de día UTC a las 19:00 de Perú.
-- ALTER FUNCTION conserva cuerpo, permisos y search_path; no modifica datos.
BEGIN;
ALTER FUNCTION public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.consultar_stock_ubicaciones(text,integer,integer) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.obtener_detalle_ficha_hu007(uuid) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.procesar_abastecimiento_sin_reporte(uuid,text,text,jsonb,text,text) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.procesar_atencion_ficha_hu008(uuid,uuid,text,jsonb,text,text,uuid,text,boolean) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.registrar_abastecimiento_interno(uuid,text,text,text,text,jsonb,text) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.registrar_ficha_hu003(uuid,uuid,jsonb) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.registrar_ingreso_lote_hu024(uuid,jsonb,jsonb) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.stock_ficha_productos_hu004(uuid[]) SET TimeZone TO 'America/Lima';
NOTIFY pgrst,'reload schema';
COMMIT;


-- Fuente incremental: migracion_origen_registro_fichas_2026_12_01.sql
-- Guardar el origen real al crear la ficha. No inferir el origen histórico
-- a partir de un perfil que puede haber cambiado de rol después del registro.
BEGIN;
ALTER TABLE public.dispensaciones ADD COLUMN IF NOT EXISTS origen_registro text
 CHECK (origen_registro IN ('FARMACIA','AREA','ADMINISTRACION'));
CREATE OR REPLACE FUNCTION public.fijar_origen_registro_ficha()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_rol text;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW.origen_registro IS DISTINCT FROM OLD.origen_registro THEN
   RAISE EXCEPTION 'El origen del registro es histórico y no se puede editar.' USING ERRCODE='22023';
  END IF;
  RETURN NEW;
 END IF;
 SELECT rol INTO v_rol FROM public.profiles WHERE id=NEW.solicitado_por;
 NEW.origen_registro:=CASE v_rol WHEN 'FARMACIA' THEN 'FARMACIA'
   WHEN 'ENFERMERIA' THEN 'AREA' WHEN 'ADMINISTRADOR' THEN 'ADMINISTRACION' ELSE NULL END;
 RETURN NEW;
END;$$;
REVOKE ALL ON FUNCTION public.fijar_origen_registro_ficha() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS fijar_origen_registro_ficha ON public.dispensaciones;
CREATE TRIGGER fijar_origen_registro_ficha BEFORE INSERT OR UPDATE OF origen_registro
 ON public.dispensaciones FOR EACH ROW EXECUTE FUNCTION public.fijar_origen_registro_ficha();

-- Ampliar solamente la proyección JSON de las consultas existentes. La definición
-- instalada conserva validaciones, filtros, permisos, calendario y lógica anteriores.
DO $m$
DECLARE firma text; ddl text; antiguo text; nuevo text;
BEGIN
 FOREACH firma IN ARRAY ARRAY[
  'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
  'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)',
  'public.obtener_detalle_ficha_hu007(uuid)'] LOOP
  ddl:=pg_get_functiondef(firma::regprocedure);
  IF position('''origen_registro''' IN ddl)>0 THEN CONTINUE; END IF;
  IF firma LIKE '%obtener_detalle%' THEN
   antiguo:='''solicitado_por'', v_ficha.solicitado_por';
   nuevo:='''origen_registro'', v_ficha.origen_registro, ''solicitado_por'', v_ficha.solicitado_por';
  ELSE
   antiguo:='''solicitado_por'', f.solicitado_por';
   nuevo:='''origen_registro'', f.origen_registro, ''solicitado_por'', f.solicitado_por';
  END IF;
  IF position(antiguo IN ddl)=0 THEN RAISE EXCEPTION 'Proyección inesperada en %. No se cambió la consulta.',firma; END IF;
  EXECUTE replace(ddl,antiguo,nuevo);
 END LOOP;
END;$m$;
COMMENT ON COLUMN public.dispensaciones.origen_registro IS 'Origen congelado por el servidor al crear. NULL en registros anteriores sin constancia de origen.';
NOTIFY pgrst,'reload schema';
COMMIT;


-- Fuente incremental: migracion_filtro_en_atencion_2026_12_01.sql
-- Agrupación de consulta, no un estado nuevo ni una modificación del flujo.
BEGIN;
DO $m$
DECLARE firma text; ddl text;
 antiguo text := '(v_estado IS NULL OR v_estado = ''TODOS'' OR d.estado = v_estado)';
 nuevo text := '(v_estado IS NULL OR v_estado = ''TODOS'' OR d.estado = v_estado OR (v_estado = ''EN_ATENCION'' AND d.estado IN (''SOLICITADO'',''EN_PREPARACION'')))';
BEGIN
 FOREACH firma IN ARRAY ARRAY[
  'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
  'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)'] LOOP
  ddl := pg_get_functiondef(firma::regprocedure);
  IF position('''EN_ATENCION''' IN ddl)>0 THEN CONTINUE; END IF;
  IF position(antiguo IN ddl)=0 THEN RAISE EXCEPTION 'Filtro inesperado en %. No se modificó la consulta.',firma; END IF;
  EXECUTE replace(ddl,antiguo,nuevo);
 END LOOP;
END;$m$;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Fuente incremental: migracion_detalle_abastecimiento_2026_12_01.sql
-- Sección propia de cada pedido; no clasifica ni modifica el catálogo.
BEGIN;
ALTER TABLE public.pedidos_abastecimiento_items ADD COLUMN IF NOT EXISTS categoria_item text NOT NULL DEFAULT 'MEDICAMENTO'
 CHECK (categoria_item IN ('MEDICAMENTO','DISPOSITIVO_MEDICO'));
ALTER TABLE public.pedidos_abastecimiento ADD COLUMN IF NOT EXISTS secciones_datos jsonb;

-- Envoltorio transaccional de las operaciones existentes: conserva permisos,
-- idempotencia, auditoría, FEFO y despacho. No altera las RPC antiguas.
CREATE OR REPLACE FUNCTION public.crear_abastecimiento_secciones(
 p_solicitud_id uuid,p_area_destino text,p_turno text,p_justificacion text,
 p_notas text,p_items jsonb,p_secciones jsonb DEFAULT '{}',
 p_iniciado_por_almacen boolean DEFAULT false,p_modalidad text DEFAULT 'ENTREGA')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_respuesta jsonb; v_id uuid; v_secciones jsonb; v_previas jsonb; v_existia boolean;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN') THEN
  RAISE EXCEPTION 'Sin permiso para registrar abastecimiento.' USING ERRCODE='42501'; END IF;
 IF p_items IS NULL OR jsonb_typeof(p_items)<>'object' OR p_items='{}'::jsonb
   OR p_secciones IS NULL OR jsonb_typeof(p_secciones)<>'object' THEN
  RAISE EXCEPTION 'Productos o secciones no válidos.' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_secciones) e WHERE NOT p_items ? e.key
   OR e.value NOT IN ('"MEDICAMENTO"'::jsonb,'"DISPOSITIVO_MEDICO"'::jsonb)) THEN
  RAISE EXCEPTION 'Las secciones deben corresponder a los productos del pedido.' USING ERRCODE='22023'; END IF;
 SELECT jsonb_object_agg(e.key,COALESCE(p_secciones->>e.key,'MEDICAMENTO')) INTO v_secciones FROM jsonb_each(p_items) e;
 -- Mismo bloqueo que usa la creación existente; la sección participa del reintento.
 PERFORM pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||p_solicitud_id::text,29));
 SELECT id,secciones_datos INTO v_id,v_previas FROM public.pedidos_abastecimiento
  WHERE solicitante_id=auth.uid() AND solicitud_id=p_solicitud_id FOR UPDATE;
 v_existia:=FOUND;
 IF v_existia AND v_previas IS NOT NULL AND v_previas IS DISTINCT FROM v_secciones THEN
  RAISE EXCEPTION 'La clave de envío ya corresponde a otras secciones.' USING ERRCODE='22023'; END IF;
 IF v_existia AND v_previas IS NULL AND EXISTS(SELECT 1 FROM jsonb_each_text(v_secciones) WHERE value<>'MEDICAMENTO') THEN
  RAISE EXCEPTION 'No se puede reclasificar un pedido anterior mediante un reintento.' USING ERRCODE='22023'; END IF;
 IF COALESCE(p_iniciado_por_almacen,false) THEN
  v_respuesta:=public.iniciar_traslado_almacen(p_solicitud_id,p_area_destino,p_turno,p_justificacion,p_notas,p_items,p_modalidad);
 ELSE
  v_respuesta:=public.crear_pedido_abastecimiento(p_solicitud_id,p_area_destino,p_turno,p_justificacion,p_notas,p_items);
 END IF;
 v_id:=(v_respuesta->>'id')::uuid;
 IF NOT v_existia THEN
  UPDATE public.pedidos_abastecimiento SET secciones_datos=v_secciones WHERE id=v_id;
  UPDATE public.pedidos_abastecimiento_items SET categoria_item=v_secciones->>medicamento_id::text WHERE pedido_id=v_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,descripcion,detalles_extra)
   VALUES('SECCIONES_PEDIDO',v_id,'pedidos_abastecimiento',auth.uid(),'Secciones de productos registradas con el pedido.',v_secciones);
 END IF;
 RETURN v_respuesta||jsonb_build_object('items',(SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id)
  FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=v_id));
END;$$;
REVOKE ALL ON FUNCTION public.crear_abastecimiento_secciones(uuid,text,text,text,text,jsonb,jsonb,boolean,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.crear_abastecimiento_secciones(uuid,text,text,text,text,jsonb,jsonb,boolean,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.historial_pedido_abastecimiento(p_pedido_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar este historial.' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.pedidos_abastecimiento WHERE id=p_pedido_id) THEN
  RAISE EXCEPTION 'El pedido no existe.' USING ERRCODE='22023'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',a.id,'evento',a.tipo_evento,'fecha',a.fecha,
   'usuario',COALESCE(p.nombre,'Usuario no disponible'),'descripcion',a.descripcion,
   'cantidad',a.cantidad,'producto',m.nombre_comercial,'lote',l.numero_lote,
   'motivo',COALESCE(a.detalles_extra->>'motivo',a.detalles_extra->>'notas'))
   ORDER BY a.fecha,a.id),'[]'::jsonb) INTO v_resultado
 FROM public.auditoria_trazabilidad a LEFT JOIN public.profiles p ON p.id=a.usuario_id
 LEFT JOIN public.medicamentos m ON m.id=a.medicamento_id LEFT JOIN public.lotes l ON l.id=a.lote_id
 WHERE (a.tabla_referencia='pedidos_abastecimiento' AND a.entidad_referencia_id=p_pedido_id)
 OR (a.tabla_referencia='diferencias_abastecimiento' AND (
   a.detalles_extra->>'pedido_id'=p_pedido_id::text OR EXISTS(
    SELECT 1 FROM public.diferencias_abastecimiento d WHERE d.id=a.entidad_referencia_id AND d.pedido_id=p_pedido_id)));
 RETURN v_resultado;
END;$$;
REVOKE ALL ON FUNCTION public.historial_pedido_abastecimiento(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.historial_pedido_abastecimiento(uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Fuente incremental: migracion_periodos_pedidos_2026_12_01.sql
-- Consulta mensual en calendario peruano, sin modificar pedidos ni movimientos.
BEGIN;
CREATE OR REPLACE FUNCTION public.meses_disponibles_pedidos(
 p_tipo text,p_origen text DEFAULT NULL,p_area text DEFAULT NULL,p_historial text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_rol text:=COALESCE(public.sitra_rol_actual(),''); v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR p_tipo IS NULL THEN RAISE EXCEPTION 'Inicia sesión para consultar períodos.' USING ERRCODE='42501'; END IF;
 IF p_tipo='FICHAS' THEN
  IF v_rol NOT IN ('ADMINISTRADOR','FARMACIA','ENFERMERIA','JEFATURA_FARMACIA') THEN
   RAISE EXCEPTION 'Sin permiso para consultar períodos de fichas.' USING ERRCODE='42501'; END IF;
  IF p_historial IS NOT NULL AND (v_rol NOT IN ('ADMINISTRADOR','FARMACIA') OR p_historial NOT IN ('REGISTRADAS','ATENDIDAS')) THEN
   RAISE EXCEPTION 'Historial no autorizado.' USING ERRCODE='42501'; END IF;
  SELECT COALESCE(jsonb_agg(to_char(mes,'YYYY-MM-DD') ORDER BY mes DESC),'[]') INTO v_resultado FROM (
   SELECT DISTINCT date_trunc('month',d.fecha_creacion AT TIME ZONE 'America/Lima')::date mes
   FROM public.dispensaciones d WHERE public.puede_consultar_ficha_hu006(d.area_origen)
   AND (p_area IS NULL OR p_area='TODAS' OR d.area_origen=p_area)
   AND (p_historial IS NULL OR (p_historial='REGISTRADAS' AND d.solicitado_por=auth.uid())
    OR (p_historial='ATENDIDAS' AND (d.preparado_por=auth.uid() OR d.anulado_por=auth.uid()
     OR EXISTS(SELECT 1 FROM public.operaciones_atencion_ficha op WHERE op.ficha_id=d.id AND op.usuario_id=auth.uid()
      AND op.accion IN ('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO','ANULAR_FICHA'))
     OR EXISTS(SELECT 1 FROM public.auditoria_trazabilidad au WHERE au.entidad_referencia_id=d.id AND au.tabla_referencia='dispensaciones'
      AND au.usuario_id=auth.uid() AND au.tipo_evento IN ('FICHA_EN_PREPARACION','FICHA_DESPACHO_ACTUALIZADO','FICHA_LISTA_PARA_RECOJO','FICHA_ANULADA','FICHA_ANULADA_CON_CONTRAASIENTO')))))
  ) meses;
 ELSIF p_tipo='ABASTECIMIENTO' THEN
  IF v_rol NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
   RAISE EXCEPTION 'Sin permiso para consultar períodos de abastecimiento.' USING ERRCODE='42501'; END IF;
  IF p_origen IS NOT NULL AND p_origen NOT IN ('SOLICITUD_FARMACIA','TRASLADO_ALMACEN') THEN
   RAISE EXCEPTION 'Origen no válido.' USING ERRCODE='22023'; END IF;
  SELECT COALESCE(jsonb_agg(to_char(mes,'YYYY-MM-DD') ORDER BY mes DESC),'[]') INTO v_resultado FROM (
   SELECT DISTINCT date_trunc('month',(CASE WHEN iniciativa='TRASLADO_ALMACEN'
     THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) AT TIME ZONE 'America/Lima')::date mes
   FROM public.pedidos_abastecimiento WHERE p_origen IS NULL OR iniciativa=p_origen
  ) meses;
 ELSE RAISE EXCEPTION 'Tipo de consulta no válido.' USING ERRCODE='22023'; END IF;
 RETURN v_resultado;
END;$$;
REVOKE ALL ON FUNCTION public.meses_disponibles_pedidos(text,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.meses_disponibles_pedidos(text,text,text,text) TO authenticated;

CREATE INDEX IF NOT EXISTS pedidos_abastecimiento_fecha_listado_idx ON public.pedidos_abastecimiento
 ((CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,id DESC);
CREATE OR REPLACE FUNCTION public.consultar_abastecimiento_periodo(
 p_inicio date DEFAULT NULL,p_fin date DEFAULT NULL,p_pedido_id uuid DEFAULT NULL,p_desde integer DEFAULT 0,p_limite integer DEFAULT 200)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar abastecimiento.' USING ERRCODE='42501'; END IF;
 IF p_inicio IS NOT NULL AND p_fin IS NOT NULL AND p_inicio>p_fin THEN
  RAISE EXCEPTION 'La fecha de inicio no puede ser posterior a la de fin.' USING ERRCODE='22023'; END IF;
 WITH pagina AS (
  SELECT p.* FROM public.pedidos_abastecimiento p
  WHERE (p_pedido_id IS NOT NULL AND p.id=p_pedido_id) OR (p_pedido_id IS NULL
   AND (p_inicio IS NULL OR (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END)
     >=(p_inicio::timestamp AT TIME ZONE 'America/Lima'))
   AND (p_fin IS NULL OR (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END)
     <((p_fin+1)::timestamp AT TIME ZONE 'America/Lima')))
  ORDER BY (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,p.id DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limite,200),1),300) OFFSET GREATEST(COALESCE(p_desde,0),0)
 )
 SELECT COALESCE(jsonb_agg(to_jsonb(p)||jsonb_build_object(
  'solicitante',jsonb_build_object('nombre',s.nombre,'rol',s.rol),
  'responsable_almacen',jsonb_build_object('nombre',a.nombre),
  'responsable_farmacia',jsonb_build_object('nombre',f.nombre),
  'cancelado_por_perfil',jsonb_build_object('nombre',c.nombre),
  'rechazado_por_perfil',jsonb_build_object('nombre',r.nombre),
  'items',COALESCE((SELECT jsonb_agg(to_jsonb(i)||jsonb_build_object('medicamento',to_jsonb(m)) ORDER BY i.id)
    FROM public.pedidos_abastecimiento_items i JOIN public.medicamentos m ON m.id=i.medicamento_id WHERE i.pedido_id=p.id),'[]'::jsonb))
  ORDER BY (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,p.id DESC),'[]'::jsonb)
 INTO v_resultado FROM pagina p
 LEFT JOIN public.profiles s ON s.id=p.solicitante_id LEFT JOIN public.profiles a ON a.id=p.responsable_almacen_id
 LEFT JOIN public.profiles f ON f.id=p.responsable_farmacia_id LEFT JOIN public.profiles c ON c.id=p.cancelado_por
 LEFT JOIN public.profiles r ON r.id=p.rechazado_por;
 RETURN v_resultado;
END;$$;
REVOKE ALL ON FUNCTION public.consultar_abastecimiento_periodo(date,date,uuid,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_abastecimiento_periodo(date,date,uuid,integer,integer) TO authenticated;

-- Los contadores de fichas deben corresponder también al período seleccionado.
DO $m$
DECLARE firma text; ddl text;
 antiguo text:='AND (v_area IS NULL OR d.area_origen=v_area)';
 nuevo text:='AND (v_area IS NULL OR d.area_origen=v_area)
      -- periodo_contexto_peru
      AND (p_fecha_inicio IS NULL OR d.fecha_creacion >= (p_fecha_inicio::timestamp AT TIME ZONE ''America/Lima''))
      AND (p_fecha_fin IS NULL OR d.fecha_creacion < ((p_fecha_fin+1)::timestamp AT TIME ZONE ''America/Lima''))';
BEGIN
 FOREACH firma IN ARRAY ARRAY[
 'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
 'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)'] LOOP
  ddl:=pg_get_functiondef(firma::regprocedure);
  IF position('periodo_contexto_peru' IN ddl)>0 THEN CONTINUE; END IF;
  IF position(antiguo IN ddl)=0 THEN RAISE EXCEPTION 'Contexto inesperado en %. No se modificó.',firma; END IF;
  EXECUTE replace(ddl,antiguo,nuevo);
 END LOOP;
END;$m$;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Fuente incremental: migracion_arrastre_mensual_pedidos_2026_12_01.sql
-- Un mes seleccionado + solo pendientes del mes inmediatamente anterior.
BEGIN;
CREATE OR REPLACE FUNCTION public.fecha_pedido_en_periodo(
 p_fecha timestamptz,p_estado text,p_inicio date,p_fin date,p_arrastre boolean)
RETURNS boolean LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT (p_inicio IS NULL OR p_fecha >= (p_inicio::timestamp AT TIME ZONE 'America/Lima'))
     AND (p_fin IS NULL OR p_fecha < ((p_fin+1)::timestamp AT TIME ZONE 'America/Lima'))
 OR (COALESCE(p_arrastre,false) AND p_inicio IS NOT NULL AND p_fin IS NOT NULL
     AND p_inicio=date_trunc('month',p_inicio)::date
     AND p_fin=(p_inicio+interval '1 month'-interval '1 day')::date
     AND p_estado IN ('SOLICITADO','PENDIENTE','EN_PREPARACION','LISTO_PARA_RECOJO','LISTO')
     AND p_fecha >= ((p_inicio-interval '1 month')::timestamp AT TIME ZONE 'America/Lima')
     AND p_fecha < (p_inicio::timestamp AT TIME ZONE 'America/Lima'));
$$;
REVOKE ALL ON FUNCTION public.fecha_pedido_en_periodo(timestamptz,text,date,date,boolean) FROM PUBLIC,anon,authenticated;

-- Copias de consulta: conservan los filtros, roles, proyecciones e historial
-- existentes; las RPC anteriores siguen disponibles sin cambiar de firma.
DO $m$
DECLARE firma text; ddl text; nuevo_nombre text; patron text; n integer;
BEGIN
 patron:=$rx$(AND|WHERE) \(p_fecha_inicio IS NULL OR d\.fecha_creacion >= \(p_fecha_inicio::timestamp AT TIME ZONE 'America/Lima'\)\)\s+AND \(p_fecha_fin IS NULL OR d\.fecha_creacion < \(\(p_fecha_fin\s*\+\s*1\)::timestamp AT TIME ZONE 'America/Lima'\)\)$rx$;
 FOREACH firma IN ARRAY ARRAY[
 'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
 'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)'] LOOP
  ddl:=pg_get_functiondef(firma::regprocedure);
  nuevo_nombre:=CASE WHEN firma LIKE '%historial%' THEN 'consultar_historial_farmacia_periodo_hu006' ELSE 'consultar_fichas_periodo_hu006' END;
  ddl:=replace(ddl,split_part(firma,'(',1),'public.'||nuevo_nombre);
  IF position('p_fecha_fin date DEFAULT NULL::date)' IN ddl)=0 THEN RAISE EXCEPTION 'Firma inesperada: %',firma; END IF;
  ddl:=replace(ddl,'p_fecha_fin date DEFAULT NULL::date)','p_fecha_fin date DEFAULT NULL::date, p_incluir_arrastre boolean DEFAULT false)');
  SELECT count(*) INTO n FROM regexp_matches(ddl,patron,'g');
  IF n<>2 THEN RAISE EXCEPTION 'Se esperaban 2 filtros de fecha en %, encontrados %',firma,n; END IF;
  ddl:=regexp_replace(ddl,patron,$rep$\1 public.fecha_pedido_en_periodo(d.fecha_creacion,d.estado,p_fecha_inicio,p_fecha_fin,p_incluir_arrastre)$rep$,'g');
  EXECUTE ddl;
 END LOOP;
END;$m$;
REVOKE ALL ON FUNCTION public.consultar_fichas_periodo_hu006(text,text,text,text,text,text,integer,integer,date,date,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_fichas_periodo_hu006(text,text,text,text,text,text,integer,integer,date,date,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.consultar_historial_farmacia_periodo_hu006(text,text,text,text,text,text,text,integer,integer,date,date,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_historial_farmacia_periodo_hu006(text,text,text,text,text,text,text,integer,integer,date,date,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.consultar_abastecimiento_periodo_arrastre(
 p_inicio date DEFAULT NULL,p_fin date DEFAULT NULL,p_pedido_id uuid DEFAULT NULL,
 p_desde integer DEFAULT 0,p_limite integer DEFAULT 200,p_incluir_arrastre boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar abastecimiento.' USING ERRCODE='42501'; END IF;
 IF p_inicio IS NOT NULL AND p_fin IS NOT NULL AND p_inicio>p_fin THEN
  RAISE EXCEPTION 'La fecha de inicio no puede ser posterior a la de fin.' USING ERRCODE='22023'; END IF;
 WITH pagina AS (
  SELECT p.* FROM public.pedidos_abastecimiento p
  WHERE (p_pedido_id IS NOT NULL AND p.id=p_pedido_id) OR (p_pedido_id IS NULL AND public.fecha_pedido_en_periodo(
   CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END,
   CASE WHEN estado='LISTO' AND COALESCE(confirmado_farmacia,false) THEN 'COMPLETADO' ELSE estado END,
   p_inicio,p_fin,p_incluir_arrastre))
  ORDER BY (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,p.id DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limite,200),1),300) OFFSET GREATEST(COALESCE(p_desde,0),0)
 )
 SELECT COALESCE(jsonb_agg(to_jsonb(p)||jsonb_build_object(
  'solicitante',jsonb_build_object('nombre',s.nombre,'rol',s.rol),
  'responsable_almacen',jsonb_build_object('nombre',a.nombre),
  'responsable_farmacia',jsonb_build_object('nombre',f.nombre),
  'cancelado_por_perfil',jsonb_build_object('nombre',c.nombre),
  'rechazado_por_perfil',jsonb_build_object('nombre',r.nombre),
  'items',COALESCE((SELECT jsonb_agg(to_jsonb(i)||jsonb_build_object('medicamento',to_jsonb(m)) ORDER BY i.id)
   FROM public.pedidos_abastecimiento_items i JOIN public.medicamentos m ON m.id=i.medicamento_id WHERE i.pedido_id=p.id),'[]'::jsonb))
  ORDER BY (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,p.id DESC),'[]'::jsonb)
 INTO v_resultado FROM pagina p
 LEFT JOIN public.profiles s ON s.id=p.solicitante_id LEFT JOIN public.profiles a ON a.id=p.responsable_almacen_id
 LEFT JOIN public.profiles f ON f.id=p.responsable_farmacia_id LEFT JOIN public.profiles c ON c.id=p.cancelado_por
 LEFT JOIN public.profiles r ON r.id=p.rechazado_por;
 RETURN v_resultado;
END;$$;
REVOKE ALL ON FUNCTION public.consultar_abastecimiento_periodo_arrastre(date,date,uuid,integer,integer,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_abastecimiento_periodo_arrastre(date,date,uuid,integer,integer,boolean) TO authenticated;

-- Los avisos del inicio solo cuentan pendientes del mes real actual y anterior.
DO $m$
DECLARE ddl text;
BEGIN
 ddl:=pg_get_functiondef('public.resumen_avisos_home(text)'::regprocedure);
 IF position('resumen_periodo_dos_meses' IN ddl)=0 THEN
  IF position('), grupos AS (' IN ddl)=0 OR position('FROM pendientes GROUP BY' IN ddl)=0 THEN
   RAISE EXCEPTION 'Resumen de avisos inesperado; no se cambió.'; END IF;
  ddl:=replace(ddl,'d.fecha_listo_recojo','d.fecha_creacion');
  ddl:=replace(ddl,'p.fecha_listo','(CASE WHEN p.iniciativa=''TRASLADO_ALMACEN'' THEN COALESCE(p.fecha_despacho,p.fecha_solicitud) ELSE p.fecha_solicitud END)');
  ddl:=replace(ddl,'), grupos AS (','), pendientes_periodo AS (
    -- resumen_periodo_dos_meses
    SELECT * FROM pendientes WHERE fecha >= ((date_trunc(''month'',now() AT TIME ZONE ''America/Lima'')-interval ''1 month'') AT TIME ZONE ''America/Lima'')
      AND fecha < ((date_trunc(''month'',now() AT TIME ZONE ''America/Lima'')+interval ''1 month'') AT TIME ZONE ''America/Lima'')
  ), grupos AS (');
  ddl:=replace(ddl,'FROM pendientes GROUP BY','FROM pendientes_periodo GROUP BY');
  EXECUTE ddl;
 END IF;
END;$m$;
NOTIFY pgrst,'reload schema';
COMMIT;


-- Preferencia compartida de período por cuenta — 01/12/2026
-- Preferencia visual de la cuenta; no es un movimiento clínico ni de inventario.
BEGIN;
CREATE TABLE IF NOT EXISTS public.preferencias_periodo_pedidos (
 usuario_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 fecha_inicio date,
 fecha_fin date,
 actualizado_en timestamptz NOT NULL DEFAULT now(),
 CHECK (fecha_inicio IS NULL OR fecha_fin IS NULL OR fecha_inicio<=fecha_fin),
 CHECK (fecha_inicio IS NOT NULL OR fecha_fin IS NOT NULL)
);
ALTER TABLE public.preferencias_periodo_pedidos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.preferencias_periodo_pedidos FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.obtener_periodo_pedidos_usuario()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','ENFERMERIA','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar preferencias.' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('inicio',fecha_inicio,'fin',fecha_fin) INTO resultado
 FROM public.preferencias_periodo_pedidos WHERE usuario_id=auth.uid();
 RETURN resultado;
END;$$;
CREATE OR REPLACE FUNCTION public.guardar_periodo_pedidos_usuario(p_inicio date,p_fin date,p_usuario_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE inicio date:=p_inicio; fin date:=p_fin;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','ENFERMERIA','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para guardar preferencias.' USING ERRCODE='42501'; END IF;
 IF p_usuario_id IS DISTINCT FROM auth.uid() THEN
  RAISE EXCEPTION 'La sesión cambió. Vuelve a seleccionar el período.' USING ERRCODE='42501'; END IF;
 IF inicio IS NULL AND fin IS NULL THEN
  inicio:=date_trunc('month',now() AT TIME ZONE 'America/Lima')::date;
  fin:=(inicio+interval '1 month'-interval '1 day')::date;
 END IF;
 IF (inicio IS NOT NULL AND (inicio<date '1900-01-01' OR inicio>date '2100-12-31'))
  OR (fin IS NOT NULL AND (fin<date '1900-01-01' OR fin>date '2100-12-31'))
  OR (inicio IS NOT NULL AND fin IS NOT NULL AND inicio>fin) THEN
  RAISE EXCEPTION 'El período de consulta no es válido.' USING ERRCODE='22023'; END IF;
 INSERT INTO public.preferencias_periodo_pedidos(usuario_id,fecha_inicio,fecha_fin)
 VALUES(auth.uid(),inicio,fin) ON CONFLICT(usuario_id) DO UPDATE
 SET fecha_inicio=excluded.fecha_inicio,fecha_fin=excluded.fecha_fin,actualizado_en=clock_timestamp();
END;$$;
REVOKE ALL ON FUNCTION public.obtener_periodo_pedidos_usuario() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.guardar_periodo_pedidos_usuario(date,date,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.obtener_periodo_pedidos_usuario() TO authenticated;
GRANT EXECUTE ON FUNCTION public.guardar_periodo_pedidos_usuario(date,date,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- Gestión de laboratorios — 03/12/2026
BEGIN;
-- Catálogo compartido sin modificar los contratos de texto de medicamentos/lotes.
CREATE OR REPLACE FUNCTION public.clave_laboratorio(p_nombre text)
RETURNS text LANGUAGE sql IMMUTABLE STRICT SET search_path='' AS $$
 SELECT translate(upper(regexp_replace(btrim(p_nombre),'\s+',' ','g')),'ÁÉÍÓÚÜ','AEIOUU');
$$;
REVOKE ALL ON FUNCTION public.clave_laboratorio(text) FROM PUBLIC,anon,authenticated;
CREATE TABLE public.laboratorios (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 nombre text NOT NULL CHECK(length(btrim(nombre)) BETWEEN 1 AND 120),
 clave text GENERATED ALWAYS AS (public.clave_laboratorio(nombre)) STORED UNIQUE,
 creado_en timestamptz NOT NULL DEFAULT now(),
 actualizado_en timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.laboratorios ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.laboratorios FROM PUBLIC,anon,authenticated;
-- Importar solo nombres existentes. No cambiar stock, lotes ni su historial.
INSERT INTO public.laboratorios(nombre)
SELECT min(regexp_replace(btrim(nombre),'\s+',' ','g')) FROM (
 SELECT laboratorio AS nombre FROM public.medicamentos
 UNION ALL SELECT laboratorio FROM public.lotes
) src WHERE nullif(btrim(nombre),'') IS NOT NULL
GROUP BY public.clave_laboratorio(nombre);

CREATE OR REPLACE FUNCTION public.listar_laboratorios()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF public.sitra_rol_actual() IS NULL THEN RAISE EXCEPTION 'Inicia sesión con una cuenta activa.' USING ERRCODE='42501'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'nombre',nombre) ORDER BY nombre),'[]'::jsonb) FROM public.laboratorios);
END;$$;

CREATE OR REPLACE FUNCTION public.guardar_laboratorio(p_nombre text,p_id uuid DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE anterior public.laboratorios; actual public.laboratorios; nombre_nuevo text;
 meds integer:=0; lotes integer:=0;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN
  RAISE EXCEPTION 'Solo Almacén o Administración puede gestionar laboratorios.' USING ERRCODE='42501'; END IF;
 nombre_nuevo:=regexp_replace(btrim(p_nombre),'\s+',' ','g');
 IF nombre_nuevo IS NULL OR length(nombre_nuevo) NOT BETWEEN 1 AND 120 THEN
  RAISE EXCEPTION 'Ingresa un nombre de laboratorio de hasta 120 caracteres.' USING ERRCODE='22023'; END IF;
 IF p_id IS NULL THEN
  INSERT INTO public.laboratorios(nombre) VALUES(nombre_nuevo) RETURNING * INTO actual;
 ELSE
  SELECT * INTO anterior FROM public.laboratorios WHERE id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El laboratorio ya no está disponible.'; END IF;
  UPDATE public.laboratorios SET nombre=nombre_nuevo,actualizado_en=now() WHERE id=p_id RETURNING * INTO actual;
  -- Corregir solo nombres actuales; jamás reescribir instantáneas de auditoría.
  UPDATE public.medicamentos SET laboratorio=actual.nombre WHERE public.clave_laboratorio(laboratorio)=anterior.clave;
  GET DIAGNOSTICS meds=ROW_COUNT;
  UPDATE public.lotes SET laboratorio=actual.nombre WHERE public.clave_laboratorio(laboratorio)=anterior.clave;
  GET DIAGNOSTICS lotes=ROW_COUNT;
 END IF;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_anterior,estado_nuevo,descripcion,detalles_extra)
 VALUES(CASE WHEN p_id IS NULL THEN 'LABORATORIO_CREADO' ELSE 'LABORATORIO_EDITADO' END,actual.id,'laboratorios',auth.uid(),
  CASE WHEN p_id IS NULL THEN NULL ELSE to_jsonb(anterior) END,to_jsonb(actual),'Gestión de laboratorio: '||actual.nombre,
  jsonb_build_object('medicamentos_actualizados',meds,'lotes_actualizados',lotes));
 RETURN actual.id;
EXCEPTION WHEN unique_violation THEN
 RAISE EXCEPTION 'Ya existe un laboratorio con ese nombre.' USING ERRCODE='23505';
END;$$;

CREATE OR REPLACE FUNCTION public.sincronizar_nombre_laboratorio()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE registrado public.laboratorios;
BEGIN
 IF nullif(btrim(NEW.laboratorio),'') IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio);
 IF NOT FOUND THEN
  INSERT INTO public.laboratorios(nombre) VALUES(regexp_replace(btrim(NEW.laboratorio),'\s+',' ','g'))
  ON CONFLICT(clave) DO NOTHING RETURNING * INTO registrado;
  IF registrado.id IS NULL THEN
   SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio);
  ELSIF auth.uid() IS NOT NULL THEN
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_nuevo,descripcion)
   VALUES('LABORATORIO_CREADO',registrado.id,'laboratorios',auth.uid(),to_jsonb(registrado),'Laboratorio registrado desde '||TG_TABLE_NAME);
  END IF;
 END IF;
 NEW.laboratorio:=registrado.nombre;
 RETURN NEW;
END;$$;
CREATE TRIGGER medicamentos_catalogo_laboratorio BEFORE INSERT OR UPDATE OF laboratorio ON public.medicamentos FOR EACH ROW EXECUTE FUNCTION public.sincronizar_nombre_laboratorio();
CREATE TRIGGER lotes_catalogo_laboratorio BEFORE INSERT OR UPDATE OF laboratorio ON public.lotes FOR EACH ROW EXECUTE FUNCTION public.sincronizar_nombre_laboratorio();
REVOKE ALL ON FUNCTION public.sincronizar_nombre_laboratorio() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.listar_laboratorios() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.guardar_laboratorio(text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.listar_laboratorios() TO authenticated;
GRANT EXECUTE ON FUNCTION public.guardar_laboratorio(text,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- HU-025: Kardex por producto, lotes y cronología — 03/12/2026
BEGIN;
-- Solo lectura: mismas reglas de tránsito y disponibilidad de HU-023.
CREATE VIEW public.kardex_saldos_lote AS
WITH transito AS (
 SELECT d.lote_id,
 coalesce(sum(CASE WHEN p.despacho_en_transito THEN d.cantidad-d.cantidad_recibida-d.cantidad_devuelta ELSE 0 END),0)::bigint nuevo,
 coalesce(sum(CASE WHEN NOT p.despacho_en_transito THEN d.cantidad-d.cantidad_devuelta ELSE 0 END),0)::bigint legado
 FROM public.pedido_abastecimiento_despachos d
 JOIN public.pedidos_abastecimiento_items i ON i.id=d.item_id
 JOIN public.pedidos_abastecimiento p ON p.id=i.pedido_id
 WHERE p.estado='LISTO' AND NOT p.confirmado_farmacia GROUP BY d.lote_id
), saldos AS (
 SELECT lote_id,coalesce(sum(cantidad) FILTER(WHERE area_codigo='ALMACEN'),0)::bigint almacen,
 coalesce(sum(cantidad) FILTER(WHERE area_codigo='FARMACIA'),0)::bigint farmacia,
 bool_or(area_codigo='ALMACEN') en_almacen
 FROM public.inventario_stock GROUP BY lote_id
)
SELECT l.*,coalesce(s.almacen,0) almacen_fisico,
 greatest(coalesce(s.farmacia,0)-coalesce(t.legado,0),0) farmacia_fisico,
 coalesce(t.nuevo,0)+coalesce(t.legado,0) en_transito,
 CASE WHEN m.activo AND l.activo AND l.fecha_vencimiento>CURRENT_DATE THEN coalesce(s.almacen,0) ELSE 0 END almacen_disponible,
 CASE WHEN m.activo AND l.activo AND l.fecha_vencimiento>CURRENT_DATE THEN greatest(coalesce(s.farmacia,0)-coalesce(t.legado,0),0) ELSE 0 END farmacia_disponible,
 coalesce(t.legado,0)>coalesce(s.farmacia,0) pendiente_conciliacion,
 coalesce(s.en_almacen,false) en_almacen,
 l.fecha_vencimiento-CURRENT_DATE dias_vencimiento,
 m.requiere_cadena_frio
FROM public.lotes l JOIN public.medicamentos m ON m.id=l.medicamento_id
LEFT JOIN saldos s ON s.lote_id=l.id LEFT JOIN transito t ON t.lote_id=l.id;
REVOKE ALL ON public.kardex_saldos_lote FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.validar_consulta_kardex() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN','JEFATURA_FARMACIA') THEN
 RAISE EXCEPTION 'Solo Almacén, Jefatura o Administración puede consultar el Kardex.' USING ERRCODE='42501'; END IF;
END;$$;
REVOKE ALL ON FUNCTION public.validar_consulta_kardex() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.consultar_catalogo_kardex(
 p_busqueda text DEFAULT '',p_laboratorio text DEFAULT NULL,p_familia text DEFAULT NULL,
 p_filtro text DEFAULT 'TODOS',p_desde integer DEFAULT 0,p_limite integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE resultado jsonb;
BEGIN
 PERFORM public.validar_consulta_kardex();
 IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Paginación inválida.'; END IF;
 IF p_filtro NOT IN ('TODOS','CON_STOCK','FEFO','FRIO','BAJO_STOCK') THEN RAISE EXCEPTION 'Filtro inválido.'; END IF;
 WITH base AS (
 SELECT m.*,substring(upper(m.cod_art) from '^FARM-[A-Z]{3}') familia,
 coalesce(s.almacen,0) almacen_fisico,coalesce(s.farmacia,0) farmacia_fisico,coalesce(s.transito,0) en_transito,
 coalesce(s.ad,0) almacen_disponible,coalesce(s.fd,0) farmacia_disponible,
 coalesce(s.lotes,0) lotes,coalesce(s.fefo,0) lotes_fefo,coalesce(s.frio,0) lotes_frio,
 coalesce(s.bajo,0) lotes_bajo_stock
 FROM public.medicamentos m LEFT JOIN LATERAL (
 SELECT sum(l.almacen_fisico) almacen,sum(l.farmacia_fisico) farmacia,sum(l.en_transito) transito,
 sum(l.almacen_disponible) ad,sum(l.farmacia_disponible) fd,count(*) lotes,
 count(*) FILTER(WHERE l.en_almacen AND l.dias_vencimiento BETWEEN 1 AND 30) fefo,
 count(*) FILTER(WHERE l.en_almacen AND l.requiere_cadena_frio) frio,
 count(*) FILTER(WHERE l.en_almacen AND l.almacen_fisico<=20) bajo
 FROM public.kardex_saldos_lote l WHERE l.medicamento_id=m.id) s ON true
 ), filtrados AS (
 SELECT * FROM base b WHERE
 (nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.nombre_comercial,b.principio_activo,b.cod_art,b.gtin,b.laboratorio) ILIKE '%'||btrim(p_busqueda)||'%'
 OR EXISTS(SELECT 1 FROM public.lotes l WHERE l.medicamento_id=b.id AND l.numero_lote ILIKE '%'||btrim(p_busqueda)||'%'))
 AND (p_laboratorio IS NULL OR public.clave_laboratorio(b.laboratorio)=public.clave_laboratorio(p_laboratorio))
 AND (p_familia IS NULL OR (p_familia='SIN_GRUPO' AND b.familia IS NULL) OR b.familia=p_familia)
 AND (p_filtro='TODOS' OR (p_filtro='CON_STOCK' AND b.almacen_fisico>0) OR (p_filtro='FEFO' AND b.lotes_fefo>0)
 OR (p_filtro='FRIO' AND b.lotes_frio>0) OR (p_filtro='BAJO_STOCK' AND b.lotes_bajo_stock>0))
 ), pagina AS (SELECT * FROM filtrados ORDER BY lower(nombre_comercial),id OFFSET p_desde LIMIT p_limite)
 SELECT jsonb_build_object('productos',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY lower(nombre_comercial),id) FROM pagina p),'[]'),
 'total',(SELECT count(*) FROM filtrados),'desde',p_desde,
 'laboratorios',(SELECT coalesce(jsonb_agg(nombre ORDER BY nombre),'[]') FROM public.laboratorios),
 'familias',(SELECT coalesce(jsonb_agg(familia ORDER BY familia),'[]') FROM (SELECT DISTINCT familia FROM base WHERE familia IS NOT NULL) f)) INTO resultado;
 RETURN resultado;
END;$$;

CREATE FUNCTION public.consultar_lotes_kardex(p_medicamento_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE producto jsonb;
BEGIN
 PERFORM public.validar_consulta_kardex();
 SELECT to_jsonb(m) INTO producto FROM public.medicamentos m WHERE id=p_medicamento_id;
 IF producto IS NULL THEN RAISE EXCEPTION 'El medicamento no está disponible.'; END IF;
 RETURN jsonb_build_object('producto',producto,'lotes',coalesce((SELECT jsonb_agg(to_jsonb(l) ORDER BY fecha_vencimiento,numero_lote,id)
 FROM public.kardex_saldos_lote l WHERE l.medicamento_id=p_medicamento_id),'[]'),
 'meses',coalesce((SELECT jsonb_agg(mes ORDER BY mes DESC) FROM (
 SELECT DISTINCT date_trunc('month',a.fecha AT TIME ZONE 'America/Lima')::date mes
 FROM public.auditoria_trazabilidad a WHERE a.medicamento_id=p_medicamento_id) t),'[]'));
END;$$;

CREATE FUNCTION public.pagina_movimientos_kardex(p_medicamento_id uuid,p_lote_id uuid DEFAULT NULL,
 p_inicio date DEFAULT NULL,p_fin date DEFAULT NULL,p_tipo text DEFAULT NULL,p_busqueda text DEFAULT '',
 p_desde integer DEFAULT 0,p_limite integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE resultado jsonb;
BEGIN
 PERFORM public.validar_consulta_kardex();
 IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Paginación inválida.'; END IF;
 IF p_inicio>p_fin THEN RAISE EXCEPTION 'La fecha inicial no puede ser posterior a la final.'; END IF;
 WITH base AS (
 SELECT a.*,coalesce(l.numero_lote,a.detalles_extra->>'numero_lote') numero_lote,
 u.nombre usuario_nombre,u.rol usuario_rol,p.codigo codigo_pedido,
 coalesce(a.detalles_extra->>'numero_ficha',f.numero_ficha) numero_ficha,
 coalesce(a.detalles_extra->>'documento',a.detalles_extra->>'num_boleta',a.estado_nuevo->>'num_boleta') documento,
 coalesce(a.detalles_extra->>'motivo',a.detalles_extra->>'justificacion',a.detalles_extra->>'motivo_anulacion') motivo,
 coalesce(nullif(a.detalles_extra->'precio_compra','null'),nullif(a.detalles_extra->'costo_compra_lote','null'),nullif(a.estado_nuevo->'precio_compra','null')) costo,
 coalesce(nullif(a.detalles_extra->'precio_unitario_aplicado','null'),nullif(a.detalles_extra->'precio_venta_lote','null'),nullif(a.estado_nuevo->'precio_venta','null')) valor,
 CASE
 WHEN a.tipo_evento IN ('INGRESO_ALMACEN','REGISTRO_MEDICAMENTO_LOTE','INGRESO_LOTE_EXISTENTE','REGISTRO_LOTE','REINGRESO_ANULACION_FICHA') THEN 'ENTRADA'
 WHEN a.tipo_evento IN ('SALIDA_FARMACIA_PREPARACION','CONSUMO_FICHA_AREA','DISPENSACION_AREA') THEN 'SALIDA'
 WHEN a.tipo_evento IN ('SALIDA_A_TRANSITO','TRANSFERENCIA_FARMACIA','TRANSFERENCIA_ALMACEN_FARMACIA','ENVIO_ALMACEN_A_FARMACIA','CONFIRMAR_RECEPCION_FARMACIA','RECHAZAR_ENVIO_FARMACIA','DESPACHO_PEDIDO_ABASTECIMIENTO','CONFIRMAR_RECEPCION_PEDIDO_ABASTECIMIENTO','DESPACHO_PEDIDO','RECEPCION_PEDIDO') THEN 'TRANSFERENCIA'
 WHEN a.tipo_evento LIKE '%DEVOL%' OR a.tipo_evento LIKE '%REINTEGRO%' THEN 'DEVOLUCION'
 WHEN a.tipo_evento LIKE '%CORRECCION%' OR a.tipo_evento LIKE '%AJUSTE%' THEN 'AJUSTE'
 ELSE 'REGISTRO' END naturaleza
 FROM public.auditoria_trazabilidad a
 LEFT JOIN public.profiles u ON u.id=a.usuario_id LEFT JOIN public.lotes l ON l.id=a.lote_id
 LEFT JOIN public.pedidos_abastecimiento p ON p.id=a.entidad_referencia_id
 LEFT JOIN public.dispensaciones f ON f.id=a.entidad_referencia_id
 WHERE a.medicamento_id=p_medicamento_id AND (p_lote_id IS NULL OR a.lote_id=p_lote_id)
 AND (p_inicio IS NULL OR a.fecha>=p_inicio::timestamp AT TIME ZONE 'America/Lima')
 AND (p_fin IS NULL OR a.fecha<(p_fin+1)::timestamp AT TIME ZONE 'America/Lima')
 ), filtrados AS (
 SELECT * FROM base b WHERE (p_tipo IS NULL OR b.naturaleza=p_tipo)
 AND (nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.tipo_evento,b.numero_lote,b.usuario_nombre,b.codigo_pedido,b.numero_ficha,b.documento,b.area_origen,b.area_destino) ILIKE '%'||btrim(p_busqueda)||'%')
 ), pagina AS (SELECT * FROM filtrados ORDER BY fecha DESC,id DESC OFFSET p_desde LIMIT p_limite)
 SELECT jsonb_build_object('total',(SELECT count(*) FROM filtrados),'movimientos',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',id,'tipo_evento',tipo_evento,'naturaleza',naturaleza,'fecha',fecha,'cantidad',cantidad,
 'usuario',usuario_nombre,'rol',usuario_rol,'origen',area_origen,'destino',area_destino,
 'lote_id',lote_id,'numero_lote',numero_lote,'codigo_pedido',codigo_pedido,'numero_ficha',numero_ficha,'documento',documento,'motivo',motivo,
 'costo_unitario',CASE WHEN jsonb_typeof(costo)='number' THEN costo END,
 'costo_total',CASE WHEN jsonb_typeof(costo)='number' AND cantidad IS NOT NULL THEN (costo::text)::numeric*abs(cantidad) END,
 'valor_unitario',CASE WHEN jsonb_typeof(valor)='number' THEN valor END,
 'valor_total',CASE WHEN jsonb_typeof(valor)='number' AND cantidad IS NOT NULL THEN (valor::text)::numeric*abs(cantidad) END,
 'cantidad_anterior',coalesce(estado_anterior->'cantidad',detalles_extra->'cantidad_anterior'),
 'cantidad_nueva',coalesce(estado_nuevo->'cantidad',detalles_extra->'cantidad_nueva')
 ) ORDER BY fecha DESC,id DESC) FROM pagina),'[]')) INTO resultado;
 RETURN resultado;
END;$$;

-- El endpoint anterior tampoco debe exponer metadatos clínicos a otros roles.
CREATE OR REPLACE FUNCTION public.consultar_kardex_medicamento_hu025(p_medicamento_id uuid,p_limite integer DEFAULT 150)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE datos jsonb; lista jsonb:='[]'; desde integer:=0;
 limite integer:=least(greatest(coalesce(p_limite,150),1),500); pagina jsonb;
BEGIN
 LOOP
  datos:=public.pagina_movimientos_kardex(p_medicamento_id,p_desde=>desde,p_limite=>least(limite-desde,100));
  pagina:=datos->'movimientos'; lista:=lista||pagina;
  desde:=desde+jsonb_array_length(pagina);
  EXIT WHEN desde>=limite OR jsonb_array_length(pagina)<least(limite-(desde-jsonb_array_length(pagina)),100);
 END LOOP;
 RETURN coalesce((SELECT jsonb_agg(x || jsonb_build_object('naturaleza_movimiento',x->'naturaleza','fecha_evento',x->'fecha','usuario_nombre',x->'usuario','area_origen',x->'origen','area_destino',x->'destino','descripcion',replace(x->>'tipo_evento','_',' '))) FROM jsonb_array_elements(lista) x),'[]');
END;$$;
CREATE INDEX IF NOT EXISTS auditoria_kardex_producto_fecha ON public.auditoria_trazabilidad(medicamento_id,fecha DESC,id DESC);
REVOKE ALL ON FUNCTION public.consultar_catalogo_kardex(text,text,text,text,integer,integer) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.consultar_lotes_kardex(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.pagina_movimientos_kardex(uuid,uuid,date,date,text,text,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_catalogo_kardex(text,text,text,text,integer,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.consultar_lotes_kardex(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.pagina_movimientos_kardex(uuid,uuid,date,date,text,text,integer,integer) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- Precios por lote y eliminación de laboratorios — 03/12/2026
BEGIN;
CREATE OR REPLACE FUNCTION public.listar_laboratorios() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF public.sitra_rol_actual() IS NULL THEN RAISE EXCEPTION 'Inicia sesión con una cuenta activa.' USING ERRCODE='42501'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'nombre',l.nombre,
 'medicamentos_activos',(SELECT count(*) FROM public.medicamentos m WHERE m.activo AND public.clave_laboratorio(m.laboratorio)=l.clave)) ORDER BY l.nombre),'[]') FROM public.laboratorios l);
END;$$;

CREATE FUNCTION public.resumen_vinculos_laboratorio(p_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE l public.laboratorios;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'No puedes gestionar laboratorios.' USING ERRCODE='42501'; END IF;
 SELECT * INTO l FROM public.laboratorios WHERE id=p_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'El laboratorio no está disponible.'; END IF;
 RETURN jsonb_build_object('nombre',l.nombre,
 'activos',(SELECT count(*) FROM public.medicamentos WHERE activo AND public.clave_laboratorio(laboratorio)=l.clave),
 'inactivos',(SELECT count(*) FROM public.medicamentos WHERE NOT activo AND public.clave_laboratorio(laboratorio)=l.clave),
 'lotes',(SELECT count(*) FROM public.lotes WHERE public.clave_laboratorio(laboratorio)=l.clave),
 'areas',coalesce((SELECT jsonb_object_agg(area_codigo,n) FROM (
 SELECT s.area_codigo,count(DISTINCT s.lote_id) n FROM public.inventario_stock s JOIN public.lotes lo ON lo.id=s.lote_id
 WHERE public.clave_laboratorio(lo.laboratorio)=l.clave GROUP BY s.area_codigo) a),'{}'));
END;$$;

CREATE FUNCTION public.eliminar_laboratorio(p_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE l public.laboratorios; relaciones jsonb;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'No puedes eliminar laboratorios.' USING ERRCODE='42501'; END IF;
 SELECT * INTO l FROM public.laboratorios WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El laboratorio ya no está disponible.'; END IF;
 relaciones:=public.resumen_vinculos_laboratorio(p_id);
 IF (relaciones->>'activos')::int>0 THEN RAISE EXCEPTION 'No se puede eliminar: tiene medicamentos activos.'; END IF;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
 estado_anterior,estado_nuevo,descripcion,detalles_extra)
 VALUES('LABORATORIO_ELIMINADO',l.id,'laboratorios',auth.uid(),to_jsonb(l),NULL,'Laboratorio eliminado: '||l.nombre,relaciones);
 DELETE FROM public.laboratorios WHERE id=p_id;
 -- Los nombres de medicamentos inactivos, lotes y documentos históricos se conservan.
END;$$;

-- Las altas/ediciones y la eliminación se coordinan sin perder vínculos concurrentes.
CREATE OR REPLACE FUNCTION public.sincronizar_nombre_laboratorio()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE registrado public.laboratorios;
BEGIN
 IF nullif(btrim(NEW.laboratorio),'') IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio) FOR KEY SHARE;
 IF NOT FOUND THEN
  INSERT INTO public.laboratorios(nombre) VALUES(regexp_replace(btrim(NEW.laboratorio),'\s+',' ','g'))
  ON CONFLICT(clave) DO NOTHING RETURNING * INTO registrado;
  IF registrado.id IS NULL THEN
   SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio) FOR KEY SHARE;
  ELSIF auth.uid() IS NOT NULL THEN
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_nuevo,descripcion)
   VALUES('LABORATORIO_CREADO',registrado.id,'laboratorios',auth.uid(),to_jsonb(registrado),'Laboratorio registrado desde '||TG_TABLE_NAME);
  END IF;
 END IF;
 NEW.laboratorio:=registrado.nombre;
 RETURN NEW;
END;$$;
DROP TRIGGER medicamentos_catalogo_laboratorio ON public.medicamentos;
CREATE TRIGGER medicamentos_catalogo_laboratorio BEFORE INSERT OR UPDATE OF laboratorio,activo ON public.medicamentos FOR EACH ROW EXECUTE FUNCTION public.sincronizar_nombre_laboratorio();

CREATE FUNCTION public.editar_medicamento_con_precios(p_id uuid,p_datos jsonb,
 p_lote_id uuid DEFAULT NULL,p_compra numeric DEFAULT NULL,p_venta numeric DEFAULT NULL,
 p_anteriores jsonb DEFAULT NULL,p_motivo text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE antes public.medicamentos; nuevo public.medicamentos; lote public.lotes; despues public.lotes;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'Solo Almacén o Administración puede editar medicamentos.' USING ERRCODE='42501'; END IF;
 IF p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_datos) k WHERE k NOT IN
 ('gtin','nombre_comercial','principio_activo','presentacion','laboratorio','cod_art','precio_kairos','registro_sanitario','unidad_presentacion','cantidad_por_presentacion','requiere_cadena_frio','temperatura_min','temperatura_max','categoria','activo')) THEN RAISE EXCEPTION 'Datos de medicamento inválidos.'; END IF;
 SELECT * INTO antes FROM public.medicamentos WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no está disponible.'; END IF;
 nuevo:=jsonb_populate_record(antes,p_datos);
 IF nullif(btrim(nuevo.nombre_comercial),'') IS NULL OR nullif(btrim(nuevo.gtin),'') IS NULL OR nuevo.cantidad_por_presentacion<=0 THEN RAISE EXCEPTION 'Completa el nombre, GTIN y unidades por presentación.'; END IF;
 IF nuevo.requiere_cadena_frio AND nuevo.temperatura_min>nuevo.temperatura_max THEN RAISE EXCEPTION 'La temperatura mínima debe ser menor o igual a la máxima.'; END IF;
 IF nuevo.precio_kairos<0 THEN RAISE EXCEPTION 'El precio de referencia no puede ser negativo.'; END IF;
 IF p_lote_id IS NOT NULL THEN
  SELECT * INTO lote FROM public.lotes WHERE id=p_lote_id AND medicamento_id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El lote no pertenece a este medicamento.'; END IF;
  IF p_compra<0 OR p_venta<0 THEN RAISE EXCEPTION 'Los precios no pueden ser negativos.'; END IF;
  IF p_anteriores IS DISTINCT FROM jsonb_build_object('compra',lote.precio_compra,'venta',lote.precio_venta) THEN RAISE EXCEPTION 'Los precios cambiaron en otra sesión. Actualiza antes de guardar.' USING ERRCODE='40001'; END IF;
  IF lote.precio_compra IS DISTINCT FROM p_compra OR lote.precio_venta IS DISTINCT FROM p_venta THEN
   IF p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Indica el motivo del cambio de precios.'; END IF;
   UPDATE public.lotes SET precio_compra=p_compra,precio_venta=p_venta WHERE id=p_lote_id RETURNING * INTO despues;
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,
    estado_anterior,estado_nuevo,descripcion,detalles_extra)
   VALUES('PRECIOS_LOTE_ACTUALIZADOS',p_id,p_lote_id,auth.uid(),p_lote_id,'lotes',to_jsonb(lote),to_jsonb(despues),
    'Actualización de precios del lote',jsonb_build_object('motivo',btrim(p_motivo),'numero_lote',lote.numero_lote));
  END IF;
 END IF;
 UPDATE public.medicamentos SET gtin=nuevo.gtin,nombre_comercial=nuevo.nombre_comercial,principio_activo=nuevo.principio_activo,
 presentacion=nuevo.presentacion,laboratorio=nuevo.laboratorio,cod_art=nuevo.cod_art,precio_kairos=nuevo.precio_kairos,
 registro_sanitario=nuevo.registro_sanitario,unidad_presentacion=nuevo.unidad_presentacion,cantidad_por_presentacion=nuevo.cantidad_por_presentacion,
 requiere_cadena_frio=nuevo.requiere_cadena_frio,temperatura_min=nuevo.temperatura_min,temperatura_max=nuevo.temperatura_max,categoria=nuevo.categoria,activo=nuevo.activo
 WHERE id=p_id RETURNING * INTO nuevo;
 IF to_jsonb(antes) IS DISTINCT FROM to_jsonb(nuevo) THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,usuario_id,entidad_referencia_id,tabla_referencia,estado_anterior,estado_nuevo,descripcion)
  VALUES('MEDICAMENTO_EDITADO',p_id,auth.uid(),p_id,'medicamentos',to_jsonb(antes),to_jsonb(nuevo),'Edición de ficha técnica del medicamento');
 END IF;
EXCEPTION WHEN unique_violation THEN
 RAISE EXCEPTION 'El GTIN o código interno ya está registrado.' USING ERRCODE='23505';
END;$$;
REVOKE ALL ON FUNCTION public.resumen_vinculos_laboratorio(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.eliminar_laboratorio(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.editar_medicamento_con_precios(uuid,jsonb,uuid,numeric,numeric,jsonb,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resumen_vinculos_laboratorio(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.eliminar_laboratorio(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.editar_medicamento_con_precios(uuid,jsonb,uuid,numeric,numeric,jsonb,text) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- Edición integral de lote: reutiliza HU024 para cantidades y conserva originales.
BEGIN;
CREATE OR REPLACE FUNCTION public.editar_lote_kardex(p_lote_id uuid,p_numero text,p_vencimiento date,
 p_compra numeric,p_total integer,p_ubicacion text,p_motivo text,p_version text,p_operacion_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); antes public.lotes; despues public.lotes; op record;
 datos jsonb; resultado jsonb; vigente integer; ajuste jsonb;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'No puedes editar lotes.' USING ERRCODE='42501'; END IF;
 IF p_operacion_id IS NULL OR p_numero IS NULL OR length(btrim(p_numero)) NOT BETWEEN 1 AND 100
 OR p_vencimiento IS NULL OR p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000
 OR p_total<0 OR p_compra<0 OR p_compra>99999999.99 OR p_compra::text IN ('NaN','Infinity','-Infinity') THEN RAISE EXCEPTION 'Revisa los datos y la justificación del cambio.'; END IF;
 datos:=jsonb_build_object('numero',upper(btrim(p_numero)),'vencimiento',p_vencimiento,'compra',p_compra,
 'total',p_total,'ubicacion',p_ubicacion,'motivo',btrim(p_motivo),'version',p_version,'lote',p_lote_id);
 PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||p_operacion_id::text,0));
 SELECT * INTO op FROM public.operaciones_ingreso_lote WHERE usuario_id=actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF op.accion<>'EDICION_KARDEX' OR op.datos<>datos THEN RAISE EXCEPTION 'La clave pertenece a otra operación.'; END IF;
  RETURN op.resultado;
 END IF;
 LOCK TABLE public.inventario_stock IN EXCLUSIVE MODE;
 SELECT * INTO antes FROM public.lotes WHERE id=p_lote_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El lote ya no está disponible.'; END IF;
 IF p_version IS NULL OR p_version<>public.huella_ingreso_lote(p_lote_id) THEN RAISE EXCEPTION 'El lote o stock cambió. Vuelve a abrir la edición y revisa los datos.' USING ERRCODE='40001'; END IF;
 IF antes.fecha_fabricacion>p_vencimiento THEN RAISE EXCEPTION 'El vencimiento no puede ser anterior a la fabricación.'; END IF;
 IF EXISTS(SELECT 1 FROM public.lotes WHERE medicamento_id=antes.medicamento_id AND id<>p_lote_id AND upper(btrim(numero_lote))=upper(btrim(p_numero))) THEN RAISE EXCEPTION 'Ese número de lote ya existe para este medicamento.'; END IF;
 SELECT cantidad_registrada INTO vigente FROM public.ingresos_lote WHERE lote_id=p_lote_id;
 IF NOT FOUND THEN
  SELECT CASE WHEN count(*)=1 THEN max(cantidad) END INTO vigente FROM public.auditoria_trazabilidad WHERE lote_id=p_lote_id AND tipo_evento='INGRESO_ALMACEN';
 END IF;
 IF vigente IS NULL AND p_total IS NOT NULL THEN RAISE EXCEPTION 'El ingreso original requiere conciliación; no se puede inferir del stock restante.'; END IF;
 IF p_total IS NOT NULL AND p_total IS DISTINCT FROM vigente THEN
  ajuste:=public.corregir_ingreso_lote_hu024(p_lote_id,p_total,p_ubicacion,p_motivo,p_version,p_operacion_id);
 END IF;
 UPDATE public.lotes SET numero_lote=upper(btrim(p_numero)),fecha_vencimiento=p_vencimiento,precio_compra=p_compra
 WHERE id=p_lote_id RETURNING * INTO despues;
 IF to_jsonb(antes) IS DISTINCT FROM to_jsonb(despues) THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,
   estado_anterior,estado_nuevo,descripcion,detalles_extra)
  VALUES('CORRECCION_DATOS_LOTE',antes.medicamento_id,p_lote_id,actor,p_lote_id,'lotes',to_jsonb(antes),to_jsonb(despues),
   'Corrección de datos del lote',jsonb_build_object('motivo',btrim(p_motivo),'numero_lote_anterior',antes.numero_lote,'numero_lote',despues.numero_lote));
 END IF;
 resultado:=jsonb_build_object('lote_id',p_lote_id,'ajuste',ajuste);
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(actor,p_operacion_id,p_lote_id,'EDICION_KARDEX',datos,resultado)
 ON CONFLICT(usuario_id,operacion_id) DO UPDATE SET accion=EXCLUDED.accion,datos=EXCLUDED.datos,resultado=EXCLUDED.resultado;
 RETURN resultado;
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Ese número de lote ya existe para este medicamento.' USING ERRCODE='23505';
END;$$;
REVOKE ALL ON FUNCTION public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- Fuente incremental: migracion_hu028_dashboard_jefatura_2026_12_03.sql
-- HU028. Solo agregados y consultas de supervisión; sin escritura de operaciones.
BEGIN;
CREATE OR REPLACE FUNCTION public.validar_dashboard_hu028() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('JEFATURA_FARMACIA','ADMINISTRADOR') THEN
 RAISE EXCEPTION 'Solo Jefatura o Administración puede consultar el dashboard.' USING ERRCODE='42501'; END IF;
END;$$;
REVOKE ALL ON FUNCTION public.validar_dashboard_hu028() FROM PUBLIC,anon,authenticated;

-- Un ingreso original por lote: nunca usar precios actuales ni ajustes como compras.
CREATE OR REPLACE VIEW public.hu028_compras AS
SELECT a.id,a.lote_id,a.medicamento_id,a.fecha,a.cantidad,m.nombre_comercial nombre,
 coalesce(a.estado_nuevo->>'numero_lote',a.detalles_extra->>'numero_lote') numero_lote,
 coalesce(a.estado_nuevo->>'num_boleta',a.detalles_extra->>'documento') documento,
 CASE WHEN jsonb_typeof(a.estado_nuevo->'precio_compra')='number' THEN (a.estado_nuevo->>'precio_compra')::numeric
 WHEN jsonb_typeof(a.detalles_extra->'precio_compra')='number' THEN (a.detalles_extra->>'precio_compra')::numeric END costo
FROM (SELECT DISTINCT ON (lote_id) * FROM public.auditoria_trazabilidad
 WHERE tipo_evento='INGRESO_ALMACEN' AND lote_id IS NOT NULL ORDER BY lote_id,fecha,id) a
JOIN public.medicamentos m ON m.id=a.medicamento_id
WHERE lower(coalesce(a.estado_nuevo->>'justificacion',a.detalles_extra->>'justificacion',''))='compra';

-- Consumo al confirmar recepción, no al reservar/preparar ni por traslado interno.
-- Una anulación posterior revierte en su fecha real usando la misma fotografía de costo.
CREATE OR REPLACE VIEW public.hu028_consumo AS
SELECT dl.id,dl.dispensacion_id ficha_id,f.area_origen area,f.fecha_entrega fecha,dl.cantidad cantidad,
 dl.costo_compra_lote costo,di.precio_unitario_aplicado valor,dl.lote_id,dl.medicamento_id,
 f.numero_ficha codigo,m.nombre_comercial nombre,'CONSUMO'::text evento
FROM public.dispensacion_item_lotes dl JOIN public.dispensaciones f ON f.id=dl.dispensacion_id
JOIN public.dispensacion_items di ON di.id=dl.dispensacion_item_id JOIN public.medicamentos m ON m.id=dl.medicamento_id
WHERE f.fecha_entrega IS NOT NULL
UNION ALL
SELECT dl.id,dl.dispensacion_id,f.area_origen,dl.reingresado_at,-dl.cantidad_reingresada,
 dl.costo_compra_lote,di.precio_unitario_aplicado,dl.lote_id,dl.medicamento_id,f.numero_ficha,m.nombre_comercial,'REVERSION'
FROM public.dispensacion_item_lotes dl JOIN public.dispensaciones f ON f.id=dl.dispensacion_id
JOIN public.dispensacion_items di ON di.id=dl.dispensacion_item_id JOIN public.medicamentos m ON m.id=dl.medicamento_id
WHERE f.fecha_entrega IS NOT NULL AND dl.reingresado_at>=f.fecha_entrega AND dl.cantidad_reingresada>0;

CREATE OR REPLACE VIEW public.hu028_alertas AS
WITH saldos AS (
 SELECT medicamento_id,sum(almacen_disponible) almacen,sum(farmacia_disponible) farmacia
 FROM public.kardex_saldos_lote GROUP BY medicamento_id
)
SELECT 'CRITICO'::text tipo,m.id medicamento_id,m.nombre_comercial nombre,NULL::uuid lote_id,NULL::text numero_lote,
 NULL::date vence,a.codigo ubicacion,coalesce(CASE WHEN a.codigo='ALMACEN' THEN s.almacen ELSE s.farmacia END,0)::bigint cantidad,
 a.stock_minimo_alerta umbral
FROM public.medicamentos m CROSS JOIN public.areas a LEFT JOIN saldos s ON s.medicamento_id=m.id
WHERE m.activo AND a.codigo IN ('ALMACEN','FARMACIA') AND a.activo
AND coalesce(CASE WHEN a.codigo='ALMACEN' THEN s.almacen ELSE s.farmacia END,0)<=a.stock_minimo_alerta
UNION ALL
SELECT CASE WHEN l.fecha_vencimiento<=CURRENT_DATE THEN 'VENCIDOS' ELSE 'FEFO' END,
 l.medicamento_id,m.nombre_comercial,l.id,l.numero_lote,l.fecha_vencimiento,'ALMACEN / FARMACIA',
 (l.almacen_fisico+l.farmacia_fisico+l.en_transito)::bigint,NULL::integer
FROM public.kardex_saldos_lote l JOIN public.medicamentos m ON m.id=l.medicamento_id
WHERE l.almacen_fisico+l.farmacia_fisico+l.en_transito>0 AND l.fecha_vencimiento<=CURRENT_DATE+30;
REVOKE ALL ON public.hu028_compras,public.hu028_consumo,public.hu028_alertas FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.dashboard_jefatura_hu028(p_inicio date,p_fin date,p_area text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE r jsonb; desde timestamptz; hasta timestamptz;
BEGIN
 PERFORM public.validar_dashboard_hu028();
 IF p_inicio IS NULL OR p_fin IS NULL OR p_inicio>p_fin THEN RAISE EXCEPTION 'Período inválido.'; END IF;
 desde:=p_inicio::timestamp AT TIME ZONE 'America/Lima'; hasta:=(p_fin+1)::timestamp AT TIME ZONE 'America/Lima';
 WITH fichas AS (SELECT * FROM public.dispensaciones WHERE fecha_creacion>=desde AND fecha_creacion<hasta AND (p_area IS NULL OR area_origen=p_area)),
 compras AS (SELECT * FROM public.hu028_compras WHERE fecha>=desde AND fecha<hasta),
 consumo AS (SELECT * FROM public.hu028_consumo WHERE fecha>=desde AND fecha<hasta AND (p_area IS NULL OR area=p_area)),
 suministro AS (SELECT * FROM public.pedidos_abastecimiento WHERE iniciativa='SOLICITUD_FARMACIA' AND fecha_solicitud>=desde AND fecha_solicitud<hasta),
 por_area AS (SELECT f.area_origen codigo,coalesce(a.nombre,f.area_origen) nombre,coalesce(a.tema_color,'ROJO') tema,count(*) cantidad
 FROM fichas f LEFT JOIN public.areas a ON a.codigo=f.area_origen GROUP BY f.area_origen,a.nombre,a.tema_color),
 meses AS (SELECT generate_series(date_trunc('month',p_fin::timestamp)-interval '5 months',date_trunc('month',p_fin::timestamp),interval '1 month')::date mes),
 barras AS (SELECT ms.mes,coalesce(sum(c.cantidad*c.costo),0) importe,count(c.id) ingresos,count(c.id) FILTER(WHERE c.costo IS NULL OR c.cantidad IS NULL) sin_costo
 FROM meses ms LEFT JOIN public.hu028_compras c ON c.fecha>=ms.mes::timestamp AT TIME ZONE 'America/Lima' AND c.fecha<(ms.mes+interval '1 month') AT TIME ZONE 'America/Lima' GROUP BY ms.mes),
 economico AS (SELECT coalesce(sum(cantidad*costo),0) costo,coalesce(sum(cantidad*valor),0) valor,count(*) FILTER(WHERE costo IS NULL) sin_costo,count(*) FILTER(WHERE valor IS NULL) sin_valor,coalesce(sum(cantidad),0) unidades FROM consumo)
 SELECT jsonb_build_object(
 'compras',jsonb_build_object('importe',(SELECT coalesce(sum(cantidad*costo),0) FROM compras),'ingresos',(SELECT count(*) FROM compras),'sin_costo',(SELECT count(*) FROM compras WHERE costo IS NULL OR cantidad IS NULL)),
 'consumo',(SELECT to_jsonb(e)||jsonb_build_object('margen',CASE WHEN e.sin_costo=0 AND e.sin_valor=0 THEN e.valor-e.costo END) FROM economico e),
 'fichas',jsonb_build_object('total',(SELECT count(*) FROM fichas),'estados',coalesce((SELECT jsonb_object_agg(estado,n) FROM (SELECT estado,count(*) n FROM fichas GROUP BY estado) x),'{}')),
 'areas',coalesce((SELECT jsonb_agg(to_jsonb(a)||jsonb_build_object('porcentaje',round(a.cantidad*100.0/nullif((SELECT count(*) FROM fichas),0),1)) ORDER BY a.cantidad DESC,a.nombre) FROM por_area a),'[]'),
 'consumo_areas',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.nombre) FROM (
 SELECT c.area codigo,coalesce(ar.nombre,c.area) nombre,coalesce(sum(c.cantidad*c.costo),0) costo,coalesce(sum(c.cantidad*c.valor),0) valor,
 count(*) FILTER(WHERE c.costo IS NULL) sin_costo,count(*) FILTER(WHERE c.valor IS NULL) sin_valor,sum(c.cantidad) unidades
 FROM consumo c LEFT JOIN public.areas ar ON ar.codigo=c.area GROUP BY c.area,ar.nombre) a),'[]'),
 'abastecimiento',jsonb_build_object('total',(SELECT count(*) FROM suministro),'estados',coalesce((SELECT jsonb_object_agg(estado,n) FROM (
 SELECT CASE WHEN estado IN ('CANCELADO','RECHAZADO') THEN 'CANCELADOS' WHEN estado='COMPLETADO' THEN 'COMPLETADOS'
 WHEN estado='LISTO' AND NOT confirmado_farmacia THEN 'POR_RECIBIR' ELSE estado END estado,count(*) n FROM suministro GROUP BY 1) x),'{}')),
 'barras',coalesce((SELECT jsonb_agg(to_jsonb(b) ORDER BY mes) FROM barras b),'[]'),
 'stock',jsonb_build_object('critico',(SELECT count(*) FROM public.hu028_alertas WHERE tipo='CRITICO'),
 'fefo',(SELECT count(*) FROM public.hu028_alertas WHERE tipo='FEFO'),'vencidos',(SELECT count(*) FROM public.hu028_alertas WHERE tipo='VENCIDOS'),
 'umbrales',coalesce((SELECT jsonb_agg(jsonb_build_object('area',nombre,'umbral',stock_minimo_alerta)) FROM public.areas WHERE codigo IN ('ALMACEN','FARMACIA') AND activo),'[]')),
 'calidad',jsonb_build_object('entregas_sin_detalle',(SELECT count(*) FROM public.dispensaciones f WHERE f.fecha_entrega>=desde AND f.fecha_entrega<hasta AND (p_area IS NULL OR f.area_origen=p_area) AND NOT EXISTS(SELECT 1 FROM public.dispensacion_item_lotes dl WHERE dl.dispensacion_id=f.id)),
 'entregadas_sin_fecha',(SELECT count(*) FROM public.dispensaciones f WHERE f.estado='ENTREGADO' AND f.fecha_entrega IS NULL AND f.fecha_creacion>=desde AND f.fecha_creacion<hasta AND (p_area IS NULL OR f.area_origen=p_area)),
 'ingresos_sin_clasificacion',(SELECT count(*) FROM public.auditoria_trazabilidad a WHERE a.tipo_evento='INGRESO_ALMACEN' AND a.fecha>=desde AND a.fecha<hasta AND lower(coalesce(a.estado_nuevo->>'justificacion',a.detalles_extra->>'justificacion','')) NOT IN ('compra','donacion','donación')),
 'lotes_sin_ingreso_auditable',(SELECT count(*) FROM public.lotes l WHERE NOT EXISTS(SELECT 1 FROM public.auditoria_trazabilidad a WHERE a.lote_id=l.id AND a.tipo_evento='INGRESO_ALMACEN'))),
 'catalogo_areas',coalesce((SELECT jsonb_agg(jsonb_build_object('codigo',codigo,'nombre',nombre) ORDER BY nombre) FROM public.areas WHERE codigo NOT IN ('ALMACEN','FARMACIA')),'[]'),
 'meses',coalesce((SELECT jsonb_agg(mes ORDER BY mes DESC) FROM (
 SELECT DISTINCT date_trunc('month',fecha_creacion AT TIME ZONE 'America/Lima')::date mes FROM public.dispensaciones
 UNION SELECT DISTINCT date_trunc('month',fecha_solicitud AT TIME ZONE 'America/Lima')::date FROM public.pedidos_abastecimiento
 UNION SELECT DISTINCT date_trunc('month',fecha AT TIME ZONE 'America/Lima')::date FROM public.hu028_compras
 UNION SELECT DISTINCT date_trunc('month',fecha AT TIME ZONE 'America/Lima')::date FROM public.hu028_consumo) x),'[]'),
 'calculado_en',now()) INTO r;
 RETURN r;
END;$$;

-- Páginas exactas de la cohorte del dashboard: sin arrastre de pendientes de otro mes.
CREATE OR REPLACE FUNCTION public.detalle_dashboard_hu028(p_tipo text,p_inicio date,p_fin date,p_area text DEFAULT NULL,
 p_estado text DEFAULT NULL,p_desde integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE r jsonb; desde timestamptz; hasta timestamptz;
BEGIN
 PERFORM public.validar_dashboard_hu028();
 IF p_inicio IS NULL OR p_fin IS NULL OR p_inicio>p_fin OR p_desde IS NULL OR p_desde<0 OR p_tipo IS NULL OR p_tipo NOT IN ('FICHAS','ABASTECIMIENTO','COMPRAS','CONSUMO','CRITICO','FEFO','VENCIDOS') THEN RAISE EXCEPTION 'Consulta inválida.'; END IF;
 desde:=p_inicio::timestamp AT TIME ZONE 'America/Lima'; hasta:=(p_fin+1)::timestamp AT TIME ZONE 'America/Lima';
 WITH datos AS (
 SELECT f.id,f.numero_ficha codigo,coalesce(ar.nombre,f.area_origen) nombre,f.fecha_creacion fecha,f.estado,
 u.nombre responsable,f.origen_registro origen,NULL::numeric importe,NULL::bigint cantidad,NULL::uuid medicamento_id,NULL::text detalle
 FROM public.dispensaciones f LEFT JOIN public.profiles u ON u.id=f.solicitado_por LEFT JOIN public.areas ar ON ar.codigo=f.area_origen
 WHERE p_tipo='FICHAS' AND f.fecha_creacion>=desde AND f.fecha_creacion<hasta AND (p_area IS NULL OR f.area_origen=p_area) AND (p_estado IS NULL OR f.estado=p_estado)
 UNION ALL
 SELECT p.id,p.codigo,'Farmacia → Almacén',p.fecha_solicitud,p.estado,u.nombre,p.iniciativa,NULL,NULL,NULL,NULL
 FROM public.pedidos_abastecimiento p LEFT JOIN public.profiles u ON u.id=p.solicitante_id
 WHERE p_tipo='ABASTECIMIENTO' AND p.iniciativa='SOLICITUD_FARMACIA' AND p.fecha_solicitud>=desde AND p.fecha_solicitud<hasta
 AND (p_estado IS NULL OR CASE WHEN p.estado IN ('CANCELADO','RECHAZADO') THEN 'CANCELADOS' WHEN p.estado='COMPLETADO' THEN 'COMPLETADOS' WHEN p.estado='LISTO' AND NOT p.confirmado_farmacia THEN 'POR_RECIBIR' ELSE p.estado END=p_estado)
 UNION ALL
 SELECT c.lote_id,c.numero_lote,c.nombre,c.fecha,'Compra',NULL,NULL,c.cantidad*c.costo,c.cantidad::bigint,c.medicamento_id,c.documento
 FROM public.hu028_compras c WHERE p_tipo='COMPRAS' AND c.fecha>=desde AND c.fecha<hasta
 UNION ALL
 SELECT c.ficha_id,c.codigo,c.nombre,c.fecha,c.evento,NULL,c.area,c.cantidad*c.costo,c.cantidad::bigint,c.medicamento_id,NULL
 FROM public.hu028_consumo c WHERE p_tipo='CONSUMO' AND c.fecha>=desde AND c.fecha<hasta AND (p_area IS NULL OR c.area=p_area)
 UNION ALL
 SELECT coalesce(a.lote_id,a.medicamento_id),a.numero_lote,a.nombre,NULL,a.tipo,NULL,a.ubicacion,NULL,a.cantidad,a.medicamento_id,
 CASE WHEN a.tipo='CRITICO' THEN 'Umbral: '||a.umbral::text ELSE 'Vence: '||to_char(a.vence,'DD/MM/YYYY') END
 FROM public.hu028_alertas a WHERE a.tipo=p_tipo
 ), pagina AS (SELECT * FROM datos ORDER BY fecha DESC NULLS LAST,nombre,id OFFSET p_desde LIMIT 30)
 SELECT jsonb_build_object('total',(SELECT count(*) FROM datos),'registros',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY fecha DESC NULLS LAST,nombre,id) FROM pagina p),'[]')) INTO r;
 RETURN r;
END;$$;
REVOKE ALL ON FUNCTION public.dashboard_jefatura_hu028(date,date,text),public.detalle_dashboard_hu028(text,date,date,text,text,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dashboard_jefatura_hu028(date,date,text),public.detalle_dashboard_hu028(text,date,date,text,text,integer) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- Edición integral de lote: reutiliza HU024 para cantidades y conserva originales.
BEGIN;
DROP FUNCTION IF EXISTS public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid);
CREATE OR REPLACE FUNCTION public.editar_lote_kardex(p_lote_id uuid,p_numero text,p_vencimiento date,
 p_compra numeric,p_total integer,p_ubicacion text,p_motivo text,p_version text,p_operacion_id uuid,p_cantidad_base integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); antes public.lotes; despues public.lotes; op record;
 datos jsonb; resultado jsonb; vigente integer; ajuste jsonb; version_ajuste text;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'No puedes editar lotes.' USING ERRCODE='42501'; END IF;
 IF p_operacion_id IS NULL OR p_numero IS NULL OR length(btrim(p_numero)) NOT BETWEEN 1 AND 100
 OR p_vencimiento IS NULL OR p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000
 OR p_total<0 OR p_compra<0 OR p_compra>99999999.99 OR p_compra::text IN ('NaN','Infinity','-Infinity') THEN RAISE EXCEPTION 'Revisa los datos y la justificación del cambio.'; END IF;
 datos:=jsonb_build_object('numero',upper(btrim(p_numero)),'vencimiento',p_vencimiento,'compra',p_compra,
 'cantidad_base',p_cantidad_base,'total',p_total,'ubicacion',p_ubicacion,'motivo',btrim(p_motivo),'version',p_version,'lote',p_lote_id);
 PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||p_operacion_id::text,0));
 SELECT * INTO op FROM public.operaciones_ingreso_lote WHERE usuario_id=actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF op.accion<>'EDICION_KARDEX' OR op.datos<>datos THEN RAISE EXCEPTION 'La clave pertenece a otra operación.'; END IF;
  RETURN op.resultado;
 END IF;
 LOCK TABLE public.inventario_stock IN EXCLUSIVE MODE;
 SELECT * INTO antes FROM public.lotes WHERE id=p_lote_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El lote ya no está disponible.'; END IF;
 IF p_version IS NULL OR p_version<>public.huella_ingreso_lote(p_lote_id) THEN RAISE EXCEPTION 'El lote o stock cambió. Vuelve a abrir la edición y revisa los datos.' USING ERRCODE='40001'; END IF;
 IF antes.fecha_fabricacion>p_vencimiento THEN RAISE EXCEPTION 'El vencimiento no puede ser anterior a la fabricación.'; END IF;
 IF EXISTS(SELECT 1 FROM public.lotes WHERE medicamento_id=antes.medicamento_id AND id<>p_lote_id AND upper(btrim(numero_lote))=upper(btrim(p_numero))) THEN RAISE EXCEPTION 'Ese número de lote ya existe para este medicamento.'; END IF;
 SELECT cantidad_registrada INTO vigente FROM public.ingresos_lote WHERE lote_id=p_lote_id;
 IF NOT FOUND THEN
  SELECT CASE WHEN count(*)=1 THEN max(cantidad) END INTO vigente FROM public.auditoria_trazabilidad WHERE lote_id=p_lote_id AND tipo_evento='INGRESO_ALMACEN';
 END IF;
 IF vigente IS NULL AND p_total IS NOT NULL THEN
  IF p_cantidad_base IS NULL OR p_cantidad_base<=0 OR p_total IS NULL THEN RAISE EXCEPTION 'Indica la cantidad original verificada en el documento y el total correcto.'; END IF;
  INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
  VALUES(p_lote_id,p_cantidad_base,p_cantidad_base,to_jsonb(antes)||jsonb_build_object('conciliacion_historica',true,'cantidad_declarada',p_cantidad_base,'verificado_por',actor,'motivo',btrim(p_motivo)));
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,descripcion,detalles_extra)
  VALUES('CONCILIACION_INGRESO_HISTORICO',antes.medicamento_id,p_lote_id,actor,p_lote_id,'ingresos_lote','Cantidad de ingreso histórico verificada por Almacén',jsonb_build_object('cantidad_declarada',p_cantidad_base,'motivo',btrim(p_motivo),'sin_cambio_stock',true));
  vigente:=p_cantidad_base;
 END IF;
 version_ajuste:=public.huella_ingreso_lote(p_lote_id);
 IF p_total IS NOT NULL AND p_total IS DISTINCT FROM vigente THEN
  ajuste:=public.corregir_ingreso_lote_hu024(p_lote_id,p_total,p_ubicacion,p_motivo,version_ajuste,p_operacion_id);
 END IF;
 UPDATE public.lotes SET numero_lote=upper(btrim(p_numero)),fecha_vencimiento=p_vencimiento,precio_compra=p_compra
 WHERE id=p_lote_id RETURNING * INTO despues;
 IF to_jsonb(antes) IS DISTINCT FROM to_jsonb(despues) THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,
   estado_anterior,estado_nuevo,descripcion,detalles_extra)
  VALUES('CORRECCION_DATOS_LOTE',antes.medicamento_id,p_lote_id,actor,p_lote_id,'lotes',to_jsonb(antes),to_jsonb(despues),
   'Corrección de datos del lote',jsonb_build_object('motivo',btrim(p_motivo),'numero_lote_anterior',antes.numero_lote,'numero_lote',despues.numero_lote));
 END IF;
 resultado:=jsonb_build_object('lote_id',p_lote_id,'ajuste',ajuste);
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(actor,p_operacion_id,p_lote_id,'EDICION_KARDEX',datos,resultado)
 ON CONFLICT(usuario_id,operacion_id) DO UPDATE SET accion=EXCLUDED.accion,datos=EXCLUDED.datos,resultado=EXCLUDED.resultado;
 RETURN resultado;
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Ese número de lote ya existe para este medicamento.' USING ERRCODE='23505';
END;$$;
REVOKE ALL ON FUNCTION public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid,integer) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

BEGIN;
DO $$
DECLARE l public.lotes; saldo bigint; transit bigint; retirado bigint;
BEGIN
 LOCK TABLE public.inventario_stock IN EXCLUSIVE MODE;
 SELECT lo.* INTO l FROM public.lotes lo JOIN public.medicamentos m ON m.id=lo.medicamento_id
 WHERE lo.numero_lote='L2026-A15' AND m.gtin='7750215001234' FOR UPDATE OF lo;
 IF NOT FOUND THEN RAISE EXCEPTION 'No coincide el lote de la fuente inicial.'; END IF;
 IF EXISTS(SELECT 1 FROM public.ingresos_lote WHERE lote_id=l.id) THEN RETURN; END IF;
 SELECT coalesce(sum(cantidad),0) INTO saldo FROM public.inventario_stock WHERE lote_id=l.id;
 SELECT coalesce(en_transito,0) INTO transit FROM public.kardex_saldos_lote WHERE id=l.id;
 SELECT coalesce(sum(CASE WHEN tipo_evento IN ('SALIDA_FARMACIA_PREPARACION','CONSUMO_FICHA_AREA','DISPENSACION_AREA') THEN cantidad
 WHEN tipo_evento='REINGRESO_ANULACION_FICHA' THEN -cantidad ELSE 0 END),0) INTO retirado
 FROM public.auditoria_trazabilidad WHERE lote_id=l.id;
 IF saldo+transit+retirado<>160 THEN RAISE EXCEPTION 'Los saldos no concilian con las 160 unidades de la fuente inicial.'; END IF;
 INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
 VALUES(l.id,160,160,jsonb_build_object('recuperacion_historica',true,'fuente','setup_sitra_luz.sql: semillas L2026-A15, ALMACEN 120 / FARMACIA 40','cantidad_de_fuente',160,'numero_lote',l.numero_lote,'saldo_al_recuperar',saldo,'transito_al_recuperar',transit,'retirado_neto',retirado));
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,lote_id,medicamento_id,entidad_referencia_id,tabla_referencia,descripcion,detalles_extra)
 VALUES('CANTIDAD_INGRESO_RECUPERADA',l.id,l.medicamento_id,l.id,'ingresos_lote',
 'Cantidad inicial recuperada desde la semilla original y conciliada con saldos y movimientos; sin modificar existencias.',
 jsonb_build_object('cantidad_original',160,'fuente','setup_sitra_luz.sql: ALMACEN 120 / FARMACIA 40','sin_cambio_stock',true,'metodo','migracion_documentada'));
END $$;
NOTIFY pgrst,'reload schema';
COMMIT;

-- Venta independiente y filtros de acciones del Kardex
BEGIN;
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='medicamentos' AND column_name='precio_venta') THEN
  ALTER TABLE public.medicamentos ADD COLUMN precio_venta numeric(12,2) CHECK(precio_venta>=0);
  -- Copia inicial explícita, no una regla de cálculo ni sincronización futura.
  UPDATE public.medicamentos m SET precio_venta=x.precio_venta FROM (
   SELECT DISTINCT ON(medicamento_id) medicamento_id,precio_venta FROM public.lotes ORDER BY medicamento_id,fecha_ingreso DESC,id DESC
  ) x WHERE x.medicamento_id=m.id;
 END IF;
END $$;
CREATE OR REPLACE FUNCTION public.editar_medicamento_con_precios(p_id uuid,p_datos jsonb,
 p_lote_id uuid DEFAULT NULL,p_compra numeric DEFAULT NULL,p_venta numeric DEFAULT NULL,
 p_anteriores jsonb DEFAULT NULL,p_motivo text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE antes public.medicamentos; nuevo public.medicamentos; lote public.lotes; despues public.lotes;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'Solo Almacén o Administración puede editar medicamentos.' USING ERRCODE='42501'; END IF;
 IF p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_datos) k WHERE k NOT IN
 ('gtin','nombre_comercial','principio_activo','presentacion','laboratorio','cod_art','precio_venta','precio_kairos','registro_sanitario','unidad_presentacion','cantidad_por_presentacion','requiere_cadena_frio','temperatura_min','temperatura_max','categoria','activo')) THEN RAISE EXCEPTION 'Datos de medicamento inválidos.'; END IF;
 SELECT * INTO antes FROM public.medicamentos WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no está disponible.'; END IF;
 nuevo:=jsonb_populate_record(antes,p_datos);
 IF nullif(btrim(nuevo.nombre_comercial),'') IS NULL OR nullif(btrim(nuevo.gtin),'') IS NULL OR nuevo.cantidad_por_presentacion<=0 THEN RAISE EXCEPTION 'Completa el nombre, GTIN y unidades por presentación.'; END IF;
 IF nuevo.requiere_cadena_frio AND nuevo.temperatura_min>nuevo.temperatura_max THEN RAISE EXCEPTION 'La temperatura mínima debe ser menor o igual a la máxima.'; END IF;
 IF nuevo.precio_kairos<0 THEN RAISE EXCEPTION 'El precio de referencia no puede ser negativo.'; END IF;
 IF nuevo.precio_venta<0 OR nuevo.precio_venta::text IN ('NaN','Infinity','-Infinity') THEN RAISE EXCEPTION 'Precio de venta inválido.'; END IF;
 IF p_lote_id IS NULL AND p_datos ? 'precio_venta' THEN
  IF p_anteriores IS DISTINCT FROM jsonb_build_object('venta_medicamento',antes.precio_venta) THEN RAISE EXCEPTION 'El precio cambió. Actualiza antes de guardar.' USING ERRCODE='40001'; END IF;
  IF antes.precio_venta IS DISTINCT FROM nuevo.precio_venta AND (p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000) THEN RAISE EXCEPTION 'Justifica el cambio de precio de venta.'; END IF;
 END IF;
 IF p_lote_id IS NOT NULL THEN
  SELECT * INTO lote FROM public.lotes WHERE id=p_lote_id AND medicamento_id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El lote no pertenece a este medicamento.'; END IF;
  IF p_compra<0 OR p_venta<0 THEN RAISE EXCEPTION 'Los precios no pueden ser negativos.'; END IF;
  IF p_anteriores IS DISTINCT FROM jsonb_build_object('compra',lote.precio_compra,'venta',lote.precio_venta) THEN RAISE EXCEPTION 'Los precios cambiaron en otra sesión. Actualiza antes de guardar.' USING ERRCODE='40001'; END IF;
  IF lote.precio_compra IS DISTINCT FROM p_compra OR lote.precio_venta IS DISTINCT FROM p_venta THEN
   IF p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Indica el motivo del cambio de precios.'; END IF;
   UPDATE public.lotes SET precio_compra=p_compra,precio_venta=p_venta WHERE id=p_lote_id RETURNING * INTO despues;
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,
    estado_anterior,estado_nuevo,descripcion,detalles_extra)
   VALUES('PRECIOS_LOTE_ACTUALIZADOS',p_id,p_lote_id,auth.uid(),p_lote_id,'lotes',to_jsonb(lote),to_jsonb(despues),
    'Actualización de precios del lote',jsonb_build_object('motivo',btrim(p_motivo),'numero_lote',lote.numero_lote));
  END IF;
 END IF;
 UPDATE public.medicamentos SET gtin=nuevo.gtin,nombre_comercial=nuevo.nombre_comercial,principio_activo=nuevo.principio_activo,
 presentacion=nuevo.presentacion,laboratorio=nuevo.laboratorio,cod_art=nuevo.cod_art,precio_kairos=nuevo.precio_kairos,precio_venta=nuevo.precio_venta,
 registro_sanitario=nuevo.registro_sanitario,unidad_presentacion=nuevo.unidad_presentacion,cantidad_por_presentacion=nuevo.cantidad_por_presentacion,
 requiere_cadena_frio=nuevo.requiere_cadena_frio,temperatura_min=nuevo.temperatura_min,temperatura_max=nuevo.temperatura_max,categoria=nuevo.categoria,activo=nuevo.activo
 WHERE id=p_id RETURNING * INTO nuevo;
 IF to_jsonb(antes) IS DISTINCT FROM to_jsonb(nuevo) THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,usuario_id,entidad_referencia_id,tabla_referencia,estado_anterior,estado_nuevo,descripcion,detalles_extra)
  VALUES('MEDICAMENTO_EDITADO',p_id,auth.uid(),p_id,'medicamentos',to_jsonb(antes),to_jsonb(nuevo),'Edición de ficha técnica del medicamento',jsonb_build_object('motivo',p_motivo));
 END IF;
EXCEPTION WHEN unique_violation THEN
 RAISE EXCEPTION 'El GTIN o código interno ya está registrado.' USING ERRCODE='23505';
END;$$;
CREATE OR REPLACE FUNCTION public.pagina_movimientos_kardex(p_medicamento_id uuid,p_lote_id uuid DEFAULT NULL,
 p_inicio date DEFAULT NULL,p_fin date DEFAULT NULL,p_tipo text DEFAULT NULL,p_busqueda text DEFAULT '',
 p_desde integer DEFAULT 0,p_limite integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE resultado jsonb;
BEGIN
 PERFORM public.validar_consulta_kardex();
 IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Paginación inválida.'; END IF;
 IF p_inicio>p_fin THEN RAISE EXCEPTION 'La fecha inicial no puede ser posterior a la final.'; END IF;
 WITH base AS (
 SELECT a.*,coalesce(l.numero_lote,a.detalles_extra->>'numero_lote') numero_lote,
 u.nombre usuario_nombre,u.rol usuario_rol,p.codigo codigo_pedido,
 coalesce(a.detalles_extra->>'numero_ficha',f.numero_ficha) numero_ficha,
 coalesce(a.detalles_extra->>'documento',a.detalles_extra->>'num_boleta',a.estado_nuevo->>'num_boleta') documento,
 coalesce(a.detalles_extra->>'motivo',a.detalles_extra->>'justificacion',a.detalles_extra->>'motivo_anulacion') motivo,
 coalesce(nullif(a.detalles_extra->'precio_compra','null'),nullif(a.detalles_extra->'costo_compra_lote','null'),nullif(a.estado_nuevo->'precio_compra','null')) costo,
 coalesce(nullif(a.detalles_extra->'precio_unitario_aplicado','null'),nullif(a.detalles_extra->'precio_venta_lote','null'),nullif(a.estado_nuevo->'precio_venta','null')) valor,
 CASE
 WHEN a.tipo_evento IN ('INGRESO_ALMACEN','REGISTRO_MEDICAMENTO_LOTE','INGRESO_LOTE_EXISTENTE','REGISTRO_LOTE','REINGRESO_ANULACION_FICHA') THEN 'ENTRADA'
 WHEN a.tipo_evento IN ('SALIDA_FARMACIA_PREPARACION','CONSUMO_FICHA_AREA','DISPENSACION_AREA') THEN 'SALIDA'
 WHEN a.tipo_evento IN ('SALIDA_A_TRANSITO','TRANSFERENCIA_FARMACIA','TRANSFERENCIA_ALMACEN_FARMACIA','ENVIO_ALMACEN_A_FARMACIA','CONFIRMAR_RECEPCION_FARMACIA','RECHAZAR_ENVIO_FARMACIA','DESPACHO_PEDIDO_ABASTECIMIENTO','CONFIRMAR_RECEPCION_PEDIDO_ABASTECIMIENTO','DESPACHO_PEDIDO','RECEPCION_PEDIDO') THEN 'TRANSFERENCIA'
 WHEN a.tipo_evento LIKE '%DEVOL%' OR a.tipo_evento LIKE '%REINTEGRO%' THEN 'DEVOLUCION'
 WHEN a.tipo_evento LIKE '%CORRECCION%' OR a.tipo_evento LIKE '%AJUSTE%' THEN 'AJUSTE'
 ELSE 'REGISTRO' END naturaleza
 FROM public.auditoria_trazabilidad a
 LEFT JOIN public.profiles u ON u.id=a.usuario_id LEFT JOIN public.lotes l ON l.id=a.lote_id
 LEFT JOIN public.pedidos_abastecimiento p ON p.id=a.entidad_referencia_id
 LEFT JOIN public.dispensaciones f ON f.id=a.entidad_referencia_id
 WHERE a.medicamento_id=p_medicamento_id AND (p_lote_id IS NULL OR a.lote_id=p_lote_id)
 AND (p_inicio IS NULL OR a.fecha>=p_inicio::timestamp AT TIME ZONE 'America/Lima')
 AND (p_fin IS NULL OR a.fecha<(p_fin+1)::timestamp AT TIME ZONE 'America/Lima')
 ), filtrados AS (
 SELECT * FROM base b WHERE (p_tipo IS NULL OR b.tipo_evento=p_tipo OR b.naturaleza=p_tipo)
 AND (nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.tipo_evento,b.numero_lote,b.usuario_nombre,b.codigo_pedido,b.numero_ficha,b.documento,b.area_origen,b.area_destino) ILIKE '%'||btrim(p_busqueda)||'%')
 ), pagina AS (SELECT * FROM filtrados ORDER BY fecha DESC,id DESC OFFSET p_desde LIMIT p_limite)
 SELECT jsonb_build_object('tipos',coalesce((SELECT jsonb_agg(t ORDER BY t) FROM (SELECT DISTINCT tipo_evento t FROM base b WHERE nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.tipo_evento,b.numero_lote,b.usuario_nombre,b.codigo_pedido,b.numero_ficha,b.documento,b.area_origen,b.area_destino) ILIKE '%'||btrim(p_busqueda)||'%') x),'[]'),'total',(SELECT count(*) FROM filtrados),'movimientos',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',id,'tipo_evento',tipo_evento,'naturaleza',naturaleza,'fecha',fecha,'cantidad',cantidad,
 'usuario',usuario_nombre,'rol',usuario_rol,'origen',area_origen,'destino',area_destino,
 'lote_id',lote_id,'numero_lote',numero_lote,'codigo_pedido',codigo_pedido,'numero_ficha',numero_ficha,'documento',documento,'motivo',motivo,
 'costo_unitario',CASE WHEN jsonb_typeof(costo)='number' THEN costo END,
 'costo_total',CASE WHEN jsonb_typeof(costo)='number' AND cantidad IS NOT NULL THEN (costo::text)::numeric*abs(cantidad) END,
 'valor_unitario',CASE WHEN jsonb_typeof(valor)='number' THEN valor END,
 'valor_total',CASE WHEN jsonb_typeof(valor)='number' AND cantidad IS NOT NULL THEN (valor::text)::numeric*abs(cantidad) END,
 'cantidad_anterior',coalesce(estado_anterior->'cantidad',detalles_extra->'cantidad_anterior'),
 'cantidad_nueva',coalesce(estado_nuevo->'cantidad',detalles_extra->'cantidad_nueva')
 ) ORDER BY fecha DESC,id DESC) FROM pagina),'[]')) INTO resultado;
 RETURN resultado;
END;$$;

-- Al registrar un medicamento nuevo, conservar su venta manual como dato del catálogo.
DO $m$
DECLARE ddl text;
BEGIN
 ddl:=pg_get_functiondef('public.registrar_ingreso_lote_hu024(uuid,jsonb,jsonb)'::regprocedure);
 IF position('VENTA_MANUAL_CATALOGO' IN ddl)=0 THEN
  IF position('INSERT INTO public.lotes(' IN ddl)=0 THEN RAISE EXCEPTION 'Contrato de ingreso no reconocido.'; END IF;
  ddl:=replace(ddl,'INSERT INTO public.lotes(',
   '/* VENTA_MANUAL_CATALOGO */ IF p_medicamento IS NOT NULL AND v_anterior IS NULL THEN UPDATE public.medicamentos SET precio_venta=(p_datos->>''precio_venta'')::numeric WHERE id=v_med; END IF; INSERT INTO public.lotes(');
  ddl:=replace(ddl,'Consulte Ingresos y correcciones','Consulte el Kardex');
  EXECUTE ddl;
 END IF;
END $m$;
NOTIFY pgrst,'reload schema';
COMMIT;

BEGIN;
CREATE OR REPLACE FUNCTION public.resumen_inicio_admin() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE r jsonb;
BEGIN
 PERFORM public.exigir_admin_claves_ia();
 WITH asignados AS (
 SELECT DISTINCT p.id,a.id area_id FROM public.profiles p JOIN public.areas a ON EXISTS(
 SELECT 1 FROM unnest(p.areas_asignadas) token WHERE lower(btrim(token)) IN (lower(a.codigo),lower(a.nombre),a.id::text)) WHERE p.activo
 ), grupos AS (
 SELECT a.id::text codigo,a.nombre,count(x.id) cantidad FROM public.areas a LEFT JOIN asignados x ON x.area_id=a.id
 WHERE a.activo OR x.id IS NOT NULL GROUP BY a.id,a.nombre
 UNION ALL SELECT 'SIN_AREA','Sin área registrada',count(*) FROM public.profiles p WHERE p.activo AND NOT EXISTS(SELECT 1 FROM asignados x WHERE x.id=p.id)
 )
 SELECT jsonb_build_object('activos',(SELECT count(*) FROM public.profiles WHERE activo),
 'inactivos',(SELECT count(*) FROM public.profiles WHERE NOT activo),
 'areas_activas',(SELECT count(*) FROM public.areas WHERE activo),
 'claves',(SELECT count(*) FROM public.claves_ia),
 'usuarios_por_area',coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.cantidad DESC,g.nombre) FROM grupos g),'[]'),
 'estado_claves',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'nombre',c.nombre,'activa',c.activa,
 'creado_en',c.creado_en,'actualizado_en',c.actualizado_en,'estado_http',u.estado_http,'fecha_comprobacion',u.fecha) ORDER BY c.activa DESC,c.creado_en DESC)
 FROM public.claves_ia c LEFT JOIN LATERAL(SELECT estado_http,fecha FROM public.uso_claves_ia WHERE clave_id=c.id AND accion='comprobar' ORDER BY fecha DESC,id DESC LIMIT 1) u ON true),'[]')) INTO r;
 RETURN r;
END;$$;
REVOKE ALL ON FUNCTION public.resumen_inicio_admin() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resumen_inicio_admin() TO authenticated;
CREATE OR REPLACE FUNCTION public.registrar_uso_clave_ia(
 p_clave uuid,p_usuario uuid,p_accion text,p_modelo text,p_estado integer,
 p_entrada bigint,p_salida bigint,p_total bigint,p_duracion integer,p_reintento integer DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
  RAISE EXCEPTION 'Registro reservado al servidor.' USING ERRCODE='42501'; END IF;
 INSERT INTO public.uso_claves_ia(clave_id,usuario_id,accion,modelo,estado_http,
  tokens_entrada,tokens_salida,tokens_total,duracion_ms,reintentar_segundos)
 VALUES(p_clave,p_usuario,p_accion,left(p_modelo,100),p_estado,p_entrada,p_salida,p_total,
  GREATEST(p_duracion,0),p_reintento);
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,descripcion,detalles_extra)
 VALUES(CASE p_accion WHEN 'comprobar' THEN 'IA_COMPROBAR_CLAVE' WHEN 'generar' THEN 'IA_RECONOCIMIENTO' ELSE 'IA_LISTAR_MODELOS' END,
 p_clave,'claves_ia',p_usuario,'Solicitud de IA: '||p_accion,
 jsonb_build_object('estado_http',p_estado,'modelo',left(p_modelo,100),'duracion_ms',p_duracion,'tokens_total',p_total));
END;
$fn$;
NOTIFY pgrst,'reload schema';
COMMIT;
