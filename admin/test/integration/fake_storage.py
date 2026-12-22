"""A minimal stand-in for Supabase Storage, for integration tests ONLY.

It implements just what the FastAPI backend calls (signed upload URL, list,
sign download, delete) plus the browser's `PUT <signed upload url>`. The PUT
requires the one-time token and a multipart `file` field, so the admin panel's
upload contract is genuinely exercised. Test hook: GET /_objects.
"""

import json
import re
import secrets
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, unquote, urlparse

PREFIX = "/storage/v1"


def parse_multipart(content_type: str, body: bytes) -> dict[str, bytes]:
    match = re.search(r'boundary=(?:"([^"]+)"|([^;]+))', content_type)
    if not match:
        return {}
    boundary = (match.group(1) or match.group(2)).encode()
    parts: dict[str, bytes] = {}
    for chunk in body.split(b"--" + boundary):
        head, sep, data = chunk.partition(b"\r\n\r\n")
        name = re.search(rb'name="([^"]*)"', head)
        if sep and name:
            parts[name.group(1).decode()] = data[:-2] if data.endswith(b"\r\n") else data
    return parts


class FakeStorage:
    def __init__(self, port: int):
        self.port = port
        self.objects: dict[tuple[str, str], bytes] = {}
        self.tokens: dict[str, tuple[str, str]] = {}
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def _send(self, status, body=None):
                data = b"" if body is None else json.dumps(body).encode()
                self.send_response(status)
                self.send_header("Access-Control-Allow-Origin", "*")
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def _raw(self):
                return self.rfile.read(int(self.headers.get("Content-Length") or 0))

            def do_OPTIONS(self):
                self.send_response(204)
                self.send_header("Access-Control-Allow-Origin", "*")
                self.send_header("Access-Control-Allow-Methods", "PUT, POST, GET, DELETE, OPTIONS")
                self.send_header("Access-Control-Allow-Headers", "*")
                self.end_headers()

            def do_GET(self):
                u = urlparse(self.path)
                direct = re.fullmatch(rf"{PREFIX}/object/([^/]+)/(.+)", unquote(u.path))
                if direct and direct.group(1) not in ("sign", "upload", "list"):
                    # Server-side read (the backend re-reading a stored model, as with the real service-role key).
                    blob = outer.objects.get((direct.group(1), direct.group(2)))
                    if blob is None:
                        return self._send(404, {"error": "not found"})
                    self.send_response(200)
                    self.send_header("Content-Type", "application/octet-stream")
                    self.send_header("Content-Length", str(len(blob)))
                    self.end_headers()
                    self.wfile.write(blob)
                    return
                if u.path == "/_objects":
                    return self._send(200, [{"bucket": b, "path": p, "size": len(d)} for (b, p), d in outer.objects.items()])
                self._send(404, {"error": "not found"})

            def do_POST(self):
                u = urlparse(self.path)
                path = unquote(u.path)
                raw = self._raw()
                direct = re.fullmatch(rf"{PREFIX}/object/([^/]+)/(.+)", path)
                if direct and direct.group(1) not in ("sign", "upload", "list") and not self.headers.get("Content-Type", "").startswith("application/json"):
                    # Server-side upload of a generated file (raw body), like the real service-role upload.
                    if self.headers.get("x-upsert") != "true" and (direct.group(1), direct.group(2)) in outer.objects:
                        return self._send(409, {"error": "exists"})
                    outer.objects[(direct.group(1), direct.group(2))] = raw
                    return self._send(200, {"Key": f"{direct.group(1)}/{direct.group(2)}"})
                body = json.loads(raw or b"{}")
                m = re.fullmatch(rf"{PREFIX}/object/upload/sign/([^/]+)/(.+)", path)
                if m:
                    bucket, obj = m.groups()
                    token = secrets.token_hex(8)
                    outer.tokens[token] = (bucket, obj)
                    return self._send(200, {"url": f"/object/upload/sign/{bucket}/{quote(obj)}?token={token}"})
                m = re.fullmatch(rf"{PREFIX}/object/list/([^/]+)", path)
                if m:
                    bucket = m.group(1)
                    prefix = body.get("prefix", "")
                    items = [{"name": p.rpartition("/")[2]} for (b, p) in outer.objects if b == bucket and p.rpartition("/")[0] == prefix and body.get("search", "") in p]
                    return self._send(200, items)
                m = re.fullmatch(rf"{PREFIX}/object/sign/([^/]+)/(.+)", path)
                if m:
                    return self._send(200, {"signedURL": f"/object/sign/{m.group(1)}/{quote(m.group(2))}?token=x"})
                m = re.fullmatch(rf"{PREFIX}/object/sign/([^/]+)", path)
                if m:
                    bucket = m.group(1)
                    return self._send(200, [{"path": p, "signedURL": f"/object/sign/{bucket}/{quote(p)}?token=x", "error": None} for p in body.get("paths", [])])
                self._send(404, {"error": "not found"})

            def do_PUT(self):
                u = urlparse(self.path)
                path = unquote(u.path)
                m = re.fullmatch(rf"{PREFIX}/object/upload/sign/([^/]+)/(.+)", path)
                token = (parse_qs(u.query).get("token") or [""])[0]
                raw = self._raw()
                if not m or outer.tokens.get(token) != m.groups():
                    return self._send(403, {"error": "invalid token"})
                parts = parse_multipart(self.headers.get("Content-Type", ""), raw)
                if "file" not in parts:
                    return self._send(400, {"error": "missing multipart field 'file'"})
                outer.objects[m.groups()] = parts["file"]
                del outer.tokens[token]  # one-time
                self._send(200, {"Key": f"{m.group(1)}/{m.group(2)}"})

            def do_DELETE(self):
                m = re.fullmatch(rf"{PREFIX}/object/([^/]+)", unquote(urlparse(self.path).path))
                if not m:
                    return self._send(404, {"error": "not found"})
                for p in json.loads(self._raw() or b"{}").get("prefixes", []):
                    outer.objects.pop((m.group(1), p), None)
                self._send(200, [])

        self.server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
