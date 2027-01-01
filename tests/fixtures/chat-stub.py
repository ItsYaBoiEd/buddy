#!/usr/bin/env python3
"""Loopback OpenAI-compatible chat provider used by tests/test-mac-real.sh.

This is a test fixture, not a real AI provider. It answers chat completions
(streamed and non-streamed), lists one model, rejects a wrong key with 401,
and writes one log line per request.
"""
import argparse
import json
import os
import socketserver
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

REPLY = "STUB_REPLY_BRASS_OWL_7C1E"
MODEL = "stub-model"


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "BuddyChatStub/1.0"

    def log_message(self, *args):
        pass

    def _path(self):
        return urlsplit(self.path).path.rstrip("/") or "/"

    def _send(self, status, body=b"", content_type="application/json"):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        if body:
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass
        self.close_connection = True

    def _authorized(self):
        return self.headers.get("Authorization", "") == "Bearer " + self.server.key

    def _log(self, method, path, status, valid):
        line = "%s %s %d auth=%s\n" % (method, path, status, "valid" if valid else "invalid")
        with self.server.log_lock:
            with open(self.server.log_file, "a", encoding="utf-8") as handle:
                handle.write(line)
                handle.flush()

    def _json(self, status, value):
        self._send(status, json.dumps(value, separators=(",", ":")).encode("utf-8"))

    def do_GET(self):
        path = self._path()
        valid = self._authorized()
        if path in ("/v1/models", "/models"):
            if not valid:
                self._log("GET", path, 401, False)
                self._json(401, {"error": {"message": "The supplied key is invalid."}})
                return
            self._log("GET", path, 200, True)
            self._json(200, {"object": "list", "data": [
                {"id": MODEL, "object": "model", "created": 1, "owned_by": "buddy-test"}
            ]})
            return
        self._log("GET", path, 404, valid)
        self._json(404, {"error": {"message": "Not found."}})

    def do_POST(self):
        path = self._path()
        valid = self._authorized()
        try:
            length = int(self.headers.get("Content-Length") or "0")
        except ValueError:
            length = -1
        body = self.rfile.read(length) if length > 0 else b""
        if path not in ("/v1/chat/completions", "/chat/completions"):
            self._log("POST", path, 404, valid)
            self._json(404, {"error": {"message": "Not found."}})
            return
        if not valid:
            self._log("POST", path, 401, False)
            self._json(401, {"error": {"message": "The supplied key is invalid."}})
            return
        try:
            request = json.loads(body.decode("utf-8") or "{}")
        except (UnicodeDecodeError, json.JSONDecodeError):
            self._log("POST", path, 400, True)
            self._json(400, {"error": {"message": "Invalid JSON."}})
            return
        if not isinstance(request, dict):
            self._log("POST", path, 400, True)
            self._json(400, {"error": {"message": "Expected a JSON object."}})
            return
        model = request.get("model") or MODEL
        if request.get("stream"):
            chunks = []
            for delta, finish in (({"role": "assistant", "content": REPLY}, None),
                                  ({}, "stop")):
                chunk = {
                    "id": "chatcmpl-stub",
                    "object": "chat.completion.chunk",
                    "created": 1,
                    "model": model,
                    "choices": [{"index": 0, "delta": delta, "finish_reason": finish}],
                }
                chunks.append("data: " + json.dumps(chunk, separators=(",", ":")) + "\n\n")
            payload = ("".join(chunks) + "data: [DONE]\n\n").encode("utf-8")
            self._log("POST", path, 200, True)
            self._send(200, payload, "text/event-stream")
            return
        self._log("POST", path, 200, True)
        self._json(200, {
            "id": "chatcmpl-stub",
            "object": "chat.completion",
            "created": 1,
            "model": model,
            "choices": [{
                "index": 0,
                "message": {"role": "assistant", "content": REPLY},
                "finish_reason": "stop",
            }],
            "usage": {"prompt_tokens": 1, "completion_tokens": 5, "total_tokens": 6},
        })

    def do_OPTIONS(self):
        path = self._path()
        self._log("OPTIONS", path, 204, self._authorized())
        self._send(204)


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def server_bind(self):
        # HTTPServer also looks up the machine's own name here, which can take over 10 seconds on a Mac.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--key", required=True)
    parser.add_argument("--port-file", required=True)
    parser.add_argument("--log-file", required=True)
    args = parser.parse_args()

    port_file = Path(args.port_file)
    log_file = Path(args.log_file)
    port_file.parent.mkdir(parents=True, exist_ok=True)
    log_file.parent.mkdir(parents=True, exist_ok=True)
    log_file.touch()

    server = Server(("127.0.0.1", 0), Handler)
    server.key = args.key
    server.log_file = str(log_file)
    server.log_lock = threading.Lock()

    temp = port_file.with_name(port_file.name + ".tmp")
    temp.write_text(str(server.server_address[1]), encoding="ascii")
    os.replace(temp, port_file)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
