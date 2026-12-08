// The "a suggestion is waiting" email: fixed words, and a link to that
// suggestion on the admin page when the function is given the page's base
// address (SUGGESTION_ADMIN_URL, https, set on the project; never in the
// repo). The link adds only the suggestion's id, a uuid: the email never
// carries a suggestion's text.

import { UUID } from "../_shared/http.ts";

export const EMAIL_LINE = "1 new Piggybow suggestion";

export type EmailContent = { subject: string; text: string };

/** The email for suggestion [id], linking to it from [adminUrl] (unset,
 * empty or not a plain https address, or an id that isn't a uuid: no
 * link). */
export function emailContent(adminUrl: string | undefined, id: string): EmailContent {
  const base = httpsUrl(adminUrl);
  if (base === null || !UUID.test(id)) return { subject: EMAIL_LINE, text: EMAIL_LINE };
  const link = `${base}${base.includes("?") ? "&" : "?"}id=${encodeURIComponent(id)}`;
  return { subject: EMAIL_LINE, text: `${EMAIL_LINE}\n\n${link}` };
}

/** [raw] as a plain https address with no fragment, else null. */
export function httpsUrl(raw: string | undefined): string | null {
  if (!raw) return null;
  try {
    const url = new URL(raw.trim());
    const plain = url.protocol === "https:" && url.username === "" && url.password === "" && url.hash === "";
    return plain ? url.href : null;
  } catch {
    return null;
  }
}
