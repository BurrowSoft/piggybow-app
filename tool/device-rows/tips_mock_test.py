#!/usr/bin/env python3
"""Host tests for tips_mock.py's suggestions side (the SG rows' mock).

Standard library only. Run on the CI runner before the emulator rows that
use the mock (no Python on the tester's PC):

    python3 tool/device-rows/tips_mock_test.py

Each test starts the mock on a free port with its own log. The red control
(RedControl) starts a copy of the mock with the send body check cut out, and
must see that copy accept a body the real mock refuses: proof the refusal
comes from the check, not from something else. Exit 0 only when all pass.
"""
import json
import os
import socket
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
MOCK = os.path.join(HERE, "tips_mock.py")
CONTRACT = {"required": [], "optional": [], "languages": ["en"], "weekday": {"min": 0, "max": 6},
            "category_keys": [], "max_built_in_categories": 0, "percent": {"min": 0, "max": 100},
            "feelings": [], "picks": []}
# The exact line the red control removes from its copy: if it isn't there,
# the control can't run and says so (it never passes by not cutting).
CUT = 'probs += [f"extra field {k}" for k in body if k not in ("body", "lang")]'


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


class Mock:
    def __init__(self, path=MOCK):
        self.dir = tempfile.mkdtemp()
        self.log = os.path.join(self.dir, "log.jsonl")
        contract = os.path.join(self.dir, "contract.json")
        with open(contract, "w", encoding="utf-8") as f:
            json.dump(CONTRACT, f)
        self.port = free_port()
        self.proc = subprocess.Popen([sys.executable, path, str(self.port), self.log, contract])
        for _ in range(50):
            try:
                socket.create_connection(("127.0.0.1", self.port), 0.2).close()
                return
            except OSError:
                time.sleep(0.1)
        raise RuntimeError("the mock didn't start")

    def stop(self):
        self.proc.terminate()
        self.proc.wait(5)

    def post(self, path, body=None, headers=None, raw=None):
        data = raw if raw is not None else (b"" if body is None else json.dumps(body).encode())
        req = urllib.request.Request(f"http://127.0.0.1:{self.port}{path}", data=data, method="POST",
                                     headers={"Content-Type": "application/json", **(headers or {})})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                text = r.read().decode()
                return r.status, (json.loads(text) if text else None)
        except urllib.error.HTTPError as e:
            text = e.read().decode()
            return e.code, (json.loads(text) if text else None)

    def lines(self):
        with open(self.log, encoding="utf-8") as f:
            return [json.loads(x) for x in f if x.strip()]

    def session(self):
        code, s = self.post("/auth/v1/signup", {}, {"apikey": "k"})
        assert code == 200, code
        return {"apikey": "k", "Authorization": "Bearer " + s["access_token"], "x-region": "eu"}

    def send(self, h, body):
        return self.post("/functions/v1/suggestions/send", body, h)


