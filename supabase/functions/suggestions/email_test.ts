import { EMAIL_LINE, emailContent } from "./email.ts";
import { assertEquals } from "../_shared/test_util.ts";

const ID = "5a000000-0000-4000-8000-000000000001";
const BASE = "https://example.invalid/admin?app=piggybow";
const none = { subject: EMAIL_LINE, text: EMAIL_LINE };

Deno.test("the email: the fixed line, and the suggestion's link when a base is set", () => {
  assertEquals(EMAIL_LINE, "1 new Piggybow suggestion");
  assertEquals(emailContent(undefined, ID), none);
  assertEquals(emailContent("", ID), none);
  assertEquals(emailContent(BASE, ID), {
    subject: EMAIL_LINE,
    text: `${EMAIL_LINE}\n\n${BASE}&id=${ID}`,
  });
  // A base without a query: the id is its first parameter.
  assertEquals(emailContent("https://example.invalid/admin", ID).text, `${EMAIL_LINE}\n\nhttps://example.invalid/admin?id=${ID}`);
});

Deno.test("the email: anything but a plain https base gives no link", () => {
  for (
    const bad of [
      "http://example.invalid/admin?app=piggybow",
      "javascript:alert(1)",
      "not a url",
      "https://user:pass@example.invalid/admin",
      "https://example.invalid/admin?app=piggybow#x",
    ]
  ) {
    assertEquals(emailContent(bad, ID), none, bad);
  }
});

Deno.test("the email never carries a suggestion's text: only a uuid joins the link", () => {
  for (const notAnId of ["More colours, please.", `${ID}&x=1`, "", ID.toUpperCase()]) {
    assertEquals(emailContent(BASE, notAnId), none, notAnId);
  }
});
