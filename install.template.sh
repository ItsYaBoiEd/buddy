#!/usr/bin/env bash
set -e
umask 077

version='__BUDDY_VERSION__'
buddy_hash='__BUDDY_ZIP_SHA256__'
buddy_os=$(uname -s)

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

sha256_file() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum < "$1" | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 < "$1" | awk '{print $1}'
    else
        openssl dgst -sha256 < "$1" | awk '{print $NF}'
    fi
}

is_macos() { [[ $buddy_os == Darwin ]]; }

check_platform() {
    case "$buddy_os:$(uname -m)" in
        Linux:x86_64)
            runtime_name=opencode-linux-x64-baseline.tar.gz
            runtime_hash=51a439e5522d4dd05c2ac8e97cf3cfddeffdc3d4116f644acb901741d940fdff
            pwsh_name=powershell-7.7.0-linux-x64.tar.gz
            pwsh_hash=c89d9c682d2c403dfe726f3df948e359675235a5bd6fab535776de69729ca0cb
            return ;;
        Linux:aarch64|Linux:arm64)
            runtime_name=opencode-linux-arm64.tar.gz
            runtime_hash=d9728b00903624972871c9c19d5c66a1851f8499d532c93666acf5a465454a5e
            pwsh_name=powershell-7.7.0-linux-arm64.tar.gz
            pwsh_hash=e59c89776eaa59790d44b3edd14277435225ab08b6e7603763101b89de83d935
            return ;;
        Darwin:arm64)
            runtime_name=opencode-darwin-arm64.zip
            runtime_hash=97077ee772f5ec5f6a5ab9c8365b1022c3fe83368f4aec83d38eb544dfb3400e
            pwsh_name=powershell-7.7.0-osx-arm64.tar.gz
            pwsh_hash=76449f078f30193fce9cdf6610b77fda14f4224cafcbdf230245ec0dab9ef10d
            return ;;
        Darwin:x86_64)
            runtime_name=opencode-darwin-x64-baseline.zip
            runtime_hash=c57a442a1ccc2a3e0a5c841710bbf056c2a1ded2478736a275b557cc71e29a9b
            pwsh_name=powershell-7.7.0-osx-x64.tar.gz
            pwsh_hash=61906bf8f407ef5cc263874c904c551d69fbb61d42dbd8f848a461ec47bf68b5
            return ;;
    esac
    echo 'buddy needs a 64-bit x64 or ARM Linux server, or an Apple Silicon or Intel Mac.' >&2
    exit 1
}

check_running() {
    local pattern
    pattern=$(printf '%s' "$root/runtime/opencode" | sed 's/[][\.^$*+?(){}|\\]/\\&/g')
    if pgrep -f "(^|[[:space:]])${pattern}([[:space:]]|$)" >/dev/null; then
        echo 'Close buddy first, then run the install line again.' >&2
        exit 1
    else
        [[ $? == 1 ]]
    fi
}

fetch_checked() {
    local name=$1 expected=$2 url_name=$3 digest expected_lower
    case $base in
        https://*|http://*)
            if command -v curl >/dev/null; then
                curl -fsSL -o "$downloads/$name" "${base%/}/$url_name"
            else
                wget -qO "$downloads/$name" "${base%/}/$url_name"
            fi ;;
        *) cp "$base/$name" "$downloads/$name" ;;
    esac
    digest=$(sha256_file "$downloads/$name" | tr 'A-Z' 'a-z')
    expected_lower=$(printf '%s' "$expected" | tr 'A-Z' 'a-z')
    if [[ $digest != "$expected_lower" ]]; then
        echo "Download check failed for $name. Nothing was installed." >&2
        exit 1
    fi
}

