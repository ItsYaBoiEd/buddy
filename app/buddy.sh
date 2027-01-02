#!/usr/bin/env bash
set -e
umask 077
export OPENCODE_DISABLE_FREE_MODELS=1

buddy_os=$(uname -s)
is_macos() { [[ $buddy_os == Darwin ]]; }

realpath_m() {
    local target=$1 out='' part oldifs
    case $target in
        /*) ;;
        *) target="$PWD/$target" ;;
    esac
    oldifs=$IFS
    IFS='/'
    set -f
    for part in $target; do
        case $part in
            ''|.) ;;
            ..) if [[ -n $out ]]; then out=${out%/*}; fi ;;
            *) out="$out/$part" ;;
        esac
    done
    set +f
    IFS=$oldifs
    printf '%s\n' "${out:-/}"
}

root=$(realpath_m "${BUDDY_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/buddy}")
export BUDDY_HOME="$root" BUDDY_ACTIVE=1

update_bashrc() (
    mode=$1
    if is_macos; then exit 0; fi
    rc=$(realpath_m "$HOME/.bashrc")
    [[ -e $rc || $mode != remove ]] || exit 0
    temp=$(mktemp "${rc}.buddy.XXXXXXXX")
    trap 'rm -f "$temp"' EXIT
    if [[ -e $rc ]]; then
        # Refuse incomplete or nested markers before replacing anyone's shell settings.
        awk '
            /^# >>> buddy >>>$/ { if (inside) exit 1; inside=1; next }
            /^# <<< buddy <<<$/ { if (!inside) exit 1; inside=0; next }
            !inside { print }
            END { if (inside) exit 1 }
        ' "$rc" > "$temp"
    fi
    if [[ $mode != remove ]]; then
        cat >> "$temp" <<'BUDDY_PATH'
# >>> buddy >>>
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
BUDDY_PATH
        if [[ $mode == on ]]; then
            cat >> "$temp" <<'BUDDY_SSH'
if [ -n "$SSH_TTY" ] && [ -z "$BUDDY_ACTIVE" ] && [ -t 0 ] && [ -t 1 ]; then "$HOME/.local/bin/buddy"; fi
BUDDY_SSH
        fi
        echo '# <<< buddy <<<' >> "$temp"
    fi
    if [[ -e $rc ]]; then
        cmp -s "$temp" "$rc" && exit 0
        mode_bits=$(stat -f '%Lp' "$rc" 2>/dev/null || stat -c '%a' "$rc")
        chmod "$mode_bits" "$temp"
    else
        chmod 644 "$temp" 2>/dev/null || :
    fi
    mv -f "$temp" "$rc"
)

remove_startup_service() {
    local unit plist
    if is_macos; then
        plist="$HOME/Library/LaunchAgents/com.buddy.background.plist"
        if command -v launchctl >/dev/null 2>&1; then
            launchctl bootout "gui/$(id -u)" "$plist" >/dev/null 2>&1 || :
        fi
        rm -f "$plist"
    else
        unit="$HOME/.config/systemd/user/buddy.service"
        if command -v systemctl >/dev/null 2>&1; then
            systemctl --user disable --now buddy.service >/dev/null 2>&1 || :
        fi
        rm -f "$unit"
    fi
}

stop_buddy() {
    local mode=$1 target pattern process_pattern waited
    target="$root/runtime/opencode"
    # A local launch closes only the interactive client on the work folder. The shared
    # background service stays up so the phone keeps its connection.
    if [[ $mode == launch ]]; then target="$root/runtime/opencode $root/work"; fi
    pattern=$(printf '%s' "$target" | sed 's/[][\.^$*+?(){}|\\]/\\&/g')
    process_pattern="(^|[[:space:]])${pattern}([[:space:]]|$)"
    for ((waited=0; ; waited++)); do
        if pgrep -u "$(id -u)" -f "$process_pattern" >/dev/null; then
            case $waited in
                0)
                    if [[ $mode == uninstall ]]; then
                        echo 'Closing buddy, which is still open in another session.'
                    else
                        echo 'buddy was still open from an earlier connection. Closing that one so this one carries on.'
                    fi
                    pkill -TERM -u "$(id -u)" -f "$process_pattern" || [[ $? == 1 ]] ;;
                10)
                    pkill -KILL -u "$(id -u)" -f "$process_pattern" || [[ $? == 1 ]] ;;
                15)
                    if [[ $mode == uninstall ]]; then
                        echo "Couldn't close buddy. Restart the server, then run buddy --uninstall again." >&2
                        return 1
                    fi
                    echo "Couldn't close the earlier buddy. Restart the server if this keeps happening." >&2
                    return 0 ;;
            esac
            sleep 1
        else
            [[ $? == 1 ]]
            return 0
        fi
    done
}

case ${1:-} in
    hub|--hub)
        if [[ ! -x $root/pwsh/pwsh || ! -f $root/app/privacy.ps1 || ! -f $root/runtime/opencode ]]; then
            echo "buddy isn't installed properly: run the install line again." >&2
            exit 1
        fi
        exec "$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" hub ;;
    menu|--menu)
        if [[ ! -x $root/pwsh/pwsh || ! -f $root/app/privacy.ps1 || ! -f $root/runtime/opencode ]]; then
            echo "buddy isn't installed properly: run the install line again." >&2
            exit 1
        fi
        exec "$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" menu ;;
    --schedule|schedule)
        if [[ ! -x $root/pwsh/pwsh || ! -f $root/app/privacy.ps1 || ! -f $root/runtime/opencode ]]; then
            echo "buddy isn't installed properly: run the install line again." >&2
            exit 1
        fi
        shift
        exec "$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" schedule "$@" ;;
    --phone)
        if [[ ! -x $root/pwsh/pwsh || ! -f $root/app/phone.ps1 || ! -f $root/runtime/opencode ]]; then
            echo "buddy isn't installed properly: run the install line again." >&2
            exit 1
        fi
        exec "$root/pwsh/pwsh" -NoProfile -File "$root/app/phone.ps1" "${@:2}" ;;
    --privacy|--clear-chats|--export-chats|--settings|--doctor|--status|--style|--compact|--models|--examples|--ideas|--simple|--remember|--forget|--upgrade|--version)
        if [[ ! -x $root/pwsh/pwsh || ! -f $root/app/privacy.ps1 || ! -f $root/runtime/opencode ]]; then
            echo "buddy isn't installed properly: run the install line again." >&2
            exit 1
        fi
        action=${1#--}
        if [[ $action == doctor ]]; then exec "$root/pwsh/pwsh" -NoProfile -File "$root/app/doctor.ps1"; fi
        case $action in
            privacy) mapped=show ;;
            clear-chats) mapped=clear ;;
            export-chats) mapped=export ;;
            settings) mapped=settings ;;
            status) mapped=status ;;
            style) mapped=style ;;
            compact) mapped=compact ;;
            models) mapped=models ;;
            examples|ideas) mapped=examples ;;
            simple) mapped=simple ;;
            remember) mapped=remember ;;
            forget) mapped=forget ;;
            upgrade) mapped=upgrade ;;
            version) mapped=version ;;
        esac
        shift
        exec "$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" "$mapped" "$@" ;;
    --tray)
        echo 'buddy --tray is for Windows only. On Linux and macOS use buddy --phone to manage phone access.' >&2
        exit 1 ;;
    --help|-h)
        echo 'buddy commands:'
        echo '  buddy                  open buddy (first run starts setup)'
        echo '  buddy hub              open the full-screen arrow-key terminal dashboard'
        echo '  buddy menu             open the friendly numbered menu'
        echo '  buddy --phone          pair a phone or get a new one-time QR and link'
        echo '  buddy --phone start    start the background service without a new link'
        echo '  buddy --phone off      turn phone access off'
        echo '  buddy --schedule       set up scheduled check-ins (list, add, run, remove)'
        echo '  buddy --privacy        show what is stored, where, and your history setting'
        echo '  buddy --clear-chats    delete chats now (add days, or yes, to skip the question)'
        echo '  buddy --export-chats   export sanitized chat copies'
        echo '  buddy --settings       change chat history and phone-at-login'
        echo '  buddy --setup          change provider, key, freedom or search key'
        echo '  buddy --doctor         check buddy is healthy and reachable'
        echo '  buddy --status         plain-English check of limits, key and phone connection'
        echo '  buddy --style <name>   change default buddy style (writer, coder, research, learn, everyday)'
        echo '  buddy --compact [80%|off|handoff N] control auto-compaction and fresh-chat handoff'
        echo '  buddy --models [n]     show personality cards and switch provider/model'
        echo '  buddy --examples       starter prompts for what you want help with'
        echo '  buddy --simple [on|off] shorter, everyday, step-by-step answers'
        echo '  buddy --remember "note" save a note buddy keeps in mind on PC and phone'
        echo '  buddy --forget [n|all] remove a saved note'
        echo '  buddy --upgrade        show the easiest next free option'
        echo '  buddy --version        show version and check for updates'
        echo '  buddy --help           show this list'
        echo ''
        echo 'buddy is provided as-is, with no warranty or liability; you are fully responsible for your use of it and your AI models.'
        exit 0 ;;
    --autostart)
        case ${2:-} in
            on|off) update_bashrc "$2" ;;
            *) echo 'Use buddy --autostart off or buddy --autostart on.' >&2; exit 1 ;;
        esac
        exit 0 ;;
    --uninstall)
        echo 'Remove buddy and all its chats from this server? (y/N)'
        read -r answer || exit 0
        [[ $answer == [yY] ]] || exit 0
        # Only remove the installation containing this launcher. Protect HOME and its parents.
        home_real=$(cd "$HOME" && pwd -P)
        if [[ ! ${BASH_SOURCE[0]} -ef $root/app/buddy.sh || $root == / ||
              "$home_real/" == "$root/"* ]]; then
            echo 'Could not identify the buddy install folder.' >&2
            exit 1
        fi
        stop_buddy uninstall
        update_bashrc remove
        remove_startup_service
        rm -f "$HOME/.local/bin/buddy"
        rm -rf "$root" || [[ -e $root ]]
        if [[ -e $root ]]; then
            rm -rf "$root"
        fi
        echo 'buddy is removed.'
        exit 0 ;;
esac

opencode="$root/runtime/opencode"
if [[ ! -x $opencode ]]; then
    echo "buddy isn't installed properly: run the install line again." >&2
    exit 1
fi

unset OPENCODE_CONFIG OPENCODE_CONFIG_CONTENT OPENCODE_CONFIG_DIR OPENCODE_DB OPENCODE_TEST_HOME
for name in "${!OPENCODE_SERVER@}"; do unset "$name"; done
export OPENCODE_CONFIG="$root/app/search.json"
export XDG_CONFIG_HOME="$root/home/config" XDG_DATA_HOME="$root/home/data"
export XDG_CACHE_HOME="$root/home/cache" XDG_STATE_HOME="$root/home/state" TMPDIR="$root/home/tmp"
export OPENCODE_CONFIG_PROJECT_DISABLE=1 OPENCODE_DISABLE_CLAUDE_CODE=1
export OPENCODE_DISABLE_AUTOUPDATE=1
mkdir -p "$XDG_CONFIG_HOME/opencode" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$TMPDIR" "$root/work"

if [[ ${1:-} == --setup || ! -f $XDG_CONFIG_HOME/opencode/opencode.json ]]; then
    "$root/pwsh/pwsh" -NoProfile -File "$root/app/setup.ps1"
fi
buddy_env=$(mktemp "${TMPDIR:-/tmp}/buddy-env.XXXXXXXX")
if "$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" runtime-env "$buddy_env" >/dev/null 2>&1; then
    . "$buddy_env"
fi
rm -f "$buddy_env"
stop_buddy launch
"$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" retention before >/dev/null 2>&1 || :
cd "$root/work"
args=("$root/work")
sessions=$(mktemp "${TMPDIR:-/tmp}/buddy-sessions.XXXXXXXX")
trap 'rm -f "$sessions"' EXIT
if "$opencode" session list > "$sessions" 2>/dev/null && grep -q '^ses_' "$sessions"; then
    args+=(--continue)
fi
rm -f "$sessions"
trap - EXIT
"$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" sync-free-model || :
set +e
"$opencode" "${args[@]}"
buddy_code=$?
set -e
# Ctrl+C closes buddy, but keep a second press from killing the post-close cleanup.
trap '' INT
stty -isig 2>/dev/null || :
"$root/pwsh/pwsh" -NoProfile -File "$root/app/privacy.ps1" retention after >/dev/null 2>&1 || :
stty isig 2>/dev/null || :
trap - INT
exit "$buddy_code"
