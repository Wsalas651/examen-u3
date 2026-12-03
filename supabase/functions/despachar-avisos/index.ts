import { createClient } from "https://esm.sh/@supabase/supabase-js@2.119.2";

const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (status: number, body: unknown) => new Response(JSON.stringify(body), {
  status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
});
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
const encoded = (value: unknown) => b64(new TextEncoder().encode(JSON.stringify(value)));

async function accessToken(): Promise<string> {
  const credentials = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") ?? "{}");
  if (credentials.project_id !== Deno.env.get("FIREBASE_PROJECT_ID") || credentials.type !== "service_account") throw Error("configuration");
  const pem = credentials.private_key.replace(/-----[^-]+-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(pem), c => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const input = `${encoded({ alg: "RS256", typ: "JWT" })}.${encoded({ iss: credentials.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging", aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600 })}`;
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(input));
  const response = await fetch("https://oauth2.googleapis.com/token", { method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: `${input}.${b64(new Uint8Array(signature))}` }),
    signal: AbortSignal.timeout(15000) });
  const result = await response.json();
  if (!response.ok || !result.access_token) throw Error("configuration");
  return result.access_token;
}

// Endpoint privado: secreto de despacho en Vault/Edge, nunca en Flutter o Git.
async function autorizado(req: Request): Promise<boolean> {
 const secret = Deno.env.get("SITRA_DISPATCH_SECRET");
 const supplied = req.headers.get("x-sitra-dispatch");
 if (!secret || !supplied || supplied.length > 256) return false;
 const a = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret)));
 const b = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(supplied)));
 let delta = 0; for(let i=0;i<a.length;i++) delta |= a[i]^b[i];
 return delta === 0;
}
Deno.serve(async req => {
 if(req.method !== "POST") return json(405,{error:"Método no permitido"});
 if(!await autorizado(req)) return json(403,{error:"Sin autorización"});
 const server = createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false,autoRefreshToken:false}});
 let body; try { const raw = await req.text(); if(raw.length>1024) return json(400,{error:"Solicitud no válida"}); body = JSON.parse(raw || "{}"); }
 catch { return json(400,{error:"Solicitud no válida"}); }
 if(!body || typeof body !== "object" || Array.isArray(body)) return json(400,{error:"Solicitud no válida"});
 const project = Deno.env.get("FIREBASE_PROJECT_ID")!;
 let bearer: string;
 try { bearer = await accessToken(); } catch { return json(503,{error:"No se pudo conectar con Firebase"}); }
 const send = (message: unknown, validate = false) => fetch(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(project)}/messages:send`,{
   method:"POST",headers:{Authorization:`Bearer ${bearer}`,"Content-Type":"application/json"},
   body:JSON.stringify({validate_only:validate,message}),signal:AbortSignal.timeout(15000)});
 if(body.validar_configuracion === true){
   const {data,error} = await server.from("dispositivos_push").select("token").eq("activo",true).limit(1);
   if(error || !data?.length) return json(200,{configuracion_oauth:true,validacion_fcm:false,motivo:"Sin dispositivo activo"});
   try { const response = await send({token:data[0].token,notification:{title:"SITRA-Luz",body:"Validación sin envío"}},true);
    return json(response.ok?200:503,{configuracion_oauth:true,validacion_fcm:response.ok,sin_envio:true});
   }catch{return json(503,{error:"No se pudo validar FCM"});}
 }
 const {data:jobs,error} = await server.rpc("reclamar_envios_avisos",{p_limite:20});
 if(error) return json(503,{error:"No se pudo consultar la cola"});
 const results = await Promise.all((jobs ?? []).map(async (job: Record<string,string>) => {
   let ok=false,invalid=false;
   try {
    const response = await send({token:job.token,notification:{title:job.titulo,body:job.mensaje},
      data:{notification_id:job.notificacion_id,usuario_id:job.usuario_id,tipo:job.tipo},
      android:{priority:"HIGH",ttl:"3600s",notification:{channel_id:"sitra_avisos_mensaje_v2",sound:"sitra_mensaje",vibrate_timings:["0s","0.06s"],tag:job.notificacion_id}}});
    ok=response.ok;
    if(!ok){const failure=await response.json().catch(()=>({})); invalid=failure.error?.details?.some((d:{errorCode?:string})=>d.errorCode === "UNREGISTERED") ?? false;}
   }catch{/* Reintento posterior con identidad estable; no registrar tokens ni credenciales. */}
   const {error:finish} = await server.rpc("finalizar_envio_aviso",{p_id:job.id,p_reclamacion:job.reclamacion,p_exito:ok,p_token_invalido:invalid,p_token:job.token});
   return ok && !finish;
 }));
 return json(200,{procesados:results.length,enviados:results.filter(Boolean).length});
});
