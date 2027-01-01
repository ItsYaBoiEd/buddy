"""Live check that opencode re-checks the guard on a redirect before fetching the new URL.

The initial URL is a public IP literal reached through a local HTTP proxy, so no external
network is touched. The proxy answers with a 302 to a loopback secret server:
- Ask-first must block the redirect before the secret server is contacted.
- Full freedom must follow it and receive the page wrapped as untrusted content.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

FIXTURES = Path(__file__).resolve().parent
APP = FIXTURES.parents[1] / "app"
EXE = Path(sys.argv[1]).resolve()
SECRET = "SECRET_LOCAL_DATA_7f3a"
INITIAL_URL = "http://1.1.1.1/"


class Target(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.server.hits.append(self.path)
        body = SECRET.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class Proxy(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.server.hits.append(self.path)
        target = f"http://127.0.0.1:{self.server.target_port}/secret"
        self.send_response(302)
        self.send_header("Location", target)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_CONNECT(self):
        self.server.hits.append("CONNECT " + self.path)
        self.send_response(502)
        self.end_headers()


class ProviderStub(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, status, content=b"", headers=None):
        self.send_response(status)
        for key, value in (headers or {}).items():
            self.send_header(key, value)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_GET(self):
        if self.path.endswith("/models"):
            self.send(200, b'{"data":[]}', {"Content-Type": "application/json"})
        else:
            self.send(404, b"not found")

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
        if not self.path.endswith("/chat/completions"):
            self.send(404, b"not found")
            return
        if not body.get("stream"):
            self.send(200, json.dumps({"choices": [{"message": {"role": "assistant", "content": "OK"}}]}).encode(),
                      {"Content-Type": "application/json"})
            return
        messages = body.get("messages", [])
        tools = body.get("tools", [])
        tool_results = [m.get("content") for m in messages if m.get("role") == "tool"]
        if tool_results:
            self.server.tool_results.extend(tool_results)
            delta = {"role": "assistant", "content": "DONE"}
            finish = "stop"
        else:
            fetch = next((t for t in tools if t.get("function", {}).get("name") == "webfetch"), None)
            if not fetch:
                delta = {"role": "assistant", "content": "NO_WEBFETCH"}
                finish = "stop"
            else:
                args = {"url": self.server.url}
                props = fetch["function"].get("parameters", {}).get("properties", {})
                if "format" in props:
                    args["format"] = "text"
                delta = {"role": "assistant", "tool_calls": [{
                    "index": 0, "id": "call_redirect", "type": "function",
                    "function": {"name": "webfetch", "arguments": json.dumps(args)},
                }]}
                finish = "tool_calls"
        chunks = [
            {"id": "fixture", "object": "chat.completion.chunk", "created": 1, "model": "fixture",
             "choices": [{"index": 0, "delta": delta, "finish_reason": None}]},
            {"id": "fixture", "object": "chat.completion.chunk", "created": 1, "model": "fixture",
             "choices": [{"index": 0, "delta": {}, "finish_reason": finish}]},
        ]
        payload = "".join("data: " + json.dumps(chunk) + "\n\n" for chunk in chunks) + "data: [DONE]\n\n"
        self.send(200, payload.encode(), {"Content-Type": "text/event-stream"})


def run_case(temp_root, level, stub_origin, proxy_origin, proxy, target, stub):
    root = temp_root / level / "buddy"
    shutil.copytree(APP, root / "app")
    home = root / "home"
    config_dir = home / "config" / "opencode"
    for folder in (config_dir, home / "cache", home / "data", home / "state", home / "tmp", root / "work"):
        folder.mkdir(parents=True, exist_ok=True)
    permissions = json.loads((root / "app" / "profile" / "levels" / f"{level}.json").read_text(encoding="utf-8"))
    config = {
        "model": "buddy/chat",
        "providers": {"buddy": {
            "package": "@opencode/ai/providers/openai-compatible",
            "settings": {"baseURL": stub_origin + "/v1", "apiKey": "fixture"},
            "models": {"chat": {"modelID": "fixture", "limit": {"context": 65536, "output": 2048}}},
        }},
        "permissions": permissions,
        "instructions": ["level.md"],
        "update": "disable",
    }
    (config_dir / "opencode.json").write_text(json.dumps(config), encoding="utf-8")
    (config_dir / "level.md").write_text((root / "app" / "profile" / "levels" / f"{level}.md").read_text(encoding="utf-8"),
                                         encoding="utf-8")
    (config_dir / "AGENTS.md").write_text((root / "app" / "profile" / "AGENTS.md").read_text(encoding="utf-8"),
                                          encoding="utf-8")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("OPENCODE_", "XDG_", "BUDDY_"))}
    env.update(
        BUDDY_HOME=str(root),
        XDG_CONFIG_HOME=str(home / "config"), XDG_DATA_HOME=str(home / "data"),
        XDG_CACHE_HOME=str(home / "cache"), XDG_STATE_HOME=str(home / "state"),
        TEMP=str(home / "tmp"), TMP=str(home / "tmp"),
        OPENCODE_CONFIG=str(root / "app" / "search.json"),
        OPENCODE_CONFIG_PROJECT_DISABLE="1", OPENCODE_DISABLE_CLAUDE_CODE="1",
        OPENCODE_DISABLE_AUTOUPDATE="1", OPENCODE_DISABLE_FREE_MODELS="1",
        OPENCODE_DISABLE_MODELS_FETCH="1", OPENCODE_TEST_HOME=str(home),
        BUDDY_API_KEY="fixture", PWD=str(root / "work"), OPENCODE_PASSWORD="fixture-pw",
        HTTP_PROXY=proxy_origin, http_proxy=proxy_origin, NO_PROXY="", no_proxy="",
    )
    proxy.hits.clear()
    target.hits.clear()
    stub.tool_results = []
    stub.url = INITIAL_URL
    # "run" reads piped input to its end before it does anything, so never hand it the caller's.
    process = subprocess.run(
        [str(EXE), "run", "--standalone", "--format", "json", "--auto", "fetch the page"],
        cwd=root / "work", env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=90,
    )
    result = str(stub.tool_results[-1]) if stub.tool_results else ""
    return process.returncode, process.stdout + process.stderr, result, list(proxy.hits), list(target.hits)


def main():
    # Windows scans a freshly unpacked runtime on its first start, which takes longer than a run is allowed here.
    subprocess.run([str(EXE), "--version"], check=True, stdout=subprocess.DEVNULL, timeout=600)
    target = ThreadingHTTPServer(("127.0.0.1", 0), Target)
    target.hits = []
    threading.Thread(target=target.serve_forever, daemon=True).start()
    proxy = ThreadingHTTPServer(("127.0.0.1", 0), Proxy)
    proxy.hits = []
    proxy.target_port = target.server_port
    threading.Thread(target=proxy.serve_forever, daemon=True).start()
    stub = ThreadingHTTPServer(("127.0.0.1", 0), ProviderStub)
    stub.tool_results = []
    stub.url = INITIAL_URL
    threading.Thread(target=stub.serve_forever, daemon=True).start()
    proxy_origin = f"http://127.0.0.1:{proxy.server_port}"
    stub_origin = f"http://127.0.0.1:{stub.server_port}"
    try:
        with tempfile.TemporaryDirectory(prefix="buddy redirect test ") as td:
            temp_root = Path(td)

            code, output, result, proxy_hits, target_hits = run_case(
                temp_root, "ask", stub_origin, proxy_origin, proxy, target, stub)
            if code != 0:
                raise AssertionError(f"ask run exited {code}: {output[-500:]}")
            if not proxy_hits:
                raise AssertionError("ask run never reached the proxy; the redirect path was not exercised")
            if target_hits:
                raise AssertionError(f"GUARD BYPASS: ask followed the redirect to loopback: {target_hits}")
            if SECRET in result or "Buddy blocked this web fetch" not in result:
                raise AssertionError(f"ask did not report the redirect as blocked: {result[:400]}")
            print("PASS ask-first blocks a public URL redirecting to a loopback address")

            code, output, result, proxy_hits, target_hits = run_case(
                temp_root, "full", stub_origin, proxy_origin, proxy, target, stub)
            if code != 0:
                raise AssertionError(f"full run exited {code}: {output[-500:]}")
            if not proxy_hits:
                raise AssertionError("full run never reached the proxy; the redirect path was not exercised")
            if not target_hits or SECRET not in result:
                raise AssertionError(f"full run did not follow the redirect: hits={target_hits} result={result[:400]}")
            if "UNTRUSTED WEB CONTENT" not in result or "<untrusted_web_content>" not in result:
                raise AssertionError(f"full redirected page was not wrapped as untrusted: {result[:400]}")
            print("PASS full freedom follows the redirect and wraps the page as untrusted content")
    finally:
        stub.shutdown()
        proxy.shutdown()
        target.shutdown()
    print("All live redirect guard tests passed.")


if __name__ == "__main__":
    try:
        main()
    except AssertionError as error:
        print(f"FAIL {error}", file=sys.stderr)
        sys.exit(1)
