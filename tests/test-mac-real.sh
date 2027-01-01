#!/bin/bash
# Real macOS install and start verification for buddy.
# It runs the published install line with a bare PATH, sets up against a local
# OpenAI-compatible stub, opens the real TUI, runs a real chat completion, checks
# the phone background service, and uninstalls. It does not prove pairing a real
# phone or talking to a real AI provider.
set -eu
export LC_ALL=C

repo=$(cd "$(dirname "$0")/.." && pwd)
python=$(command -v python3 || true)
if [ -z "$python" ]; then
    echo 'python3 is required for the macOS real install test' >&2
    exit 1
fi

work=''
root=''
stub_pid=''
last_log=''
cleanup() {
    status=$?
    trap - EXIT HUP INT TERM
    if [ -n "$stub_pid" ] && kill -0 "$stub_pid" 2>/dev/null; then
        kill "$stub_pid" 2>/dev/null || :
        wait "$stub_pid" 2>/dev/null || :
    fi
    if [ -n "$root" ] && [ -e "$root" ]; then
        pkill -TERM -f "$root/runtime/opencode" 2>/dev/null || :
    fi
    if [ -n "$work" ]; then
        rm -rf "$work"
    fi
    exit "$status"
}
trap cleanup EXIT HUP INT TERM

fail() {
    echo "FAIL: $*" >&2
    if [ -n "$last_log" ] && [ -f "$last_log" ]; then
        echo "--- last lines of $last_log ---" >&2
        tail -n 40 "$last_log" >&2 || :
    fi
    exit 1
}

run_limited() {
    limit=$1
    out=$2
    shift 2
    "$python" - "$limit" "$out" "$@" <<'PY'
import os
import signal
import subprocess
import sys

limit = float(sys.argv[1])
out = sys.argv[2]
args = sys.argv[3:]
with open(out, "wb") as handle:
    process = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=handle,
                               stderr=subprocess.STDOUT, start_new_session=True)
    try:
        code = process.wait(timeout=limit)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
        print("timed out after %ss" % limit, file=sys.stderr)
        sys.exit(124)
if code < 0:
    sys.exit(128 - code)
sys.exit(code)
PY
}

read_service_port() {
    "$python" -c 'import json, sys, urllib.parse
data = json.load(open(sys.argv[1]))
url = data.get("url") or ""
port = urllib.parse.urlsplit(url).port if url else None
print(port or data.get("port") or "")' "$1" 2>/dev/null || true
}

port_is_open() {
    "$python" - "$1" <<'PY'
import socket
import sys

sock = socket.socket()
sock.settimeout(0.5)
try:
    sock.connect(("127.0.0.1", int(sys.argv[1])))
except OSError:
    sys.exit(1)
finally:
    sock.close()
PY
}

