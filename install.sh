#!/bin/sh
#
# Installs ghul-cli, compiled with Native AOT. The compiler is not part of it:
# the first build fetches one.
#
# Needs a POSIX shell, tar, and curl or wget. ghul itself needs git, which it
# fetches libraries with: without git, this script installs ghul and prints a
# warning. You don't need the .NET SDK or runtime. What it installs is the same
# whether or not this machine ever had .NET on it: the tool, plus, on macOS, a
# private Node.js where the machine doesn't have a Node that ghul can run
# with (see --help).
#
#   curl -fsSL https://raw.githubusercontent.com/ghul-lang/ghul-cli/main/install.sh | sh
#
# Or, to see what it would do first:
#
#   sh install.sh --dry-run
#
# A machine that does have the SDK may prefer `dotnet tool install -g ghul.cli`,
# which is what gives the REPL and the Jupyter kernel - both of which host a
# session in this process and so need a .NET runtime. The REPL does not work
# in the AOT build, which is why this script installs the tool rather than the
# whole SDK.

set -eu

DEFAULT_VERSION="latest"
DEFAULT_ROOT="${HOME}/.local/opt/ghul"

REPOSITORY="ghul-lang/ghul-cli"

usage() {
    cat <<EOF
usage: install.sh [--version <tag>] [--dir <path>] [--node | --no-node] [--dry-run] [--help]

  --version <tag>   release to install (default: latest built for this platform)
  --dir <path>      install directory (default: ${DEFAULT_ROOT})
  --node            fetch Node.js 24 unless node 22.19+, 24.15+ or 25+ is found
                    (default on macOS)
  --no-node         do not fetch Node.js
  --dry-run         show what would be done
  --help            this text

ghul needs git, to fetch the libraries it builds with.
EOF
}

say() {
    printf '%s\n' "$*"
}

# A step is shown as ghul-cli shows its own fetches: on a terminal, a spinner
# beside what is being done until it is done; then, or where the output is
# not a terminal, only the line saying what was done.
spin_pid=""

spin_start() {
    [ -t 1 ] || return 0

    (
        trap 'exit 0' TERM
        i=0

        while :; do
            case "${i}" in
                0) f='⠋' ;; 1) f='⠙' ;; 2) f='⠹' ;; 3) f='⠸' ;; 4) f='⠼' ;;
                5) f='⠴' ;; 6) f='⠦' ;; 7) f='⠧' ;; 8) f='⠇' ;; *) f='⠏' ;;
            esac

            printf '\rghul: %s %s' "${f}" "$1"
            i=$(( (i + 1) % 10 ))
            sleep 0.1 2>/dev/null || sleep 1
        done
    ) &

    spin_pid=$!
}

spin_stop() {
    [ -n "${spin_pid}" ] || return 0

    kill "${spin_pid}" 2>/dev/null || true
    wait "${spin_pid}" 2>/dev/null || true
    spin_pid=""
    printf '\r\033[K'
}

step_done() {
    spin_stop
    say "ghul: $*"
}

fail() {
    spin_stop
    printf 'install.sh: %s\n' "$*" >&2
    exit 1
}

# --- arguments ---------------------------------------------------------------

version="${DEFAULT_VERSION}"
root="${DEFAULT_ROOT}"
dry_run="false"
want_node=""

while [ $# -gt 0 ]; do
    case "$1" in
        --version)
            [ $# -ge 2 ] || fail "--version: missing value"
            version="$2"
            shift 2
            ;;
        --version=*)
            version="${1#--version=}"
            shift
            ;;
        --dir)
            [ $# -ge 2 ] || fail "--dir: missing value"
            root="$2"
            shift 2
            ;;
        --dir=*)
            root="${1#--dir=}"
            shift
            ;;
        --dry-run)
            dry_run="true"
            shift
            ;;
        --node)
            want_node="true"
            shift
            ;;
        --no-node)
            want_node="false"
            shift
            ;;
        --help | -h)
            usage
            exit 0
            ;;
        *)
            usage >&2
            fail "unexpected argument: $1"
            ;;
    esac
done

# --- what we are, and what we are running on ----------------------------------

# Only the platform an archive is actually built for is offered. Saying so
# plainly beats installing something that will not run: the AOT builds are
# made per platform, because a binary built for one operating system is not
# a binary for another.
os="$(uname -s)"
machine="$(uname -m)"

