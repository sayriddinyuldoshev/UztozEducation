// Joylash: supabase functions deploy ai && supabase secrets set ANTHROPIC_API_KEY=... (kalit faqat serverda)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type" };
const out = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, "Content-Type": "application/json" } });
const KINDS = ["hujjat", "taqdimot", "tahlil", "yangi", "ustoz"];
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key) return out({ message: "AI hali sozlanmagan: administrator ANTHROPIC_API_KEY ni Supabase maxfiy o‘zgaruvchisiga qo‘shishi kerak." }, 503);
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: { user } } = await sb.auth.getUser((req.headers.get("Authorization") ?? "").replace("Bearer ", ""));
  if (!user) return out({ message: "Avval tizimga kiring." }, 401);
  const { data: ok } = await sb.rpc("has_access", { uid: user.id });
  if (!ok) return out({ message: "Premium yoki sinov muddati kerak." }, 403);
  const { data: lim } = await sb.from("settings").select("value").eq("key", "daily_limit").maybeSingle();
  const { data: adm } = await sb.from("admin_roles").select("user_id").eq("user_id", user.id).maybeSingle();
  const day = new Date(); day.setUTCHours(0, 0, 0, 0);
  const { count } = await sb.from("usage_logs").select("id", { count: "exact", head: true }).eq("user_id", user.id).gte("created_at", day.toISOString());
  if (!adm && (count ?? 0) >= Number(lim?.value ?? 50)) return out({ message: "Kunlik AI limiti tugadi. Ertaga qayta urinib ko‘ring." }, 429);
  let body: any; try { body = await req.json(); } catch { return out({ message: "Noto‘g‘ri so‘rov." }, 400); }
  const msgs = Array.isArray(body.messages) ? body.messages.slice(-14) : [];
  if (!msgs.length || msgs.some((m: any) => !["user", "assistant"].includes(m.role) || typeof m.content !== "string" || m.content.length > 20000)) return out({ message: "Noto‘g‘ri so‘rov." }, 400);
  const r = await fetch("https://api.anthropic.com/v1/messages", { method: "POST", headers: { "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json" }, body: JSON.stringify({ model: Deno.env.get("AI_MODEL") ?? "claude-sonnet-5-5", max_tokens: 4000, messages: msgs }) });
  if (!r.ok) return out({ message: "AI xizmati xatosi (" + r.status + ")." }, 502);
  const j = await r.json();
  await sb.from("usage_logs").insert({ user_id: user.id, kind: KINDS.includes(body.kind) ? body.kind : "ustoz" });
  return out({ text: (j.content ?? []).filter((b: any) => b.type === "text").map((b: any) => b.text).join("") });
});