wait_open() {
    port=$1
    i=0
    while [ "$i" -lt 150 ]; do
        if port_is_open "$port"; then
            return 0
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

wait_closed() {
    port=$1
    i=0
    while [ "$i" -lt 100 ]; do
        if ! port_is_open "$port"; then
            return 0
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

wait_no_runtime() {
    i=0
    while [ "$i" -lt 100 ]; do
        if ! pgrep -f "$root/runtime/opencode" >/dev/null 2>&1; then
            return 0
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

work=$(mktemp -d "${TMPDIR:-/tmp}/buddy-macreal.XXXXXXXX")
home="$work/home folder with spaces"
root="$home/.local/share/buddy"
link="$home/.local/bin/buddy"
mkdir -p "$home"
clean_home_path="/usr/bin:/bin:/usr/sbin:/sbin"

echo "macOS $(sw_vers -productVersion) on $(uname -m)"
echo '== 1. install the latest release with the documented curl line =='
last_log="$work/install.log"
if ! run_limited 150 "$last_log" \
    /usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C \
    /bin/bash -c 'curl -fsSL https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.sh | /bin/bash'; then
    fail 'the documented curl install line failed'
fi
[ -L "$link" ] || fail 'installer did not create the buddy command symlink'
[ -x "$root/app/buddy.sh" ] || fail 'installed buddy.sh is not executable'
[ -x "$root/runtime/opencode" ] || fail 'installed opencode is not executable'
[ -x "$root/pwsh/pwsh" ] || fail 'installed pwsh is not executable'
[ -f "$root/app/version.txt" ] || fail 'installed app/version.txt is missing'
[ ! -e "$root/.install.lock" ] || fail 'installer left its install lock behind'
[ "$(stat -f '%Lp' "$root")" = 700 ] || fail 'installed buddy root mode is not 700'
[ ! -e "$home/.bashrc" ] || fail 'macOS install modified .bashrc'
runtime_version=$(/usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C \
    "$root/runtime/opencode" --version 2>&1) || fail 'installed opencode --version failed'
printf '%s\n' "$runtime_version" | grep -q 'opencode v' || fail "unexpected opencode version: $runtime_version"
pwsh_check=$(/usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C \
    "$root/pwsh/pwsh" -NoProfile -NonInteractive -Command '[System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::OSX)' 2>&1) \
    || fail 'installed pwsh failed to run'
printf '%s\n' "$pwsh_check" | grep -q 'True' || fail "installed pwsh did not report macOS: $pwsh_check"
echo "buddy $(cat "$root/app/version.txt"), $runtime_version"
echo 'PASS latest release installed with the documented curl line on a bare PATH and a HOME with spaces'

echo '== 2. start the loopback chat provider stub =='
key='buddy_stub_key_fixture_only_7f3a'
printf '%s' "$key" > "$work/key.txt"
port_file="$work/stub.port"
stub_log="$work/stub.log"
"$python" "$repo/tests/fixtures/chat-stub.py" --key "$key" \
    --port-file "$port_file" --log-file "$stub_log" \
    >"$work/stub.out" 2>"$work/stub.err" &
stub_pid=$!
last_log="$work/stub.err"
port=''
i=0
while [ "$i" -lt 300 ]; do
    if [ -s "$port_file" ]; then
        port=$(cat "$port_file")
        break
    fi
    if ! kill -0 "$stub_pid" 2>/dev/null; then
        last_log="$work/stub.err"
        fail 'chat provider stub exited before writing its port'
    fi
    sleep 0.1
    i=$((i + 1))
done
[ -n "$port" ] || fail 'chat provider stub did not write its port'
case $port in
    ''|*[!0-9]*) fail "chat provider stub wrote a bad port: $port" ;;
esac
if ! "$python" - "$port" "$key" >"$work/stub-check.log" 2>&1 <<'PY'
import json
import sys
import urllib.error
import urllib.request

port, key = sys.argv[1], sys.argv[2]

def call(path, supplied):
    request = urllib.request.Request("http://127.0.0.1:%s%s" % (port, path),
                                     headers={"Authorization": "Bearer " + supplied})
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()

status, _ = call("/v1/models", "wrong-key")
assert status == 401, status
status, body = call("/v1/models", key)
assert status == 200, status
assert any(item.get("id") == "stub-model" for item in json.loads(body)["data"])
PY
then
    last_log="$work/stub-check.log"
    fail 'chat provider stub check failed'
fi
: > "$stub_log"
echo 'PASS chat provider stub rejected a wrong key and listed stub-model'

echo '== 3. run non-interactive setup against the stub =='
setup_log="$work/setup.log"
last_log="$setup_log"
stub_base="http://127.0.0.1:$port/v1"
if ! run_limited 100 "$setup_log" \
    /usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C BUDDY_HOME="$root" \
    "$root/pwsh/pwsh" -NoProfile -NonInteractive -File "$root/app/setup.ps1" \
    -NonInteractive -BaseUrl "$stub_base" -Model stub-model -KeyFile "$work/key.txt" -Level ask; then
    fail 'non-interactive setup failed against the stub provider'
fi
config_dir="$root/home/config/opencode"
[ -f "$config_dir/opencode.json" ] || fail 'setup did not save opencode.json'
[ -f "$config_dir/key.txt" ] || fail 'setup did not save the provider key file'
[ "$(cat "$config_dir/key.txt")" = "$key" ] || fail 'saved provider key does not match the key file'
[ "$(stat -f '%Lp' "$config_dir/key.txt")" = 600 ] || fail 'saved provider key mode is not 600'
if grep -qF "$key" "$setup_log" 2>/dev/null; then
    fail 'setup printed the provider key'
fi
if ! "$python" - "$config_dir/opencode.json" "$stub_base" >"$work/config-check.log" 2>&1 <<'PY'
import json
import sys

config = json.load(open(sys.argv[1], encoding="utf-8"))
assert config["model"] == "buddy/chat", config.get("model")
provider = config["providers"]["buddy"]
assert provider["settings"]["baseURL"].rstrip("/") == sys.argv[2].rstrip("/"), provider["settings"]["baseURL"]
assert provider["settings"]["apiKey"] == "{file:key.txt}", provider["settings"]["apiKey"]
assert provider["models"]["chat"]["modelID"] == "stub-model", provider["models"]
PY
then
    last_log="$work/config-check.log"
    fail 'saved opencode.json does not point at the stub model and key file'
fi
if grep -q 'auth=invalid' "$stub_log" 2>/dev/null; then
    last_log="$stub_log"
    fail 'setup sent an invalid key to the stub provider'
fi
grep -q 'GET /v1/models 200 auth=valid' "$stub_log" || fail 'setup did not list models on the stub provider'
grep -q 'POST /v1/chat/completions 200 auth=valid' "$stub_log" || fail 'setup did not test a completion on the stub provider'
echo 'PASS setup saved a private key and working stub provider without printing the key'

echo '== 4. open the installed buddy TUI in a real pseudo-terminal =='
tui_log="$work/tui.log"
last_log="$tui_log"
if ! "$python" - "$link" "$home" "$work" >"$tui_log" 2>&1 <<'PY'
import errno
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time

link, home, work = sys.argv[1:4]
env = {
    "HOME": home,
    "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
    "TMPDIR": work,
    "PWD": work,
    "LANG": "C",
    "TERM": "xterm-256color",
}
pid, fd = pty.fork()
if pid == 0:
    try:
        os.chdir(work)
        os.execve("/bin/bash", ["/bin/bash", link], env)
    except BaseException as error:
        try:
            os.write(2, ("exec failed: %r\n" % (error,)).encode())
        except OSError:
            pass
        os._exit(127)

state = {"reaped": False, "status": None}

def poll_exit():
    if state["reaped"]:
        return state["status"]
    try:
        got, status = os.waitpid(pid, os.WNOHANG)
    except ChildProcessError:
        state["reaped"] = True
        state["status"] = 0
        return 0
    if got:
        state["reaped"] = True
        state["status"] = status
        return status
    return None

def clean_output(data):
    text = bytes(data).decode("utf-8", "replace")
    text = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", text)
    text = re.sub(r"\x1b\][^\x07]*(?:\x07|\x1b\\)", "", text)
    text = re.sub(r"\x1b[()][A-Za-z0-9]", "", text)
    return "".join(ch for ch in text if ch.isprintable() or ch in "\n\t").strip()

try:
    try:
        import fcntl
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 120, 0, 0))
    except Exception:
        pass
    data = bytearray()

    def give_up(why):
        print(why, file=sys.stderr)
        print(clean_output(data)[-4000:], file=sys.stderr)
        raise SystemExit(1)

    def read_until(wanted, seconds, start=0):
        """Read the screen until wanted shows after start. wanted=None: read for the whole time. buddy must stay open."""
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            readable, _, _ = select.select([fd], [], [], 0.2)
            if readable:
                try:
                    data.extend(os.read(fd, 65536))
                except OSError as error:
                    if error.errno != errno.EIO:
                        raise
            if poll_exit() is not None:
                give_up("buddy closed by itself while waiting for %r" % (wanted,))
            if wanted and wanted in clean_output(data[start:]):
                return True
        return wanted is None

    # "Build" is the agent's name in the chat box of the real chat screen; no launch message or error prints it.
    if not read_until("Build", 60):
        give_up("the chat screen did not appear")
    read_until(None, 3)
    os.write(fd, b"hello from the mac test")
    if not read_until("hello from the mac test", 15):
        give_up("the typed message did not show in the chat box")
    sent = len(data)
    os.write(fd, b"\r")
    if not read_until("STUB_REPLY_BRASS_OWL_7C1E", 60, sent):
        give_up("the answer did not show on the chat screen")
    read_until(None, 1)
    print("On the screen: " + " ".join(clean_output(data).split())[-900:])
    for _ in range(2):
        try:
            os.write(fd, b"\x03")
        except OSError:
            break
        time.sleep(0.3)
    close_deadline = time.monotonic() + 10
    while time.monotonic() < close_deadline and poll_exit() is None:
        readable, _, _ = select.select([fd], [], [], 0.1)
        if readable:
            try:
                os.read(fd, 65536)
            except OSError:
                pass
    if poll_exit() is None:
        print("TUI did not close after two Ctrl+C presses", file=sys.stderr)
        print(clean_output(data)[-4000:], file=sys.stderr)
        raise SystemExit(1)
