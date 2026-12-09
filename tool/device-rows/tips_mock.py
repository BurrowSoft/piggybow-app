#!/usr/bin/env python3
"""A mock of Piggybow's tips server (S1's API) for the AI-tips device rows.

Started by a rows script on the CI runner; the emulator reaches it at
http://10.0.2.2:<port> through the staging-debug-only TIPS_TEST_URL (kind
tips-mock). Python's standard library only.

    tips_mock.py <port> <log.jsonl> <contract.json>

The app's side (S1, as PB Mobile Dev gave it):
  POST /auth/v1/signup                      anonymous sign-in → a session
  POST /auth/v1/token?grant_type=refresh_token
  POST /functions/v1/pig-tip                the contract's body → 200 {"tip","sig"}
                                            (headers x-tip-model, x-tip-usage)
                                            or 204 (no tip today); 401 without
                                            a live token; 400 on a bad body
  POST /functions/v1/pig-tip/report         {"tip","reason","model","sig"} → 204
                                            when tip, model and sig are the
                                            ones served; else 400
  POST /functions/v1/pig-tip/forget         deletes the anonymous user → 204
  Suggestions (#128's client, the same endpoint as tips; its own anonymous id):
  POST /functions/v1/suggestions/send       exactly {"body","lang"} → 201
                                            {"id","created_at"}; 429 {"code":"used"}
                                            past 3 a UTC day per id (a delete
                                            never frees one, as on the server);
                                            else per the suggest mode below
  POST /functions/v1/suggestions/list       {} → 200 {"items":[{id, body, created_at, seen}]}
  POST /functions/v1/suggestions/seen       {} → 204
  POST /functions/v1/suggestions/delete     exactly {"id"}, a lowercase UUID → 204 (also for one not there)
  POST /functions/v1/suggestions/forget     {} → deletes the anonymous user → 204
                                            (each: 401 without a live token; any
                                            other body 400 + INVALID, as the
                                            handler; the text NFC + trimmed, times
                                            in utcMicros' form …SS.ffffffZ)
The rows script's side (from the runner only, 127.0.0.1):
  POST /__mock/mode?m=tip|nosig|nomodel|timeout|cap|none|error|503   pig-tip's next answers
  POST /__mock/report?m=ok|cap                                report's answers
  POST /__mock/suggest?m=ok|used|cap|off|error|timeout        suggestions/send's answers
  GET  /__mock/log                                  every request so far, JSON lines
  POST /__mock/forget?s=N                           hold each pig-tip/forget answer N s (0: none)
  POST /__mock/reset                                forget everything

Every request is logged with its path, the anonymous id behind its token,
and, for pig-tip, whether its body passed the contract. A body that fails
gets 400 {"code":"invalid_value"} and an INVALID line: a row reading the log
fails on any. Every suggestions request is also logged with its body whole
and its header names; "extra_headers" lists any header that is neither
transport (Host, Content-Type, …) nor apikey, Authorization or x-region, so
a row can prove nothing else rides along (SG-6).
"""
import base64
import json
import re
import sys
import threading
import time
import unicodedata
import uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = int(sys.argv[1])
LOG = sys.argv[2]
CONTRACT = json.load(open(sys.argv[3], encoding="utf-8"))

LOCK = threading.Lock()
STATE = {"mode": "tip", "report_mode": "ok", "tokens": {}, "refresh": {},
         "users": set(), "count": 0, "served": {},  # served: tip text → sig
         "sg_mode": "ok", "sg_items": {}, "sg_used": {}}  # sg_items: id → [item]; sg_used: (id, UTC day) → sends
SG_LANGS = {"en", "de", "pt", "es", "fr"}
SG_MAX_BODY = 1000  # Suggestion.maxBody
SG_PER_DAY = 3      # suggestion_settings.per_person_daily's default
# Headers any HTTP client sends on its own; anything else but apikey,
# Authorization and x-region is "extra".
TRANSPORT = {"host", "content-type", "content-length", "user-agent", "accept",
             "accept-encoding", "transfer-encoding", "connection"}
SG_ALLOWED = TRANSPORT | {"apikey", "authorization", "x-region"}
# As the real handler (feat/suggestions-functions e8b07107, _shared/http.ts):
UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")  # UUID


def object_with(body, allowed):
    """objectWith: an object whose keys are all in allowed, else None."""
    if not isinstance(body, dict):
        return None
    return body if all(k in allowed for k in body) else None


def clean_body(raw):
    """cleanBody: NFC, trimmed, 1 to 1,000 code points; None otherwise."""
    if not isinstance(raw, str):
        return None
    # Python's strip() also strips U+001C to U+001F, which JS trim() keeps: only a
    # body made of those controls differs (the Reviewer: no need to match).
    text = unicodedata.normalize("NFC", raw).strip()
    return text if 1 <= len(text) <= SG_MAX_BODY else None


