// Cronograma de Aulas — link temporário (10 min) para abrir o PDF do manual.
// Só entrega o link para quem pode ver o manual: administrador, aluno com o link da turma,
// ou instrutor de uma das matérias às quais o manual foi vinculado.
import { createClient } from "npm:@supabase/supabase-js@2";

const PREFIXO = "cronograma";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Método não permitido." }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const pub = req.headers.get("apikey") || Deno.env.get("SUPABASE_ANON_KEY") || "";
    const auth = req.headers.get("Authorization") || "";
    const body = await req.json().catch(() => ({}));
    const manual = String(body.manual || "");
    const token = body.token ? String(body.token) : null;
    if (!/^[0-9a-f-]{36}$/i.test(manual)) return json({ error: "Manual inválido." }, 400);

    // A permissão é conferida com a sessão de quem pediu (mesmas regras da plataforma)
    const userDb = createClient(url, pub, { auth: { persistSession: false }, global: { headers: auth ? { Authorization: auth } : {} } });
    const ok = await userDb.rpc(PREFIXO + "_pode_ver_manual", { p_manual: manual, p_token: token });
    if (ok.error) return json({ error: ok.error.message }, 400);
    if (ok.data !== true) return json({ error: "Você não tem acesso a este manual." }, 403);

    const admin = createClient(url, service, { auth: { persistSession: false } });
    const m = await admin.from(PREFIXO + "_manuais").select("arquivo").eq("id", manual).single();
    if (m.error || !m.data?.arquivo) return json({ error: "Arquivo do manual não encontrado." }, 404);
    const bucket = PREFIXO.replace(/_/g, "-") + "-manuais";
    const s = await admin.storage.from(bucket).createSignedUrl(m.data.arquivo, 600);
    if (s.error) return json({ error: s.error.message }, 400);
    return json({ url: s.data.signedUrl });
  } catch (e) {
    return json({ error: String((e as Error)?.message || e) }, 500);
  }
});
