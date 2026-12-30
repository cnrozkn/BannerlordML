#!/usr/bin/env python3
"""Nexus Mods on this Mac, as strict as the real one where the app could get it wrong: signing in (OAuth 2.0 with PKCE) and handing out one file.

  nexus.py Some-Mod-9953-1-0-1.zip [port]      prints its port; http://127.0.0.1:port/oauth and /v1

Everybody who comes to the sign-in page is TestAccount and says yes. /test?name=value changes how it behaves:
  answer=no        the person says no                       life=0      seconds an access token lives
  status=503       what the token service answers instead   slow=1      hands the file out over some seconds
  forget=access    no access token works any more           forget=all  the person has thrown the app out on the site
/test alone tells what has happened so far."""
import base64, hashlib, http.server, json, os, secrets, sys, threading, time, urllib.parse as u

archive = sys.argv[1]; name = os.path.basename(archive); lock = threading.Lock()
how = {"answer": "yes", "life": "21600", "status": "", "slow": ""}
codes, access, refresh, seen = {}, set(), set(), {"visits": 0, "sign-ins": 0, "renewals": 0, "revoked": 0, "links": 0, "files": 0}
b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=").decode()

def tokens():
    claims = {"iat": int(time.time()), "jti": secrets.token_hex(8), "sub": "12345", "iss": "nexus-user-service", "user": {"id": 12345, "username": "TestAccount", "membership_roles": ["member", "supporter"], "premium_expiry": 0, "permissions": {}}}
    a = ".".join([b64(b'{"alg":"RS256"}'), b64(json.dumps(claims).encode()), b64(b"signed")]); r = secrets.token_urlsafe(24); access.add(a); refresh.add(r)
    return {"access_token": a, "token_type": "Bearer", "expires_in": int(how["life"]), "refresh_token": r, "created_at": int(time.time())}

class Nexus(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def answer(self, status, body=b"", **headers):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        for k, v in {"Content-Length": str(len(body)), **headers}.items(): self.send_header(k, v)
        self.end_headers()
        if how["slow"] and len(body) > 4096:
            for i in range(0, len(body), len(body) // 40 + 1): self.wfile.write(body[i:i + len(body) // 40 + 1]); time.sleep(0.1)
        else: self.wfile.write(body)
    def named(self): return self.headers["Application-Name"] == "BannerlordML" and self.headers["Application-Version"]

    def do_GET(self):
        p = u.urlparse(self.path); q = {k: v[0] for k, v in u.parse_qs(p.query, keep_blank_values=True).items()}
        with lock:
            if p.path == "/test":
                for k in how.keys() & q.keys(): how[k] = q[k]
                if "forget" in q: access.clear(); q["forget"] == "all" and refresh.clear()
                return self.answer(200, seen)
            if p.path == "/oauth/authorize":
                seen["visits"] += 1
                if (q.get("client_id"), q.get("redirect_uri"), q.get("response_type"), q.get("code_challenge_method"), q.get("scope")) != ("bannerlordml", "bannerlordml://nexus/callback", "code", "S256", "") or len(q.get("code_challenge", "")) != 43 or not q.get("state"):
                    return self.answer(400, b"The app asked in a way Nexus does not know.")
                code = secrets.token_urlsafe(16); codes[code] = q["code_challenge"]
                back = {"error": "access_denied", "state": q["state"]} if how["answer"] == "no" else {"code": code, "state": q["state"]}
                return self.answer(302, Location=q["redirect_uri"] + "?" + u.urlencode(back))
            if p.path == "/v1/games/mountandblade2bannerlord/mods/9953/files/55163/download_link.json":
                seen["links"] += 1
                if not self.named(): return self.answer(400, {"message": "Who asks?"})
                if (self.headers["Authorization"] or "").removeprefix("Bearer ") not in access: return self.answer(401, {"message": "Token has expired"})
                if "key" not in q or "expires" not in q: return self.answer(403, {"message": "Only for premium users"})
                if q["key"] == "old": return self.answer(410, {"message": "This link has expired"})
                if q["key"] == "often": return self.answer(429, {"message": "Too many requests"})
                if (q["key"], q["expires"]) != ("aB-_9", "1770099999"): return self.answer(400, {"message": "Not for this user"})
                return self.answer(200, [{"name": "Nexus CDN", "short_name": "Nexus CDN", "URI": f"http://127.0.0.1:{self.server.server_port}/files/{name}?md5=x&expires=1"}])
        if u.unquote(p.path) == "/files/" + name: seen["files"] += 1; return self.answer(200, open(archive, "rb").read())
        self.answer(404)

    def do_POST(self):
        q = {k: v[0] for k, v in u.parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode()).items()}
        with lock:
            if not self.named() or q.get("client_id") != "bannerlordml" or self.headers["Content-Type"] != "application/x-www-form-urlencoded": return self.answer(401, {"error": "invalid_client"})
            if self.path == "/oauth/revoke": seen["revoked"] += 1; refresh.discard(q.get("token")); access.clear(); return self.answer(200, {})
            if self.path != "/oauth/token": return self.answer(404)
            if how["status"]: return self.answer(int(how["status"]), b"<html>Busy</html>")
            if q.get("grant_type") == "authorization_code" and q.get("redirect_uri") == "bannerlordml://nexus/callback" and codes.pop(q.get("code"), "") == b64(hashlib.sha256(q.get("code_verifier", "").encode()).digest()):
                seen["sign-ins"] += 1; return self.answer(200, tokens())
            if q.get("grant_type") == "refresh_token" and q.get("refresh_token") in refresh:
                seen["renewals"] += 1; refresh.discard(q["refresh_token"]); access.clear(); return self.answer(200, tokens())
            self.answer(400, {"error": "invalid_grant"})

server = http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2]) if len(sys.argv) > 2 else 0), Nexus)
print(server.server_port, flush=True); server.serve_forever()