def utc_micros():
    """utcMicros' form: UTC, always 6 fractional digits."""
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
TIPS = [
    "Try one no-spend day before the weekend.",
    "Look back at what felt worth it this week, and plan one more of those.",
    "Put a small amount toward your goal today, even a little.",
]
REASONS = {"unhelpful", "wrong", "upsetting", "advice", "other"}
MODEL = "mock-model-1"


def log(entry):
    entry["t"] = time.strftime("%H:%M:%S", time.gmtime())
    with LOCK, open(LOG, "a", encoding="utf-8") as f:
        f.write(json.dumps(entry, ensure_ascii=False) + "\n")


def b64(d):
    return base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode()


def session(sub):
    access = ".".join([b64({"alg": "none", "typ": "JWT"}),
                       b64({"sub": sub, "is_anonymous": True, "role": "authenticated"}),
                       "mock"])
    refresh = uuid.uuid4().hex
    STATE["tokens"][access] = sub
    STATE["refresh"][refresh] = sub
    return {"access_token": access, "token_type": "bearer", "expires_in": 3600,
            "refresh_token": refresh, "user": {"id": sub, "is_anonymous": True}}


def contract_problems(body):
    """What's wrong with a pig-tip body, against the contract; [] when right."""
    c = CONTRACT
    p = []
    if not isinstance(body, dict):
        return ["not an object"]
    allowed = set(c["required"]) | set(c["optional"])
    p += [f"extra field {k}" for k in body if k not in allowed]
    p += [f"missing {k}" for k in c["required"] if k not in body]

    def is_int(v):
        return isinstance(v, int) and not isinstance(v, bool)

    if "language" in body and body["language"] not in c["languages"]:
        p.append(f"language {body['language']!r}")
    w = body.get("weekday")
    if "weekday" in body and not (is_int(w) and c["weekday"]["min"] <= w <= c["weekday"]["max"]):
        p.append(f"weekday {w!r}")
    shares = body.get("category_shares", {})
    if not isinstance(shares, dict):
        p.append("category_shares not an object")
    else:
        bad = [k for k in shares if k not in c["category_keys"]]
        p += [f"category key {k!r}" for k in bad]
        if len([k for k in shares if k != "yours"]) > c["max_built_in_categories"]:
            p.append("more than the top built-in categories")
        p += [f"share {k}={v!r}" for k, v in shares.items()
              if not (is_int(v) and c["percent"]["min"] <= v <= c["percent"]["max"])]
    feel = body.get("feelings", {})
    if not isinstance(feel, dict):
        p.append("feelings not an object")
    else:
        p += [f"feeling {k!r}" for k in feel if k not in c["feelings"]]
        p += [f"feeling count {k}={v!r}" for k, v in feel.items() if not (is_int(v) and v >= 0)]
    for k in ("saves", "active_goals"):
        if k in body and not (is_int(body[k]) and body[k] >= 0):
            p.append(f"{k} {body[k]!r}")
    for k in ("plan_percent", "goal_percent"):
        if k in body and not (is_int(body[k]) and c["percent"]["min"] <= body[k] <= c["percent"]["max"]):
            p.append(f"{k} {body[k]!r}")
    picks = body.get("picks", [])
    if not isinstance(picks, list) or any(x not in c["picks"] for x in picks):
        p.append(f"picks {picks!r}")
    return p


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):  # the JSON log is the record
        pass

    def reply(self, code, body=None, headers=None):
        data = b"" if body is None else json.dumps(body).encode()
        self.send_response(code)
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        if body is not None:
            self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if data:
            self.wfile.write(data)

    def raw_body(self):
        # dart:io's HttpClient sends a body without a Content-Length as
        # Transfer-Encoding: chunked (the app's IoTipsHttp does): read both.
        if "chunked" in (self.headers.get("Transfer-Encoding") or "").lower():
            out = b""
            while len(out) <= 65536:
                size = int(self.rfile.readline(1024).split(b";")[0].strip() or b"0", 16)
                if size == 0:
                    while self.rfile.readline(1024) not in (b"\r\n", b"\n", b""):
                        pass  # trailers, up to the blank line
                    break
                out += self.rfile.read(size)
                self.rfile.readline(1024)  # the CRLF after each chunk
            return out
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n else b""

    def body(self):
        raw = self.raw_body()
        try:
            return json.loads(raw) if raw else None
        except ValueError:
            return "<not json>"

    def sub(self):
        auth = self.headers.get("Authorization", "")
        tok = auth[7:] if auth.startswith("Bearer ") else ""
        with LOCK:
            s = STATE["tokens"].get(tok)
            return s if s in STATE["users"] else None

    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/__mock/log" and self.client_address[0] == "127.0.0.1":
            data = open(LOG, "rb").read() if __import__("os").path.exists(LOG) else b""
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        self.reply(404, {"code": "not_found"})

    def do_POST(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        local = self.client_address[0] == "127.0.0.1"
        if u.path == "/__mock/mode" and local:
            STATE["mode"] = (q.get("m") or ["tip"])[0]
            return self.reply(204)
        if u.path == "/__mock/report" and local:
            STATE["report_mode"] = (q.get("m") or ["ok"])[0]
            return self.reply(204)
        if u.path == "/__mock/suggest" and local:
            STATE["sg_mode"] = (q.get("m") or ["ok"])[0]
            return self.reply(204)
        if u.path == "/__mock/forget" and local:
            # group-wipeprogress: hold each /pig-tip/forget answer this many
            # seconds (a slow network; the app waits up to its 15 s timeout)
            STATE["forget_hold"] = float((q.get("s") or ["0"])[0])
            return self.reply(204)
        if u.path == "/__mock/reset" and local:
            with LOCK:
                STATE.update(tokens={}, refresh={}, users=set(), count=0, mode="tip",
                             report_mode="ok", served={}, sg_mode="ok", sg_items={}, sg_used={}, forget_hold=0)
            open(LOG, "w").close()
            return self.reply(204)
        has_key = bool(self.headers.get("apikey"))
        body = self.body()
        if u.path == "/auth/v1/signup":
            sub = str(uuid.uuid4())
            with LOCK:
                STATE["users"].add(sub)
                s = session(sub)
            log({"path": u.path, "apikey": has_key, "id": sub})
            return self.reply(200, s)
        if u.path == "/auth/v1/token" and q.get("grant_type") == ["refresh_token"]:
            rt = body.get("refresh_token") if isinstance(body, dict) else None
            with LOCK:
                sub = STATE["refresh"].get(rt)
                ok = sub in STATE["users"]
                s = session(sub) if ok else None
            log({"path": u.path + "?refresh", "apikey": has_key, "id": sub, "ok": ok})
            return self.reply(200, s) if ok else self.reply(400, {"code": "invalid_grant"})
        sub = self.sub()
        if u.path == "/functions/v1/pig-tip":
            if not sub:
                log({"path": u.path, "apikey": has_key, "id": None, "code": 401})
                return self.reply(401, {"code": "unauthorized"})
            probs = contract_problems(body)
            if probs:
                log({"path": u.path, "id": sub, "code": 400, "INVALID": probs, "body": body})
                return self.reply(400, {"code": "invalid_value"})
            mode = STATE["mode"]
            entry = {"path": u.path, "apikey": has_key, "id": sub, "mode": mode,
                     "region": self.headers.get("x-region"), "body": body}
            if mode == "timeout":
                log({**entry, "code": "held 20 s"})
                time.sleep(20)
                return self.reply(204)
            if mode == "cap":
                log({**entry, "code": 429})
                return self.reply(429, {"code": "cap"})
            if mode == "error":
                log({**entry, "code": 500})
                return self.reply(500, {"code": "error"})
            if mode == "503":
                log({**entry, "code": 503})
                return self.reply(503, {"code": "unavailable"})
            if mode == "none":
                log({**entry, "code": 204})
                return self.reply(204)
            with LOCK:
                tip = TIPS[STATE["count"] % len(TIPS)]
                STATE["count"] += 1
                sig = f"mock-sig-{STATE['count']}"
                STATE["served"][tip] = sig
            headers = {"x-tip-model": MODEL, "x-tip-usage": "in=120;out=18"}
            if mode == "nosig":  # a 200 without a usable sig: the app's own tip
                log({**entry, "code": 200, "tip": tip, "sig": None})
                return self.reply(200, {"tip": tip}, headers)
            if mode == "nomodel":  # a 200 without x-tip-model: also no tip
                log({**entry, "code": 200, "tip": tip, "sig": sig, "model": None})
                return self.reply(200, {"tip": tip, "sig": sig}, {"x-tip-usage": "in=120;out=18"})
            log({**entry, "code": 200, "tip": tip, "sig": sig})
            return self.reply(200, {"tip": tip, "sig": sig}, headers)
        if u.path == "/functions/v1/pig-tip/report":
            with LOCK:
                served = dict(STATE["served"])
            ok = (sub and isinstance(body, dict)
                  and set(body) == {"tip", "reason", "model", "sig"}
                  and isinstance(body["tip"], str) and 1 <= len(body["tip"]) <= 400
                  and body["reason"] in REASONS and body["model"] == MODEL
                  and served.get(body["tip"]) == body["sig"])
            if ok and STATE["report_mode"] == "cap":
                log({"path": u.path, "id": sub, "code": 429, "report": body})
                return self.reply(429, {"code": "cap"})
            log({"path": u.path, "id": sub, "code": 204 if ok else 400, "report": body})
            return self.reply(204) if ok else self.reply(400, {"code": "invalid_value"})
        if u.path == "/functions/v1/pig-tip/forget":
            hold = STATE.get("forget_hold", 0)
            if hold:
                time.sleep(hold)
            with LOCK:
                if sub:
                    STATE["users"].discard(sub)
            log({"path": u.path, "id": sub, "code": 204 if sub else 401, "held": hold})
            return self.reply(204) if sub else self.reply(401, {"code": "unauthorized"})
        if u.path.startswith("/functions/v1/suggestions/"):
            return self.suggestions(u.path, sub, body, has_key)
        log({"path": u.path, "code": 404})
        self.reply(404, {"code": "not_found"})

    def suggestions(self, path, sub, body, has_key):
        names = sorted(k.lower() for k in self.headers.keys())
        entry = {"path": path, "apikey": has_key, "id": sub, "region": self.headers.get("x-region"),
                 "headers": names, "extra_headers": [n for n in names if n not in SG_ALLOWED],
                 "body": body}
        if not sub:
            log({**entry, "code": 401})
            return self.reply(401, {"code": "unauthorized"})
        route = path[len("/functions/v1/suggestions/"):]
        # Each route's body, as the handler checks it (handler.ts:103-115, 136-146, 176):
        # list, seen, forget: an object with no fields ({}); delete: exactly
        # {"id"}, a lowercase UUID; send: below. Anything else 400 + INVALID.
        probs = []
        if not isinstance(body, dict):
            probs.append("not an object")
        elif route in ("list", "seen", "forget"):
            probs += [f"extra field {k}" for k in body]
        elif route == "delete":
            probs += [f"extra field {k}" for k in body if k != "id"]
            if not (isinstance(body.get("id"), str) and UUID.fullmatch(body["id"])):
                probs.append("id not a lowercase UUID")
        if probs:
            log({**entry, "code": 400, "INVALID": probs})
            return self.reply(400, {"code": "invalid_value"})
        if route == "send":
            text = clean_body(body.get("body"))
            probs += [f"extra field {k}" for k in body if k not in ("body", "lang")]
            probs += [f"missing {k}" for k in ("body", "lang") if k not in body]
            if "body" in body and text is None:
                probs.append("body not 1 to 1000 characters (NFC, trimmed)")
            if "lang" in body and body.get("lang") not in SG_LANGS:
                probs.append(f"lang {body.get('lang')!r}")
            if probs:
                log({**entry, "code": 400, "INVALID": probs})
                return self.reply(400, {"code": "invalid_value"})
            mode = STATE["sg_mode"]
            if mode == "timeout":
                log({**entry, "mode": mode, "code": "held 20 s"})
                time.sleep(20)
                return self.reply(503, {"code": "off"})
            fixed = {"used": (429, {"code": "used"}), "cap": (429, {"code": "cap"}),
                     "off": (503, {"code": "off"}), "error": (500, {"code": "error"})}
            if mode in fixed:
                code, answer = fixed[mode]
                log({**entry, "mode": mode, "code": code})
                return self.reply(code, answer)
            day = time.strftime("%Y-%m-%d", time.gmtime())
            with LOCK:
                n = STATE["sg_used"].get((sub, day), 0)
                if n >= SG_PER_DAY:
                    item = None
                else:
                    STATE["sg_used"][(sub, day)] = n + 1
                    item = {"id": str(uuid.uuid4()), "body": text,  # kept as the server keeps it: NFC, trimmed
                            "created_at": utc_micros(), "seen": True}
                    STATE["sg_items"].setdefault(sub, []).insert(0, item)
            if item is None:
                log({**entry, "mode": mode, "code": 429, "used_today": n})
                return self.reply(429, {"code": "used"})
            log({**entry, "mode": mode, "code": 201, "sent_id": item["id"], "used_today": n + 1})
            return self.reply(201, {"id": item["id"], "created_at": item["created_at"]})
        if route == "list":
            with LOCK:
                items = list(STATE["sg_items"].get(sub, []))
            log({**entry, "code": 200, "items": len(items)})
            return self.reply(200, {"items": items})
        if route == "seen":
            log({**entry, "code": 204})
            return self.reply(204)
        if route == "delete":
            want = body["id"]
            with LOCK:
                before = STATE["sg_items"].get(sub, [])
                STATE["sg_items"][sub] = [i for i in before if i["id"] != want]
                gone = len(before) - len(STATE["sg_items"][sub])
            log({**entry, "code": 204, "deleted": gone})
            return self.reply(204)
        if route == "forget":
            with LOCK:
                STATE["users"].discard(sub)
                STATE["sg_items"].pop(sub, None)
            log({**entry, "code": 204})
            return self.reply(204)
        log({**entry, "code": 404})
        return self.reply(404, {"code": "not_found"})


if __name__ == "__main__":
    open(LOG, "a").close()
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