case "${os}" in
    Linux) os_name="linux" ;;
    Darwin) os_name="osx" ;;
    *) fail "unsupported platform: ${os}; use dotnet tool install -g ghul.cli" ;;
esac

case "${machine}" in
    x86_64 | amd64) arch_name="x64" ;;
    aarch64 | arm64) arch_name="arm64" ;;
    *) fail "unsupported platform: ${os_name}-${machine}" ;;
esac

rid="${os_name}-${arch_name}"

# An archive is published for Linux on x64 and arm64, and for macOS on arm64.
# The arm64 ones carry the tool alone: ghul fetches its compiler when it first
# builds, the llvm-built one on Linux and the wasm-built one, run under Node,
# on macOS.
case "${rid}" in
    linux-x64 | linux-arm64 | osx-arm64) ;;
    *) fail "unsupported platform: ${rid}; use dotnet tool install -g ghul.cli" ;;
esac

# On Linux ghul builds native programs and a wasm run fetches Node.js when it
# first needs one, so Node is fetched here only where asked for; on macOS wasm
# is the default target, and Node is fetched unless --no-node says otherwise.
if [ -z "${want_node}" ]; then
    case "${os_name}" in
        linux) want_node="false" ;;
        *) want_node="true" ;;
    esac
fi

# --- how we fetch ------------------------------------------------------------

if command -v curl >/dev/null 2>&1; then
    fetch() { curl -fsSL "$1" -o "$2"; }
    fetch_to_stdout() { curl -fsSL "$1"; }
    # The URL a request ends at once redirects are followed.
    final_url() { curl -fsSLI -o /dev/null -w '%{url_effective}' "$1"; }
elif command -v wget >/dev/null 2>&1; then
    fetch() { wget -qO "$2" "$1"; }
    fetch_to_stdout() { wget -qO- "$1"; }
    final_url() { wget -q --spider -S "$1" 2>&1 | sed -n 's/^ *[Ll]ocation: *//p' | tail -n 1; }
else
    fail "curl or wget required"
fi

# sha256sum on Linux, shasum on macOS, which has no sha256sum.
if command -v sha256sum >/dev/null 2>&1; then
    checksum_of() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then
    checksum_of() { shasum -a 256 "$1" | cut -d' ' -f1; }
else
    fail "sha256sum or shasum required"
fi

if ! command -v git >/dev/null 2>&1; then
    say "ghul: warning: git not found: install git, which ghul needs to fetch libraries"
fi

# --- which release -----------------------------------------------------------

# Where releases come from, named so a mirror - or a test - can serve them
# from elsewhere. The same shape as GHUL_COMPILER_FEED in the tool itself.
downloads="${GHUL_CLI_RELEASES:-https://github.com/${REPOSITORY}/releases/download}"
api="${GHUL_CLI_API:-https://api.github.com/repos/${REPOSITORY}}"
# The recent releases, newest first, to find one built for this platform where
# the latest is not.
releases_index="${GHUL_CLI_RELEASES_INDEX:-${api}/releases?per_page=30}"
# The page GitHub redirects to the latest release's own page, whose last path
# segment is its tag. Reading it takes no API call, so it still answers where
# the API refuses an address that has used up its unauthenticated allowance.
latest_page="${GHUL_CLI_LATEST:-https://github.com/${REPOSITORY}/releases/latest}"

if [ "${dry_run}" != "true" ]; then
    spin_start "installing ghul-cli"
fi

