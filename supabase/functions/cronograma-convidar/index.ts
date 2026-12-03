// Cronograma de Aulas — acesso de pessoas à plataforma (só administradores podem chamar).
// action "invite": garante o acesso no cronograma e envia o convite por e-mail.
// action "link":   garante o acesso e devolve um link para criar/redefinir a senha (para enviar por WhatsApp).
// action "status": informa se cada e-mail já tem conta, se confirmou e o último acesso.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const validEmail = (e: string) => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e);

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
    // Confere se quem chamou é administrador usando a própria sessão dele (mesmas regras da plataforma)
    const pub = req.headers.get("apikey") || Deno.env.get("SUPABASE_ANON_KEY") || "";
    const userDb = createClient(url, pub, { auth: { persistSession: false }, global: { headers: { Authorization: "Bearer " + token } } });
    const { data: isAdmin, error: admErr } = await userDb.rpc("cronograma_is_admin");
    if (admErr) console.error("is_admin", admErr.message);
    if (isAdmin !== true) return json({ error: "Somente administradores podem fazer isso." }, 403);

    const body = await req.json().catch(() => ({}));
    const action = String(body.action || "invite");

    // Lista de usuários do Auth (projeto pequeno: até 1000)
    const listUsers = async () => {
      const { data, error } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
      if (error) { console.error("listUsers", error.message); throw error; }
      return data.users;
    };

    if (action === "status") {
      const emails: string[] = (Array.isArray(body.emails) ? body.emails : []).map((e: string) => String(e).toLowerCase());
      const users = await listUsers();
      const out: Record<string, unknown> = {};
      for (const e of emails) {
        const u = users.find((x) => (x.email || "").toLowerCase() === e);
        out[e] = u ? { conta: true, confirmado: !!u.email_confirmed_at, ultimo_login: u.last_sign_in_at || null } : { conta: false };
      }
      return json({ status: out });
    }

    const email = String(body.email || "").trim().toLowerCase();
    const nome = String(body.nome || "").trim();
    const redirectTo = String(body.redirectTo || "");
    if (!validEmail(email)) return json({ error: "E-mail inválido." }, 400);
    const opts: Record<string, unknown> = /^https:\/\//.test(redirectTo) ? { redirectTo } : {};

    // Acesso no cronograma: não rebaixa quem já é admin/equipe; novos entram como "papelPadrao" (instrutor)
    const { data: existing } = await userDb.from("cronograma_membros").select("papel,nome").eq("email", email).maybeSingle();
    const papelPadrao = ["admin", "equipe", "instrutor"].includes(body.papel) ? body.papel : "instrutor";
    const papel = existing ? existing.papel : papelPadrao;
    const up = await userDb.from("cronograma_membros").upsert({ email, nome: nome || existing?.nome || email, papel, ativo: true }, { onConflict: "email" });
    if (up.error) return json({ error: up.error.message }, 400);

    if (action === "link") {
      const users = await listUsers();
      const u = users.find((x) => (x.email || "").toLowerCase() === email);
      const type = u ? "recovery" : "invite";
      const { data, error } = await admin.auth.admin.generateLink({ type, email, options: opts } as never);
      if (error) return json({ error: error.message }, 400);
      const props = (data as { properties?: { action_link?: string; hashed_token?: string } })?.properties || {};
      // Link direto para a tela "Crie sua senha" do cronograma: o código só é usado quando a pessoa salva a senha
      // (pré-visualização do WhatsApp não gasta o link e não depende do redirecionamento do Supabase).
      let link = props.action_link || "";
      if (props.hashed_token && /^https:\/\//.test(redirectTo)) {
        const u = new URL(redirectTo);
        u.search = "";
        u.hash = "";
        u.searchParams.set("acesso", type);
        u.searchParams.set("token_hash", props.hashed_token);
        u.searchParams.set("email", email);
        link = u.toString();
      }
      return json({ status: type === "invite" ? "new" : "existing", link, papel });
    }

    // action "invite" (e-mail)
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
