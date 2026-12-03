// Cronograma de Aulas — convida um instrutor para acessar a plataforma.
// Só administradores do cronograma podem chamar. Cria/atualiza o acesso (papel "instrutor")
// e envia o e-mail de convite do Supabase Auth.
import { createClient } from "npm:@supabase/supabase-js@2";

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
    const admin = createClient(url, service, { auth: { persistSession: false } });

    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    if (!token) return json({ error: "Sessão ausente." }, 401);
    const { data: who, error: whoErr } = await admin.auth.getUser(token);
    if (whoErr || !who?.user?.email) return json({ error: "Sessão inválida. Entre novamente." }, 401);
    const callerEmail = who.user.email.toLowerCase();
    const { data: caller } = await admin.from("cronograma_membros").select("papel,ativo").eq("email", callerEmail).maybeSingle();
    if (!caller || !caller.ativo || caller.papel !== "admin") return json({ error: "Somente administradores podem dar acesso." }, 403);

    const body = await req.json().catch(() => ({}));
    const email = String(body.email || "").trim().toLowerCase();
    const nome = String(body.nome || "").trim();
    const redirectTo = String(body.redirectTo || "");
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: "E-mail inválido." }, 400);

    // Acesso no cronograma: não rebaixa quem já é admin/equipe
    const { data: existing } = await admin.from("cronograma_membros").select("papel").eq("email", email).maybeSingle();
    const papel = existing && existing.papel !== "instrutor" ? existing.papel : "instrutor";
    const up = await admin.from("cronograma_membros").upsert({ email, nome: nome || email, papel, ativo: true }, { onConflict: "email" });
    if (up.error) return json({ error: up.error.message }, 400);

    const opts: Record<string, unknown> = {};
    if (/^https:\/\//.test(redirectTo)) opts.redirectTo = redirectTo;
    const inv = await admin.auth.admin.inviteUserByEmail(email, opts);
    if (inv.error) {
      if (/already|registered|exists/i.test(inv.error.message)) return json({ status: "existing", papel });
      return json({ error: inv.error.message }, 400);
    }
    return json({ status: "invited", papel });
  } catch (e) {
    return json({ error: String((e as Error)?.message || e) }, 500);
  }
});