if [ "${version}" = "latest" ]; then
    # The tag, read out of the release rather than parsed out of a header.
    body="$(fetch_to_stdout "${api}/releases/latest" 2>/dev/null)" || body=""
    # Split on the double quotes rather than matching them inside a quoted
    # string: a " inside "..." ends it, so a sed script written that way
    # unbalances the quoting.
    version=$(printf '%s' "${body}" | grep '"tag_name"' | head -n 1 | cut -d'"' -f4) || version=""

    if [ -z "${version}" ]; then
        page="$(final_url "${latest_page}" 2>/dev/null)" || page=""

        case "${page}" in
            */releases/tag/?*) version="${page##*/}" ;;
        esac
    fi

    if [ -z "${version}" ]; then
        fail "cannot determine latest release of ${REPOSITORY}"
    fi

    # A release can come without the arm64 archive, where its arm64 build did
    # not succeed; the newest release that has one is installed instead.
    if ! fetch "${downloads}/${version}/ghul-cli-${rid}.tar.gz.sha256" /dev/null 2>/dev/null; then
        index="$(fetch_to_stdout "${releases_index}")" || fail "cannot read ${releases_index}"
        found=$(printf '%s' "${index}" | grep -o "\"browser_download_url\": *\"[^\"]*/ghul-cli-${rid}.tar.gz\"" | head -n 1 | sed 's|.*"\([^"]*\)"$|\1|')

        if [ -z "${found}" ]; then
            fail "no recent release has ghul-cli-${rid}.tar.gz"
        fi

        version=$(printf '%s' "${found}" | sed 's|.*/download/\([^/]*\)/[^/]*$|\1|')
    fi
fi

archive="ghul-cli-${rid}.tar.gz"
base="${downloads}/${version}"

# --- Node.js -----------------------------------------------------------------

# Whether the version `node --version` answers runs ghul's wasm, as ghul-cli
# judges it: 22.19 or later on the 22 line, 24.15 or later on 24, and every
# release from 25.
node_runs_wasm() {
    v="${1#v}"
    major="${v%%.*}"
    rest="${v#*.}"
    minor="${rest%%.*}"

    case "${major}${minor}" in
        "" | *[!0-9]*) return 1 ;;
    esac

    [ "${major}" -ge 25 ] && return 0
    [ "${major}" -eq 24 ] && [ "${minor}" -ge 15 ] && return 0
    [ "${major}" -eq 22 ] && [ "${minor}" -ge 19 ] && return 0

    return 1
}

# Data rather than cache, so `ghul cache clear` cannot take the Node ghul runs
# on. Laid out as ghul-cli's own store is, one directory per version holding
# the unpacked distribution.
node_root="${XDG_DATA_HOME:-${HOME}/.local/share}/ghul/node"
node_base="${GHUL_NODE_BASE:-https://nodejs.org/dist}"

case "${os_name}" in
    osx) node_platform="darwin-${arch_name}" ;;
    *) node_platform="linux-${arch_name}" ;;
esac

node_found=""
node_on_path=""

if command -v node >/dev/null 2>&1; then
    node_on_path="$(node --version 2>/dev/null || true)"

    if node_runs_wasm "${node_on_path}"; then
        node_found="node ${node_on_path} on PATH"
    fi
fi