install_files() (
    downloads=$(mktemp -d "${TMPDIR:-/tmp}/buddy.XXXXXXXX")
    stage=''
    lockdir=''
    swapping=false
    link_changed=false
    link="$HOME/.local/bin/buddy"
    parts=(app runtime pwsh)
    cleanup() {
        local status=$? part
        if $swapping; then
            if $link_changed; then
                rm -f "$link"
                if [[ -e $stage/old-link || -L $stage/old-link ]]; then
                    mv -f "$stage/old-link" "$link"
                fi
            fi
            for part in "${parts[@]}"; do
                if [[ ! -e $stage/new/$part ]]; then
                    mv -f "$root/$part" "$stage/new/$part"
                fi
                if [[ -e $stage/old/$part || -L $stage/old/$part ]]; then
                    mv -f "$stage/old/$part" "$root/$part"
                fi
            done
        fi
        rm -rf "$downloads"
        if [[ -n $stage ]]; then rm -rf "$stage"; fi
        if [[ -n $lockdir ]]; then rm -rf "$lockdir"; fi
        exit "$status"
    }
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM

    base=${BUDDY_RELEASE_BASE:-https://github.com/ItsYaBoiEd/buddy/releases/download/v$encoded_version}
    buddy_name="buddy-$version.zip"
    echo 'Downloading buddy (about 210 MB). This can take a minute or two.'
    fetch_checked "$buddy_name" "${BUDDY_TEST_BUDDY_SHA256:-$buddy_hash}" "buddy-$encoded_version.zip"
    fetch_checked "$runtime_name" "${BUDDY_TEST_OPENCODE_SHA256:-$runtime_hash}" "$runtime_name"
    fetch_checked "$pwsh_name" "${BUDDY_TEST_PWSH_SHA256:-$pwsh_hash}" "$pwsh_name"

    mkdir -p "$root"
    chmod 700 "$root" 2>/dev/null || :
    lock_candidate="$root/.install.lock"
    if ! mkdir "$lock_candidate" 2>/dev/null; then
        echo 'Another buddy install is running.' >&2
        exit 1
    fi
    lockdir="$lock_candidate"
    stage=$(mktemp -d "$root/.install.XXXXXXXX")
    mkdir -p "$stage/new/pwsh" "$stage/opencode" "$stage/old"
    echo 'Unpacking buddy.'
    tar -xzf "$downloads/$pwsh_name" -C "$stage/new/pwsh"
    chmod +x "$stage/new/pwsh/pwsh"
    if [[ $runtime_name == *.zip ]]; then
        unzip -q "$downloads/$runtime_name" -d "$stage/opencode"
    else
        tar -xzf "$downloads/$runtime_name" -C "$stage/opencode"
    fi
    exe=$(find "$stage/opencode" -type f -name opencode | head -n 1)
    [[ -f $exe ]] || { echo 'Could not unpack opencode.' >&2; exit 1; }
    mv -f "${exe%/*}" "$stage/new/runtime"
    chmod +x "$stage/new/runtime/opencode"
    BUDDY_ARCHIVE="$downloads/$buddy_name" BUDDY_DEST="$stage/new" \
        "$stage/new/pwsh/pwsh" -NoProfile -NonInteractive \
        -Command "\$ProgressPreference = 'SilentlyContinue'; Expand-Archive -LiteralPath \$env:BUDDY_ARCHIVE -DestinationPath \$env:BUDDY_DEST -ErrorAction Stop"
    chmod +x "$stage/new/app/buddy.sh"

    mkdir -p "$HOME/.local/bin"
    check_running
    swapping=true
    for part in "${parts[@]}"; do
        if [[ -e $root/$part || -L $root/$part ]]; then
            mv -f "$root/$part" "$stage/old/$part"
        fi
        mv -f "$stage/new/$part" "$root/$part"
    done
    if [[ ! -L $link || $(readlink "$link") != "$root/app/buddy.sh" ]]; then
        if [[ -d $link && ! -L $link ]]; then
            echo "Could not create the buddy command at $link." >&2
            exit 1
        fi
        if [[ -e $link || -L $link ]]; then mv -f "$link" "$stage/old-link"; fi
        link_changed=true
        ln -s "$root/app/buddy.sh" "$link"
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
    root=$(realpath_m "${BUDDY_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/buddy}")
    export BUDDY_HOME="$root"
    check_running
    encoded_version=$(url_version)
    install_files
    if { exec 3</dev/tty; } 2>/dev/null; then
        "$HOME/.local/bin/buddy" --setup <&3 3<&- || :
        exec 3<&-
    elif is_macos; then
        echo 'Type buddy to finish setting it up. If the buddy command is not found, run ~/.local/bin/buddy or add ~/.local/bin to your PATH.'
    else
        echo 'Type buddy to finish setting it up.'
    fi
    if is_macos; then
        echo 'On macOS, run buddy from Terminal (or add ~/.local/bin to your PATH). Tray, desktop shortcuts and start at login are off on macOS.'
    else
        echo 'buddy opens each time you sign in to this server over SSH. Close it (ctrl+c twice) to get the normal command line. To stop it opening by itself: buddy --autostart off'
    fi
}

# Read the whole installer before starting setup when invoked through curl | bash.
install_buddy
