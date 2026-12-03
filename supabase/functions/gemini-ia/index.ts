import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS" };
function json(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" } });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "Método no permitido." });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: session, error: authError } = await userClient.auth.getUser();
    if (authError || !session.user) return json(401, { error: "Inicia sesión nuevamente." });
    const actorId = session.user.id;
    const server = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: profile } = await server.from("profiles").select("rol,activo").eq("id", session.user.id).single();
    if (!profile?.activo || !["ADMINISTRADOR", "ALMACEN"].includes(profile.rol)) return json(403, { error: "Sin permiso para usar el reconocimiento." });

    if (Number(req.headers.get("content-length") ?? 0) > 32 * 1024 * 1024) return json(413, { error: "Las fotografías superan el tamaño permitido." });
    const raw = await req.text();
    if (raw.length > 32 * 1024 * 1024) return json(413, { error: "Las fotografías superan el tamaño permitido." });
    let input;
    try { input = JSON.parse(raw); } catch { return json(400, { error: "Solicitud inválida." }); }
    if (!["modelos", "generar", "comprobar"].includes(input.accion)) return json(400, { error: "Acción no válida." });
    if (input.clave_id && (profile.rol !== "ADMINISTRADOR" || input.accion !== "comprobar")) {
      return json(403, { error: "Solo Administrador puede comprobar una llave específica." });
    }
    const { data: credentials, error } = input.clave_id
      ? await server.rpc("credencial_ia_por_id_servidor", { p_id: input.clave_id })
      : await server.rpc("credenciales_gemini_rotacion_servidor");
    if (error) return json(503, { error: "La configuración segura de IA no está disponible." });
    if (!credentials?.length) return json(409, { error: "Administrador debe añadir o activar una clave de IA." });
    let path = "models";
    let body: string | undefined;
    if (input.accion === "generar") {
      if (typeof input.modelo !== "string" || !/^gemini-[a-zA-Z0-9.-]+$/.test(input.modelo)) return json(400, { error: "Modelo no válido." });
      const parts = input.contenido?.contents?.[0]?.parts;
      if (!Array.isArray(parts) || parts.length < 2 || parts.length > 5 || typeof parts[0]?.text !== "string" || parts[0].text.length > 20000) return json(400, { error: "Contenido de reconocimiento no válido." });
      if (!parts.slice(1).every((p: { inline_data?: { mime_type?: string; data?: string } }) =>
        ["image/jpeg", "image/png", "image/webp"].includes(p.inline_data?.mime_type ?? "") && typeof p.inline_data?.data === "string" && p.inline_data.data.length > 0
      )) return json(400, { error: "Fotografías no válidas." });
      path = `models/${input.modelo}:generateContent`;
      body = JSON.stringify({ contents: [{ parts }], generationConfig: { temperature: 0.1, responseMimeType: "application/json" } });
    }
    const limite = Date.now() + 45000;
    let ultimoEstado = 503;
    // Comprobar una llave elegida debe informar su estado real, sin sustituciones.
    const alternativas = input.clave_id ? credentials.slice(0, 1) : credentials;
    for (const credencial of alternativas) {
      const restante = limite - Date.now();
      if (restante <= 0) break;
      const inicio = Date.now();
      let respuesta: Record<string, unknown> | undefined;
      let retry: string | null = null;
      try {
        // El secreto solo vive en memoria del servidor. Un intento por llave.
        const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/${path}`, {
          method: body ? "POST" : "GET",
          headers: { "x-goog-api-key": credencial.clave, "Content-Type": "application/json" }, body,
          signal: AbortSignal.timeout(Math.max(1, Math.min(18000, restante))),
        });
        ultimoEstado = response.status;
        retry = response.headers.get("retry-after");
        if (response.ok) {
          respuesta = await response.json();
          // Respuestas malformadas se tratan como fallo del proveedor.
          if (!respuesta || typeof respuesta !== "object" || Array.isArray(respuesta)) {
            respuesta = undefined;
            ultimoEstado = 502;
          }
        }
      } catch (error) {
        ultimoEstado = error instanceof Error && ["TimeoutError", "AbortError"].includes(error.name) ? 408 : 503;
      }
      const uso = (respuesta?.usageMetadata ?? {}) as Record<string, unknown>;
      const numero = (n: unknown) => typeof n === "number" && Number.isSafeInteger(n) && n >= 0 ? n : null;
      let registroGuardado = false;
      try {
        await server.rpc("registrar_uso_clave_ia", {
          p_clave: credencial.id, p_usuario: actorId, p_accion: input.accion,
          p_modelo: input.accion === "generar" ? input.modelo : null, p_estado: ultimoEstado,
          p_entrada: numero(uso.promptTokenCount), p_salida: numero(uso.candidatesTokenCount),
          p_total: numero(uso.totalTokenCount), p_duracion: Date.now() - inicio,
          p_reintento: retry && /^\d+$/.test(retry) ? Math.min(Number(retry), 86400) : null,
        }).abortSignal(AbortSignal.timeout(3000)).throwOnError();
        registroGuardado = true;
      } catch { /* Las métricas no deben perder un reconocimiento válido. */ }
      if (input.accion === "comprobar" && !registroGuardado) return json(503, { error: "No se pudo registrar la comprobación. Intenta nuevamente." });
      if (ultimoEstado === 200 && respuesta) return json(200, { estado: ultimoEstado, respuesta });
      // Un modelo inexistente se cambia en Flutter; rotar llaves no lo corrige.
      // Otros errores de contenido tampoco deben repetirse con todas las llaves.
      if (![400, 401, 403, 408, 429, 500, 502, 503, 504].includes(ultimoEstado)) break;
    }
    const message = ultimoEstado === 429 ? "Cuota o límite temporal de las llaves disponibles alcanzado. Intenta más tarde."
      : [400, 401, 403].includes(ultimoEstado) ? "Gemini rechazó las credenciales o sus permisos. Administrador debe revisarlas."
      : ultimoEstado === 408 ? "Se agotó el tiempo de espera de Gemini. Conserva tus fotografías y vuelve a intentar."
      : ultimoEstado === 404 ? "Modelo no disponible." : "Gemini no pudo completar la solicitud. Conserva tus fotografías y vuelve a intentar.";
    return json(200, { estado: ultimoEstado, respuesta: { error: { message } } });
  } catch {
    return json(503, { error: "No se pudo contactar al reconocimiento. Conserva tus fotografías e intenta nuevamente." });
  }
});
