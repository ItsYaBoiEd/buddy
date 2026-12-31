#!/bin/sh
# macOS installer checks: run with /bin/bash (3.2 on macOS) and a bare system PATH.
set -eu

repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/buddy-mac-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

if ! /bin/bash -n "$repo/app/buddy.sh" || ! /bin/bash -n "$repo/install.template.sh"; then
    echo 'bash 3.2 syntax check failed' >&2
    exit 1
fi
if grep -n -E ',,|\^\^|mapfile|readarray|realpath -m|mv -[A-Za-z]*T|flock' "$repo/app/buddy.sh" "$repo/install.template.sh"; then
    echo 'found a bash-4 or GNU-only construct in the Unix scripts' >&2
    exit 1
fi
echo 'PASS bash 3.2 syntax and GNU-only construct scan'

assets="$work/assets"
mkdir -p "$assets" "$work/payload/app" "$work/pwsh" "$work/runtime"
cp "$repo/app/buddy.sh" "$work/payload/app/buddy.sh"
chmod +x "$work/payload/app/buddy.sh"

cat > "$work/pwsh/pwsh" <<'FAKE_PWSH'
#!/bin/sh
if [ -n "${BUDDY_ARCHIVE:-}" ] && [ -n "${BUDDY_DEST:-}" ]; then
    mkdir -p "$BUDDY_DEST"
    /usr/bin/unzip -q "$BUDDY_ARCHIVE" -d "$BUDDY_DEST" || exit 1
fi
if [ -n "${BUDDY_TEST_PWSH_LOG:-}" ]; then
    printf '%s\n' "$*" >> "$BUDDY_TEST_PWSH_LOG"
fi
exit 0
FAKE_PWSH
chmod +x "$work/pwsh/pwsh"

cat > "$work/runtime/opencode" <<'FAKE_OPENCODE'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then echo 'opencode fixture'; fi
exit 0
FAKE_OPENCODE
chmod +x "$work/runtime/opencode"

(cd "$work/payload" && /usr/bin/zip -qr "$assets/buddy-1.0.0.zip" app)
(cd "$work/runtime" && /usr/bin/zip -qr "$assets/opencode-darwin-arm64.zip" opencode && cp "$assets/opencode-darwin-arm64.zip" "$assets/opencode-darwin-x64-baseline.zip")
(cd "$work/pwsh" && tar -czf "$assets/powershell-7.7.0-osx-arm64.tar.gz" pwsh && cp "$assets/powershell-7.7.0-osx-arm64.tar.gz" "$assets/powershell-7.7.0-osx-x64.tar.gz")

hash_of() { shasum -a 256 "$1" | awk '{print $1}'; }
buddy_hash=$(hash_of "$assets/buddy-1.0.0.zip")
runtime_hash=$(hash_of "$assets/opencode-darwin-arm64.zip")
pwsh_hash=$(hash_of "$assets/powershell-7.7.0-osx-arm64.tar.gz")
sed -e "s/__BUDDY_VERSION__/1.0.0/g" -e "s/__BUDDY_ZIP_SHA256__/$buddy_hash/g" \
    "$repo/install.template.sh" > "$work/install.sh"

home="$work/home folder with spaces"
mkdir -p "$home/.local/share/buddy/.install.lock"
if /usr/bin/env -i HOME="$home" PATH="/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$work" LANG=C \
    BUDDY_RELEASE_BASE="$assets" BUDDY_TEST_BUDDY_SHA256="$buddy_hash" \
    BUDDY_TEST_OPENCODE_SHA256="$runtime_hash" BUDDY_TEST_PWSH_SHA256="$pwsh_hash" \
    /bin/bash "$work/install.sh" > "$work/locked.log" 2>&1; then
    echo 'second installer unexpectedly succeeded while another lock existed' >&2
    exit 1
fi
if [ ! -d "$home/.local/share/buddy/.install.lock" ]; then
    echo 'failed second installer removed the first installer lock' >&2
    exit 1