if [ -z "${node_found}" ]; then
    for held in "${node_root}"/*/bin/node; do
        [ -x "${held}" ] || continue

        held_version="$(basename "$(dirname "$(dirname "${held}")")")"

        if node_runs_wasm "${held_version}"; then
            node_found="Node.js ${held_version} in ${node_root}"
        fi
    done
fi

# --- what we will do ---------------------------------------------------------

bin_dir="${HOME}/.local/bin"

if [ "${dry_run}" = "true" ]; then
    say "fetch ${base}/${archive}"
    say "install ghul-cli ${version#v} to ${root}"
    say "link ${bin_dir}/ghul"

    if [ -z "${node_found}" ] && [ "${want_node}" = "true" ]; then
        say "fetch Node.js 24 from ${node_base} to ${node_root}"
    fi

    exit 0
fi

# --- fetch and check ---------------------------------------------------------

work="$(mktemp -d 2>/dev/null || mktemp -d -t ghul-cli)" || fail "cannot create temporary directory"

# Anything already downloaded into the work directory goes away with it, so an
# interrupted run leaves nothing of itself behind.
cleanup() {
    spin_stop
    rm -rf "${work}"
}
trap cleanup EXIT INT TERM

fetch "${base}/${archive}" "${work}/${archive}" || fail "cannot fetch ${base}/${archive}"

if fetch "${base}/${archive}.sha256" "${work}/${archive}.sha256" 2>/dev/null; then
    expected="$(cut -d' ' -f1 < "${work}/${archive}.sha256")"
    actual="$(checksum_of "${work}/${archive}")"

    if [ "${expected}" != "${actual}" ]; then
        fail "${archive}: sha256 mismatch: expected ${expected}, got ${actual}"
    fi
elif [ -n "${GHUL_CLI_REQUIRE_CHECKSUM:-}" ]; then
    # Set by a program that installs ghul for someone who isn't reading what
    # this prints, such as an editor.
    fail "${archive}: no published sha256"
else
    spin_stop
    say "ghul: warning: ${archive}: no published sha256; not verified"
    spin_start "installing ghul-cli"
fi

# --- unpack ------------------------------------------------------------------

mkdir -p "${work}/unpack"
tar -xzf "${work}/${archive}" -C "${work}/unpack" || fail "cannot unpack ${archive}"

if [ ! -x "${work}/unpack/ghul" ]; then
    fail "${archive}: no ghul executable"
fi

# --- install -----------------------------------------------------------------

# Unpacked into a new directory and moved into place, so an install is either
# the old tool or the new one and never a half-written mixture of the two.
staged="${root}.new.$$"

rm -rf "${staged}"
mkdir -p "$(dirname "${root}")/$(basename "${staged}")"
mv "${work}/unpack/ghul" "${staged}/ghul" || fail "cannot stage ${staged}"

previous=""
if [ -d "${root}" ]; then
    previous="${root}.old.$$"
    mv "${root}" "${previous}" || fail "cannot move ${root} aside"
fi

if ! mv "${staged}" "${root}"; then
    # Put back what was there rather than leaving nothing at all.
    if [ -n "${previous}" ] && [ -d "${previous}" ]; then
        mv "${previous}" "${root}" || true
    fi

    fail "cannot install to ${root}"
fi

rm -rf "${previous}"

step_done "ghul-cli ${version#v} installed in ${root}"

# --- fetch Node.js where there is none to use ---------------------------------

if [ -z "${node_found}" ] && [ "${want_node}" = "true" ]; then
    spin_start "installing Node.js"

    node_sums="$(fetch_to_stdout "${node_base}/latest-v24.x/SHASUMS256.txt")" \
        || fail "cannot read ${node_base}/latest-v24.x/SHASUMS256.txt"

    # xz is half the size of gzip, where there is an xz to unpack it with.
    if command -v xz >/dev/null 2>&1; then
        node_ext="tar.xz"
        node_unpack="-xJf"
    else
        node_ext="tar.gz"
        node_unpack="-xzf"
    fi

    node_line="$(printf '%s\n' "${node_sums}" | grep " node-v[0-9.]*-${node_platform}\.${node_ext}\$" | head -n 1 || true)"

    [ -n "${node_line}" ] || fail "no Node.js 24 release for ${node_platform}"

    node_sum="${node_line%% *}"
    node_file="${node_line##* }"
    node_version="${node_file#node-v}"
    node_version="${node_version%%-*}"

    fetch "${node_base}/latest-v24.x/${node_file}" "${work}/${node_file}" \
        || fail "cannot fetch ${node_file}"

    if [ "$(checksum_of "${work}/${node_file}")" != "${node_sum}" ]; then
        fail "${node_file}: sha256 mismatch"
    fi

    # Unpacked beside its final place and moved in, as the tool is, so a
    # half-written Node is never one ghul finds.
    mkdir -p "${node_root}"
    node_staged="${node_root}/.${node_version}.$$"
    rm -rf "${node_staged}"
    mkdir -p "${node_staged}"

    tar ${node_unpack} "${work}/${node_file}" -C "${node_staged}" --strip-components=1 \
        || fail "cannot unpack ${node_file}"

    [ -x "${node_staged}/bin/node" ] || fail "${node_file}: bin/node missing"

    rm -rf "${node_root:?}/${node_version}"
    mv "${node_staged}" "${node_root}/${node_version}" || fail "cannot install Node.js to ${node_root}"

    step_done "Node.js ${node_version} installed"
fi

# --- put it on PATH ----------------------------------------------------------

mkdir -p "${bin_dir}"

if [ -e "${bin_dir}/ghul" ] || [ -L "${bin_dir}/ghul" ]; then
    ln -sf "${root}/ghul" "${bin_dir}/ghul"
else
    ln -sf "${root}/ghul" "${bin_dir}/ghul"

    case ":${PATH}:" in
        *":${bin_dir}:"*) ;;
        *)
            say "ghul: warning: ${bin_dir} not in PATH"
            ;;
    esac
fi