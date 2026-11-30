// The suggestions Edge Function: handler.ts with the real things it talks
// to. Supabase sets SUPABASE_URL and the project's keys for every function
// (SUPABASE_SECRET_KEYS; the legacy SUPABASE_SERVICE_ROLE_KEY on older
// projects). RESEND_API_KEY and SUGGESTION_NOTIFY_TO are the project's own
// secrets, for the "a suggestion is waiting" email; without both, no email
// is sent. SUGGESTION_ADMIN_URL (optional, not secret: the admin page's
// base address) adds a link to the suggestion (email.ts). None of them is
// ever logged. This function never calls the tips function or a model
// (never_ai_test.ts).

import { createClient } from "@supabase/supabase-js";
import { adminKeyFrom } from "../_shared/admin_key.ts";
import { emailContent, httpsUrl } from "./email.ts";
import { handle, type Row, type Sent } from "./handler.ts";

const adminKey = adminKeyFrom(
  Deno.env.get("SUPABASE_SECRET_KEYS"),
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
);
const admin = adminKey === null ? null : createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  adminKey.key,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

const resendKey = Deno.env.get("RESEND_API_KEY") ?? "";
const notifyTo = Deno.env.get("SUGGESTION_NOTIFY_TO") ?? "";
const adminUrl = Deno.env.get("SUGGESTION_ADMIN_URL");

/** The fixed email: that one is waiting, with its link, never what it says.
 * 5 s, no retry. */
async function email(id: string): Promise<void> {
  const content = emailContent(adminUrl, id);
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      from: "Piggybow <notify@piggybow.com>",
      to: [notifyTo],
      subject: content.subject,
      text: content.text,
    }),
    signal: AbortSignal.timeout(5_000),
  });
  await res.body?.cancel();
  if (!res.ok) throw Object.assign(new Error("email"), { name: "EmailError", code: `http_${res.status}` });
}

// At start, names only: which of the variables this function expects are
// set, and which admin key it uses. Never a value.
console.log(JSON.stringify({
  start: "suggestions",
  set: Object.fromEntries(
    [
      "SUPABASE_URL",
      "SUPABASE_SECRET_KEYS",
      "SUPABASE_SERVICE_ROLE_KEY",
      "RESEND_API_KEY",
      "SUGGESTION_NOTIFY_TO",
      "SUGGESTION_ADMIN_URL",
    ].map((name) => [name, (Deno.env.get(name) ?? "") !== ""]),
  ),
  adminKey: adminKey?.from ?? "none",
  emailLink: httpsUrl(adminUrl) !== null,
}));

const outcomes = ["ok", "off", "cap", "used"] as const;

Deno.serve((req) =>
  handle(req, {
    admin: admin !== null,
    async userId(authorization) {
      const jwt = authorization?.match(/^Bearer (.+)$/)?.[1];
      if (!jwt) return null;
      const { data, error } = await admin!.auth.getUser(jwt);
      if (error || !data.user || !data.user.is_anonymous) return null;
      return data.user.id;
    },
    async send(uid, today, body, lang): Promise<Sent> {
      const { data, error } = await admin!.rpc("send_suggestion", { uid, today, body, lang });
      if (error) throw error;
      const row = (Array.isArray(data) ? data[0] : data) as
        | { outcome?: unknown; suggestion_id?: unknown; sent_at?: unknown }
        | undefined;
      const outcome = outcomes.find((o) => o === row?.outcome);
      if (!outcome) throw new Error("send_suggestion: an unexpected answer");
      if (outcome !== "ok") return { outcome };
      if (typeof row?.suggestion_id !== "string" || typeof row.sent_at !== "string") {
        throw new Error("send_suggestion: no id");
      }
      return { outcome, id: row.suggestion_id, createdAt: row.sent_at };
    },
    async list(uid) {
      const { data, error } = await admin!.rpc("my_suggestions", { uid });
      if (error) throw error;
      return (data ?? []) as Row[];
    },
    async seen(uid) {
      const { error } = await admin!.rpc("seen_replies", { uid });
      if (error) throw error;
    },
    async remove(uid, sid) {
      const { error } = await admin!.rpc("delete_suggestion", { uid, sid });
      if (error) throw error;
    },
    async forget(uid) {
      const { error } = await admin!.auth.admin.deleteUser(uid);
      if (error) throw error;
    },
    async emailSlot(today) {
      const { data, error } = await admin!.rpc("suggestion_email_slot", { today });
      if (error) throw error;
      return data === true;
    },
    email: resendKey !== "" && notifyTo !== "" ? email : null,
    today: () => new Date().toISOString().slice(0, 10),
    log: (line) => console.log(JSON.stringify(line)),
  })
);