class SuggestionsMock(unittest.TestCase):
    def setUp(self):
        self.m = Mock()
        self.h = self.m.session()

    def tearDown(self):
        self.m.stop()

    def test_send_ok_and_listed(self):
        code, ans = self.m.send(self.h, {"body": "  An idea  ", "lang": "en"})
        self.assertEqual(code, 201)
        # utcMicros' form: UTC, always 6 fractional digits; the id a lowercase UUID
        self.assertRegex(ans["created_at"], r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$")
        self.assertRegex(ans["id"], r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
        code, lst = self.m.post("/functions/v1/suggestions/list", {}, self.h)
        self.assertEqual(code, 200)
        self.assertEqual([i["body"] for i in lst["items"]], ["An idea"])
        self.assertRegex(lst["items"][0]["created_at"], r"\.\d{6}Z$")
        sent = [x for x in self.m.lines() if x["path"].endswith("/send")]
        self.assertEqual(len(sent), 1)
        self.assertEqual(sent[0]["body"], {"body": "  An idea  ", "lang": "en"})  # logged whole
        self.assertEqual(sent[0]["extra_headers"], [])
        self.assertEqual(sent[0]["region"], "eu")

    def test_three_a_day_and_delete_frees_none(self):
        ids = []
        for i in range(3):
            code, ans = self.m.send(self.h, {"body": f"Idea {i}", "lang": "en"})
            self.assertEqual(code, 201)
            ids.append(ans["id"])
        self.assertEqual(self.m.send(self.h, {"body": "Idea 4", "lang": "en"}), (429, {"code": "used"}))
        self.assertEqual(self.m.post("/functions/v1/suggestions/delete", {"id": ids[0]}, self.h)[0], 204)
        self.assertEqual(self.m.send(self.h, {"body": "Idea 5", "lang": "en"}), (429, {"code": "used"}))
        code, lst = self.m.post("/functions/v1/suggestions/list", {}, self.h)
        self.assertEqual(len(lst["items"]), 2)
        # a new id has its own 3
        self.assertEqual(self.m.send(self.m.session(), {"body": "Other", "lang": "en"})[0], 201)

    def test_modes(self):
        want = {"used": (429, {"code": "used"}), "cap": (429, {"code": "cap"}),
                "off": (503, {"code": "off"}), "error": (500, {"code": "error"})}
        for mode, answer in want.items():
            self.assertEqual(self.m.post(f"/__mock/suggest?m={mode}")[0], 204)
            self.assertEqual(self.m.send(self.h, {"body": "Idea", "lang": "en"}), answer, mode)
        self.m.post("/__mock/suggest?m=ok")
        self.assertEqual(self.m.send(self.h, {"body": "Idea", "lang": "en"})[0], 201)

    def test_body_refused_unless_exactly_body_and_lang(self):
        bad = [{"body": "Idea", "lang": "en", "amount": 1200},  # anything extra
               {"body": "Idea"},                               # lang missing
               {"body": "Idea", "lang": "it"},                 # not one of the five
               {"body": "   ", "lang": "en"},                  # empty once trimmed
               {"body": "x" * 1001, "lang": "en"},             # over 1,000
               ["Idea", "en"]]                                 # not an object
        for b in bad:
            self.assertEqual(self.m.send(self.h, b), (400, {"code": "invalid_value"}), b)
        invalid = [x for x in self.m.lines() if "INVALID" in x]
        self.assertEqual(len(invalid), len(bad))
        self.assertEqual(self.m.send(self.h, {"body": "x" * 1000, "lang": "fr"})[0], 201)

    def test_nfc_counts_and_keeps(self):
        # 1000 × "e" + combining acute = 2000 code points, 1000 after NFC: accepted
        self.assertEqual(self.m.send(self.h, {"body": "é" * 1000, "lang": "fr"})[0], 201)
        # 1001 after NFC: refused
        self.assertEqual(self.m.send(self.h, {"body": "é" * 1001, "lang": "fr"}),
                         (400, {"code": "invalid_value"}))
        code, lst = self.m.post("/functions/v1/suggestions/list", {}, self.h)
        self.assertEqual(lst["items"][0]["body"], "é" * 1000)  # kept as NFC

    def test_other_routes_bodies(self):
        # list, seen, forget: exactly {} (objectWith(body, []))
        for route in ("list", "seen"):
            p = f"/functions/v1/suggestions/{route}"
            self.assertEqual(self.m.post(p, {"note": "x"}, self.h), (400, {"code": "invalid_value"}), route)
            self.assertEqual(self.m.post(p, None, self.h), (400, {"code": "invalid_value"}), route + " empty")
            self.assertEqual(self.m.post(p, [], self.h), (400, {"code": "invalid_value"}), route + " list")
            self.assertIn(self.m.post(p, {}, self.h)[0], (200, 204), route + " {}")
        # delete: exactly {"id"}, a lowercase UUID
        code, ans = self.m.send(self.h, {"body": "Idea", "lang": "en"})
        d = "/functions/v1/suggestions/delete"
        for bad in ({"id": "not-a-uuid"}, {"id": ans["id"].upper()}, {"id": ans["id"], "note": "x"},
                    {"id": ans["id"] + "\n"},  # Python's $ would pass it; JS's doesn't
                    {}, {"id": 7}):
            self.assertEqual(self.m.post(d, bad, self.h), (400, {"code": "invalid_value"}), bad)
        self.assertEqual(self.m.post(d, {"id": ans["id"]}, self.h)[0], 204)
        self.assertEqual(self.m.post(d, {"id": str(__import__("uuid").uuid4())}, self.h)[0], 204)  # not there: 204
        # forget, last (it ends the id)
        f = "/functions/v1/suggestions/forget"
        self.assertEqual(self.m.post(f, {"note": "x"}, self.h), (400, {"code": "invalid_value"}))
        self.assertEqual(self.m.post(f, {}, self.h)[0], 204)
        invalid = [x for x in self.m.lines() if "INVALID" in x]
        self.assertEqual(len(invalid), 2 * 3 + 6 + 1)

    def test_extra_header_is_logged(self):
        self.m.send({**self.h, "x-device-id": "abc"}, {"body": "Idea", "lang": "en"})
        sent = [x for x in self.m.lines() if x["path"].endswith("/send")][-1]
        self.assertEqual(sent["extra_headers"], ["x-device-id"])

    def test_no_token_is_401_and_logged(self):
        for route in ("send", "list", "seen", "delete", "forget"):
            code, _ = self.m.post(f"/functions/v1/suggestions/{route}", {"body": "Idea", "lang": "en"},
                                  {"apikey": "k"})
            self.assertEqual(code, 401, route)
        self.assertEqual(len([x for x in self.m.lines() if x.get("code") == 401]), 5)

    def test_forget_ends_the_id(self):
        self.m.send(self.h, {"body": "Idea", "lang": "en"})
        self.assertEqual(self.m.post("/functions/v1/suggestions/forget", {}, self.h)[0], 204)
        self.assertEqual(self.m.send(self.h, {"body": "Idea", "lang": "en"})[0], 401)

    def test_reset_clears_suggestions(self):
        self.m.send(self.h, {"body": "Idea", "lang": "en"})
        self.m.post("/__mock/suggest?m=cap")
        self.assertEqual(self.m.post("/__mock/reset")[0], 204)
        self.assertEqual(self.m.lines(), [])
        h = self.m.session()
        self.assertEqual(self.m.send(h, {"body": "Idea", "lang": "en"})[0], 201)  # mode back to ok

    def test_tips_side_unchanged(self):
        self.assertEqual(self.m.post("/functions/v1/pig-tip", {}, {"apikey": "k"})[0], 401)
        self.assertEqual(self.m.post("/functions/v1/nothing", {}, self.h)[0], 404)


class RedControl(unittest.TestCase):
    """A copy without the extra-field check accepts what the real mock refuses."""

    def test_cut_copy_accepts_an_extra_field(self):
        src = open(MOCK, encoding="utf-8").read()
        self.assertIn(CUT, src, "the red control's line isn't in tips_mock.py: update CUT")
        d = tempfile.mkdtemp()
        cut = os.path.join(d, "tips_mock_cut.py")
        with open(cut, "w", encoding="utf-8") as f:
            f.write(src.replace(CUT, "pass  # cut by the red control"))
        body = {"body": "Idea", "lang": "en", "amount": 1200}
        real, copy = Mock(), Mock(cut)
        try:
            self.assertEqual(real.send(real.session(), body)[0], 400)
            self.assertEqual(copy.send(copy.session(), body)[0], 201)
        finally:
            real.stop()
            copy.stop()


if __name__ == "__main__":
    unittest.main(verbosity=2)
