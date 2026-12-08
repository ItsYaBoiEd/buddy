#!/usr/bin/env bash
set -e

version='__BUDDY_VERSION__'
buddy_hash='__BUDDY_ZIP_SHA256__'

check_platform() {
    if [[ $(uname -s) == Linux ]]; then
        case $(uname -m) in
            x86_64)
                runtime_name=opencode-linux-x64-baseline.tar.gz
                runtime_hash=51a439e5522d4dd05c2ac8e97cf3cfddeffdc3d4116f644acb901741d940fdff
                pwsh_name=powershell-7.7.0-linux-x64.tar.gz
                pwsh_hash=c89d9c682d2c403dfe726f3df948e359675235a5bd6fab535776de69729ca0cb
                return ;;
            aarch64|arm64)
                runtime_name=opencode-linux-arm64.tar.gz
                runtime_hash=d9728b00903624972871c9c19d5c66a1851f8499d532c93666acf5a465454a5e
                pwsh_name=powershell-7.7.0-linux-arm64.tar.gz
                pwsh_hash=e59c89776eaa59790d44b3edd14277435225ab08b6e7603763101b89de83d935
                return ;;
        esac
    fi
    echo 'buddy needs a 64-bit x64 or ARM Linux server.' >&2
    exit 1
}

check_running() {
    local pattern
    pattern=$(printf '%s' "$root/runtime/opencode" | sed 's/[][\.^$*+?(){}|\\]/\\&/g')
    if pgrep -f -- "(^|[[:space:]])${pattern}([[:space:]]|$)" >/dev/null; then
        echo 'Close buddy first, then run the install line again.' >&2
        exit 1
    else
        [[ $? == 1 ]]
    fi
}

fetch_checked() {
    local name=$1 expected=$2 url_name=$3 digest
    case $base in
        https://*|http://*)
            if command -v curl >/dev/null; then
                curl -fsSL -o "$downloads/$name" -- "${base%/}/$url_name"
            else
                wget -qO "$downloads/$name" -- "${base%/}/$url_name"
            fi ;;
        *) cp -- "$base/$name" "$downloads/$name" ;;
    esac
    digest=$(sha256sum < "$downloads/$name")
    if [[ ${digest%% *} != "${expected,,}" ]]; then
        echo "Download check failed for $name. Nothing was installed." >&2
        exit 1
    fi
}

install_files() (
    downloads=$(mktemp -d)
    stage=''
    swapping=false
    link_changed=false
    link="$HOME/.local/bin/buddy"
    parts=(app runtime pwsh)
    cleanup() {
        local status=$? part
        if $swapping; then
            if $link_changed; then
                rm -f -- "$link"
                if [[ -e $stage/old-link || -L $stage/old-link ]]; then
                    mv -T -- "$stage/old-link" "$link"
                fi
            fi
            for part in "${parts[@]}"; do
                if [[ ! -e $stage/new/$part ]]; then
                    mv -T -- "$root/$part" "$stage/new/$part"
                fi
                if [[ -e $stage/old/$part || -L $stage/old/$part ]]; then
                    mv -T -- "$stage/old/$part" "$root/$part"
                fi
            done
        fi
        rm -rf -- "$downloads"
        if [[ -n $stage ]]; then rm -rf -- "$stage"; fi
        exit "$status"
    }
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM

    base=${BUDDY_RELEASE_BASE:-https://github.com/ItsYaBoiEd/buddy/releases/download/v$encoded_version}
    buddy_name="buddy-$version.zip"
    echo 'Downloading buddy (about 210 MB). This can take a minute or two.'
    fetch_checked "$buddy_name" "${BUDDY_TEST_BUDDY_SHA256:-$buddy_hash}" "buddy-$encoded_version.zip"
    fetch_checked "$runtime_name" "${BUDDY_TEST_OPENCODE_SHA256:-$runtime_hash}" "$runtime_name"
    fetch_checked "$pwsh_name" "${BUDDY_TEST_OPENCODE_SHA256:-$pwsh_hash}" "$pwsh_name"

    mkdir -p -- "$root"
    exec 9< "$root"
    flock -n 9 || { echo 'Another buddy install is running.' >&2; exit 1; }
    stage=$(mktemp -d -- "$root/.install.XXXXXXXX")
    mkdir -p -- "$stage/new/pwsh" "$stage/opencode" "$stage/old"
    echo 'Unpacking buddy.'
    tar -xzf "$downloads/$pwsh_name" -C "$stage/new/pwsh"
    chmod +x -- "$stage/new/pwsh/pwsh"
    tar -xzf "$downloads/$runtime_name" -C "$stage/opencode"
    exe=$(find "$stage/opencode" -type f -name opencode)
    [[ -f $exe ]] || { echo 'Could not unpack opencode.' >&2; exit 1; }
    mv -T -- "${exe%/*}" "$stage/new/runtime"
    chmod +x -- "$stage/new/runtime/opencode"
    BUDDY_ARCHIVE="$downloads/$buddy_name" BUDDY_DEST="$stage/new" \
        "$stage/new/pwsh/pwsh" -NoProfile -NonInteractive \
        -Command "\$ProgressPreference = 'SilentlyContinue'; Expand-Archive -LiteralPath \$env:BUDDY_ARCHIVE -DestinationPath \$env:BUDDY_DEST -ErrorAction Stop"
    chmod +x -- "$stage/new/app/buddy.sh"

    mkdir -p -- "$HOME/.local/bin"
    check_running
    swapping=true
    for part in "${parts[@]}"; do
        if [[ -e $root/$part || -L $root/$part ]]; then
            mv -T -- "$root/$part" "$stage/old/$part"
        fi
        mv -T -- "$stage/new/$part" "$root/$part"
    done
    if [[ ! -L $link || $(readlink -- "$link") != "$root/app/buddy.sh" ]]; then
        if [[ -d $link && ! -L $link ]]; then
            echo "Could not create the buddy command at $link." >&2
            exit 1
        fi
        if [[ -e $link || -L $link ]]; then mv -T -- "$link" "$stage/old-link"; fi
        link_changed=true
        ln -s -- "$root/app/buddy.sh" "$link"
    fi
    "$link" --autostart on
    swapping=false
)

url_version() {
    local LC_ALL=C i ch
    for ((i=0; i<${#version}; i++)); do
        ch=${version:i:1}
        case $ch in
            [a-zA-Z0-9._~-]) printf '%s' "$ch" ;;
            *) printf '%%%02X' "'$ch" ;;
        esac
    done
}

install_buddy() {
    check_platform
    root=$(realpath -m -- "${BUDDY_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/buddy}")
    export BUDDY_HOME="$root"
    check_running
    encoded_version=$(url_version)
    install_files
    if { exec 3</dev/tty; } 2>/dev/null; then
        "$HOME/.local/bin/buddy" --setup <&3 3<&- || :
        exec 3<&-
    else
        echo 'Type buddy to finish setting it up.'
    fi
    echo 'buddy opens each time you sign in to this server over SSH. Close it (ctrl+c twice) to get the normal command line. To stop it opening by itself: buddy --autostart off'
}

# Read the whole installer before starting setup when invoked through curl | bash.
install_buddy