finally:
    if not state["reaped"]:
        try:
            os.killpg(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        end = time.monotonic() + 3
        while time.monotonic() < end and poll_exit() is None:
            time.sleep(0.05)
    if not state["reaped"]:
        try:
            os.killpg(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        end = time.monotonic() + 3
        while time.monotonic() < end and poll_exit() is None:
            time.sleep(0.05)
    try:
        os.close(fd)
    except OSError:
        pass
PY
then
    fail 'installed buddy did not open and close a real TUI chat screen'
fi
tail -n 30 "$tui_log"
echo 'PASS buddy started from its own command, drew the chat screen, answered a typed message on it, and closed with Ctrl+C'

echo '== 5. complete a real chat turn through the installed runtime and config =='
model_log="$work/model.log"
last_log="$model_log"
checkpoint=$(wc -l < "$stub_log" | tr -d ' ')
cd "$root/work" || fail 'installed work folder is missing'
if ! run_limited 60 "$model_log" \
    /usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" PWD="$root/work" LANG=C \
    OPENCODE_CONFIG="$root/app/search.json" \
    XDG_CONFIG_HOME="$root/home/config" XDG_DATA_HOME="$root/home/data" \
    XDG_CACHE_HOME="$root/home/cache" XDG_STATE_HOME="$root/home/state" \
    OPENCODE_CONFIG_PROJECT_DISABLE=1 OPENCODE_DISABLE_CLAUDE_CODE=1 \
    OPENCODE_DISABLE_AUTOUPDATE=1 OPENCODE_DISABLE_FREE_MODELS=1 OPENCODE_DISABLE_MODELS_FETCH=1 \
    "$root/runtime/opencode" run --standalone --format json --auto 'Reply with the exact fixture phrase.'; then
    cd "$work" || :
    fail 'installed opencode could not complete a chat through the stub provider'
fi
cd "$work" || fail 'could not return to the test work folder'
grep -q 'STUB_REPLY_BRASS_OWL_7C1E' "$model_log" || fail 'chat reply from the stub did not reach opencode'
new_stub=$(tail -n +$((checkpoint + 1)) "$stub_log")
printf '%s\n' "$new_stub" | grep -q '^POST /v1/chat/completions 200 auth=valid' \
    || fail 'opencode did not send a valid chat completion request to the stub'
if printf '%s\n' "$new_stub" | grep -q 'auth=invalid'; then
    last_log="$stub_log"
    fail 'opencode sent an invalid key to the stub provider'
fi
echo 'PASS installed opencode completed a chat turn and showed the stub reply'

echo '== 6. start, check and stop the phone background service =='
phone_start_log="$work/phone-start.log"
last_log="$phone_start_log"
if ! run_limited 60 "$phone_start_log" \
    /usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C \
    /bin/bash "$link" --phone start; then
    fail 'buddy --phone start failed'
fi
service_port=''
i=0
while [ "$i" -lt 150 ]; do
    for service_file in \
        "$root/home/state/opencode/service.json" \
        "$root/home/config/opencode/service.json"; do
        if [ -s "$service_file" ]; then
            service_port=$(read_service_port "$service_file")
            if [ -n "$service_port" ]; then
                break
            fi
        fi
    done
    if [ -n "$service_port" ]; then
        break
    fi
    sleep 0.2
    i=$((i + 1))
done
[ -n "$service_port" ] || fail 'phone service did not write its port'
wait_open "$service_port" || fail "phone service port $service_port did not start listening"
doctor_log="$work/doctor.log"
last_log="$doctor_log"
if ! run_limited 60 "$doctor_log" \
    /usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C \
    /bin/bash "$link" --doctor; then
    fail 'buddy --doctor reported a failure after setup'
fi
grep -q '^OK   buddy runtime is installed' "$doctor_log" || fail 'doctor did not confirm the runtime'
grep -q '^OK   buddy setup is saved' "$doctor_log" || fail 'doctor did not confirm saved setup'
grep -q '^OK   AI provider key is saved' "$doctor_log" || fail 'doctor did not confirm the saved key'
grep -q '^OK   AI service is reachable and the key works' "$doctor_log" \
    || fail 'doctor did not confirm the stub provider and key'
if grep -q '^FAIL ' "$doctor_log"; then
    fail 'doctor printed a failure'
fi
phone_off_log="$work/phone-off.log"
last_log="$phone_off_log"
if ! run_limited 60 "$phone_off_log" \
    /usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C \
    /bin/bash "$link" --phone off; then
    fail 'buddy --phone off failed'
fi
grep -q 'Phone access is off\.' "$phone_off_log" || fail 'buddy --phone off did not confirm it was off'
wait_closed "$service_port" || fail "phone service port $service_port stayed open after --phone off"
wait_no_runtime || fail 'opencode runtime process stayed running after --phone off'
[ ! -e "$root/home/phone.json" ] || fail '--phone off left phone.json behind'
[ ! -e "$root/home/state/opencode/service.json" ] || fail '--phone off left the state service.json behind'
[ ! -e "$root/home/config/opencode/service.json" ] || fail '--phone off left the config service.json behind'
echo 'PASS phone background service started, answered doctor, and stopped completely'

while IFS= read -r line; do
    case $line in
        "GET /v1/models 200 auth=valid"|"POST /v1/chat/completions 200 auth=valid") ;;
        *)
            last_log="$stub_log"
            fail "unexpected provider stub request: $line"
            ;;
    esac
done < "$stub_log"

echo '== 7. uninstall from the installed command =='
uninstall_log="$work/uninstall.log"
last_log="$uninstall_log"
if ! run_limited 60 "$uninstall_log" \
    /usr/bin/env -i HOME="$home" PATH="$clean_home_path" TMPDIR="$work" LANG=C \
    /bin/bash -c 'printf "y\n" | /bin/bash "$1" --uninstall' _ "$link"; then
    fail 'buddy --uninstall failed'
fi
grep -q 'buddy is removed\.' "$uninstall_log" || fail 'uninstall did not confirm removal'
[ ! -e "$link" ] || fail 'uninstall left the buddy command symlink'
[ ! -e "$root" ] || fail 'uninstall left the buddy install folder'
[ ! -e "$home/Library/LaunchAgents/com.buddy.background.plist" ] || fail 'uninstall left the startup LaunchAgent'
[ ! -e "$home/.bashrc" ] || fail 'uninstall changed .bashrc on macOS'
echo 'PASS uninstall removed the installed command and install folder'
echo 'All real macOS install/start checks passed.'