fi
rmdir "$home/.local/share/buddy/.install.lock"
if ! /usr/bin/env -i HOME="$home" PATH="/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$work" LANG=C \
    BUDDY_RELEASE_BASE="$assets" BUDDY_TEST_BUDDY_SHA256="$buddy_hash" \
    BUDDY_TEST_OPENCODE_SHA256="$runtime_hash" BUDDY_TEST_PWSH_SHA256="$pwsh_hash" \
    /bin/bash "$work/install.sh" > "$work/install.log" 2>&1; then
    cat "$work/install.log" >&2
    echo 'installer failed on macOS/bare PATH' >&2
    exit 1
fi
root="$home/.local/share/buddy"
link="$home/.local/bin/buddy"
test -L "$link" || { echo 'installer did not create the buddy command symlink' >&2; cat "$work/install.log" >&2; exit 1; }
test -x "$root/app/buddy.sh" || { echo 'installed buddy.sh is not executable' >&2; exit 1; }
test -x "$root/runtime/opencode" || { echo 'installed opencode is not executable' >&2; exit 1; }
test -x "$root/pwsh/pwsh" || { echo 'installed pwsh is not executable' >&2; exit 1; }
test ! -e "$root/.install.lock" || { echo 'installer left its lock behind' >&2; exit 1; }
test "$(stat -f '%Lp' "$root")" = 700 || { echo "installer left the buddy root readable by other users ($(stat -f '%Lp' "$root"))" >&2; exit 1; }
test ! -e "$home/.bashrc" || { echo 'macOS autostart should be off and should not touch .bashrc' >&2; exit 1; }
echo 'PASS macOS installer under /bin/bash with bare PATH and spaces in HOME, private root mode'

help_out=$(/usr/bin/env -i HOME="$home" PATH="/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$work" \
    /bin/bash "$link" --help)
printf '%s\n' "$help_out" | grep -q 'buddy menu' || { echo 'installed buddy --help is missing menu' >&2; exit 1; }
/usr/bin/env -i HOME="$home" PATH="/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$work" \
    /bin/bash "$link" --autostart on
test ! -e "$home/.bashrc" || { echo 'macOS --autostart on modified .bashrc' >&2; exit 1; }
if /usr/bin/env -i HOME="$home" PATH="/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$work" \
    /bin/bash "$link" --tray >/dev/null 2>&1; then
    echo 'macOS --tray should fail as Windows-only' >&2
    exit 1
fi
echo 'PASS installed buddy menu/help, autostart off and tray off on macOS'

mkdir -p "$root/home/config/opencode" "$home/Library/LaunchAgents"
printf '{}' > "$root/home/config/opencode/opencode.json"
printf 'plist' > "$home/Library/LaunchAgents/com.buddy.background.plist"
pwsh_log="$work/pwsh-calls.log"
if ! /usr/bin/env -i HOME="$home" PATH="/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$work" LANG=C \
    BUDDY_TEST_PWSH_LOG="$pwsh_log" /bin/bash "$link" > "$work/launch.log" 2>&1; then
    cat "$work/launch.log" >&2
    echo 'buddy launch failed on macOS/bare PATH' >&2
    exit 1
fi
grep -q 'privacy.ps1 retention before' "$pwsh_log" || { echo 'buddy launch did not apply retention before opening' >&2; cat "$pwsh_log" >&2; exit 1; }
grep -q 'privacy.ps1 retention after' "$pwsh_log" || { echo 'buddy launch did not apply retention after closing' >&2; cat "$pwsh_log" >&2; exit 1; }
echo 'PASS macOS launch runs chat retention before and after buddy'

printf 'y\n' | /usr/bin/env -i HOME="$home" PATH="/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="$work" \
    /bin/bash "$link" --uninstall > "$work/uninstall.log" 2>&1
test ! -e "$link" || { echo 'uninstall left the buddy symlink' >&2; exit 1; }
test ! -e "$root" || { echo 'uninstall left the buddy install folder' >&2; exit 1; }
test ! -e "$home/Library/LaunchAgents/com.buddy.background.plist" || { echo 'uninstall left the startup LaunchAgent' >&2; exit 1; }
echo 'PASS macOS uninstall removes the symlink, startup LaunchAgent and install folder'
echo 'All macOS installer checks passed.'
