#!/usr/bin/env bash
# End-to-end test of `ghul update`, against a release mirror on the file
# system. It needs the Native AOT build, since that is the only build
# install.sh installs and the only one `ghul update` updates:
#
#   tests/update.sh <path to the Native AOT ghul executable>
#
# The mirror carries two releases. One holds the executable under test, under
# the tag of the version it reports; the other is a newer release whose ghul
# is a stub that prints its version. The executable is installed from the
# mirror with the repository's own install.sh, then asked to update itself.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

aot="${1:?usage: tests/update.sh <path to the Native AOT ghul executable>}"
aot="$(cd "$(dirname "$aot")" && pwd)/$(basename "$aot")"

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

fail() {
    echo "update: $*" >&2
    exit 1
}

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) rid="osx-arm64" ;;
    Linux-aarch64 | Linux-arm64) rid="linux-arm64" ;;
    *) rid="linux-x64" ;;
esac

# macOS has shasum where Linux has sha256sum.
sha256() {
    if command -v sha256sum > /dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

running="$("$aot" version | head -n 1 | cut -d' ' -f2)"
running="${running%%+*}"
newer="99.0.0"

mirror="$scratch/mirror"
mkdir -p "$mirror/api/releases" "$mirror/download" "$mirror/feed/ghul.compiler"

export HOME="$scratch/home"
export XDG_CACHE_HOME="$scratch/cache"
export GHUL_CLI_API="file://$mirror/api"
export GHUL_CLI_RELEASES="file://$mirror/download"
export GHUL_CLI_RELEASES_INDEX="file://$mirror/api/index.json"
# The component sweep `ghul update` runs reads the compiler feed; pointed at
# the mirror it stays off the network, and the one version it lists is the
# one the releases below ship, so nothing is ever stale.
export GHUL_COMPILER_FEED="file://$mirror/feed"
printf '{"versions": ["0.0.0"]}\n' > "$mirror/feed/ghul.compiler/index.json"
mkdir -p "$HOME"

# A release directory holding `ghul`, packed and checksummed
# the way the release job packs them.
release() {
    local tag="$1" executable="$2" release_dir="$mirror/download/$1" payload="$scratch/payload-$1"

    mkdir -p "$release_dir" "$payload"
    cp "$executable" "$payload/ghul"
    chmod +x "$payload/ghul"

    tar -czf "$release_dir/ghul-cli-$rid.tar.gz" -C "$payload" ghul
    cp "$repo_root/install.sh" "$release_dir/ghul-cli-install.sh"

    (
        cd "$release_dir"
        sha256 "ghul-cli-$rid.tar.gz" > "ghul-cli-$rid.tar.gz.sha256"
        sha256 ghul-cli-install.sh > ghul-cli-install.sh.sha256
    )
}

latest() {
    printf '{"tag_name": "%s"}\n' "$1" > "$mirror/api/releases/latest"
}

stub="$scratch/stub-ghul"
cat > "$stub" <<EOF
#!/bin/sh
echo "ghul $newer"
EOF

release "v$running" "$aot"
release "v$newer" "$stub"

root="$HOME/.local/opt/ghul"

echo "update: installing ghul $running from the mirror..." >&2
latest "v$running"
sh "$repo_root/install.sh" --version "v$running" > "$scratch/install.out" 2>&1 || {
    cat "$scratch/install.out" >&2
    fail "install.sh could not install the executable under test"
}

installed="$root/ghul"

echo "update: an install that is the latest says so..." >&2
out="$("$installed" update --check 2>&1)" || fail "'ghul update --check' failed: $out"
grep -q "up to date" <<< "$out" || fail "expected --check to report the latest, got: $out"

out="$("$installed" update 2>&1)" || fail "'ghul update' failed: $out"
grep -q "up to date" <<< "$out" || fail "expected update to report the latest, got: $out"

if out="$("$installed" update --version "v$running" 2>&1)"; then
    fail "expected 'ghul update --version' to be refused"
fi
grep -q "update: takes no version" <<< "$out" || fail "expected --version to be refused with a message, got: $out"

# A release whose build for this platform did not succeed carries the install
# script but no archive for it.
lacking="98.0.0"
mkdir -p "$mirror/download/v$lacking"
cp "$repo_root/install.sh" "$mirror/download/v$lacking/ghul-cli-install.sh"
(cd "$mirror/download/v$lacking" && sha256 ghul-cli-install.sh > ghul-cli-install.sh.sha256)

latest "v$lacking"

# The list of recent releases, newest first: the one with no build, then those
# named, which have one.
index() {
    local tag

    printf '[{"tag_name": "v%s", "assets": []}' "$lacking"
    for tag in "$@"; do
        printf ', {"tag_name": "v%s", "assets": [{"browser_download_url": "https://github.com/ghul-lang/ghul-cli/releases/download/v%s/ghul-cli-%s.tar.gz"}]}' \
            "$tag" "$tag" "$rid"
    done
    printf ']\n'
}

index "$running" > "$mirror/api/index.json"

# A compiler the machine holds, at the version the feed lists, which the
# component sweep checks once ghul itself has been dealt with.
held="$XDG_CACHE_HOME/ghul-cli/compilers/native/0.0.0"
mkdir -p "$held"
printf '#!/bin/sh\n' > "$held/ghul-compiler"
chmod +x "$held/ghul-compiler"

echo "update: with no newer release built for this platform, it leaves the tool as it is..." >&2
out="$("$installed" update 2>&1)" || fail "'ghul update' failed: $out"
grep -q "no build for $rid" <<< "$out" || fail "expected update to report no build for $rid, got: $out"
"$installed" version | grep -q "ghul $running" || fail "an update to a release with no build changed the installed tool"

echo "update: ...and still refreshes the components the machine holds..." >&2
grep -q "0.0.0 up to date" <<< "$out" || fail "expected update to check the held compiler after finding no build, got: $out"

echo "update: a newer release that has a build is used in place of a latest one that doesn't..." >&2
index "$newer" "$running" > "$mirror/api/index.json"
out="$("$installed" update --check 2>&1)" || fail "'ghul update --check' failed: $out"
grep -q "$newer available" <<< "$out" || fail "expected --check to name v$newer, got: $out"
index "$running" > "$mirror/api/index.json"

echo "update: install.sh installs the newest release that has a build for this platform..." >&2
sh "$repo_root/install.sh" --dir "$scratch/fallback" > "$scratch/fallback.out" 2>&1 || {
    cat "$scratch/fallback.out" >&2
    fail "install.sh could not fall back from a release with no build for $rid"
}
grep -q "ghul: ghul-cli $running installed" "$scratch/fallback.out" \
    || fail "expected install.sh to say it installed ghul-cli $running, got: $(cat "$scratch/fallback.out")"
"$scratch/fallback/ghul" version | grep -q "ghul $running" || fail "the fallback install is not ghul $running"

echo "update: install.sh finds the latest release from its page when the API refuses..." >&2
latest "v$running"
mkdir -p "$mirror/page/releases/tag"
touch "$mirror/page/releases/tag/v$running"
GHUL_CLI_API="file://$scratch/refused" GHUL_CLI_LATEST="file://$mirror/page/releases/tag/v$running" \
    sh "$repo_root/install.sh" --dir "$scratch/no-api" > "$scratch/no-api.out" 2>&1 || {
    cat "$scratch/no-api.out" >&2
    fail "install.sh could not install with the API refusing"
}
grep -q "ghul: ghul-cli $running installed" "$scratch/no-api.out" \
    || fail "expected install.sh to say it installed ghul-cli $running, got: $(cat "$scratch/no-api.out")"
"$scratch/no-api/ghul" version | grep -q "ghul $running" || fail "the install made without the API is not ghul $running"

latest "v$newer"

echo "update: --check reports a newer release and changes nothing..." >&2
out="$("$installed" update --check 2>&1)" || fail "'ghul update --check' failed: $out"
grep -q "$newer available" <<< "$out" || fail "expected --check to name v$newer, got: $out"
"$installed" version | grep -q "ghul $running" || fail "--check changed the installed tool"

echo "update: a checksum mismatch fails and leaves the tool as it was..." >&2
good_checksum="$(cat "$mirror/download/v$newer/ghul-cli-install.sh.sha256")"
echo "0000000000000000000000000000000000000000000000000000000000000000  ghul-cli-install.sh" \
    > "$mirror/download/v$newer/ghul-cli-install.sh.sha256"

# A project whose library is at 1.0.0 on this machine, with 1.1.0 and 2.0.0
# published.
library="$scratch/library"
git init -q "$library"
release_library() {
    git -C "$library" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$1"
    git -C "$library" tag "$1"
}
echo '{ "name": "library", "kind": "library", "targets": ["wasm"], "sources": ["*.ghul"] }' > "$library/ghul-project.json"
git -C "$library" add .
release_library v1.0.0
mkdir -p "$scratch/project"
cat > "$scratch/project/ghul-project.json" <<JSON
{ "name": "project", "targets": ["wasm"], "sources": ["*.ghul"], "dependencies": { "library": { "git": "file://$library", "version": "^1.0.0" } } }
JSON
(cd "$scratch/project" && "$installed" update --check) > "$scratch/check.out" 2>&1 || fail "'ghul update --check' in a project failed: $(cat "$scratch/check.out")"
grep -q "library 1.0.0 available, none installed" "$scratch/check.out" || fail "expected --check to report the project's library, got: $(cat "$scratch/check.out")"

if out="$(cd "$scratch/project" && "$installed" update 2>&1)"; then
    fail "expected a checksum mismatch to fail, got: $out"
fi

grep -q "sha256 mismatch" <<< "$out" || fail "expected the mismatch to be named, got: $out"
"$installed" version | grep -q "ghul $running" || fail "a failed update changed the installed tool"

echo "update: ...and still updates the components and the project's libraries..." >&2
grep -q "0.0.0 up to date" <<< "$out" || fail "expected a failed update to go on to the held compiler, got: $out"
grep -q "library 1.0.0 installed" <<< "$out" || fail "expected a failed update to go on to the project's library, got: $out"
rm -rf "$held"

echo "$good_checksum" > "$mirror/download/v$newer/ghul-cli-install.sh.sha256"

echo "update: the installer refuses an archive with no checksum when it is told to..." >&2
archive_sum="$mirror/download/v$newer/ghul-cli-$rid.tar.gz.sha256"
mv "$archive_sum" "$archive_sum.away"
if out="$(GHUL_CLI_REQUIRE_CHECKSUM=1 sh "$repo_root/install.sh" --version "v$newer" --dir "$scratch/unchecked" 2>&1)"; then
    fail "expected an archive with no checksum to be refused, got: $out"
fi
grep -q "no published sha256" <<< "$out" || fail "expected the missing checksum to be named, got: $out"
[ ! -e "$scratch/unchecked" ] || fail "an archive with no checksum was installed"
mv "$archive_sum.away" "$archive_sum"

echo "update: in a project, its libraries move as far as their ranges allow..." >&2
latest "v$running"
release_library v1.1.0
release_library v2.0.0
out="$(cd "$scratch/project" && "$installed" update 2>&1)" || fail "'ghul update' in a project failed: $out"
grep -q "library updated 1.0.0 to 1.1.0; 2.0.0 is outside ^1.0.0" <<< "$out" || fail "expected the project's library to move to 1.1.0, got: $out"
latest "v$newer"

echo "update: an update installs the newer release..." >&2
out="$("$installed" update 2>"$scratch/update.err")" || fail "'ghul update' failed: $(cat "$scratch/update.err")"
[ -z "$out" ] || fail "'ghul update' wrote to stdout, which is kept for a script's output: $out"
"$installed" version | grep -q "ghul $newer" || fail "expected ghul $newer after the update, got: $("$installed" version)"

[ "$(ls -A "$root")" = "ghul" ] || fail "the install root holds more than ghul after the update: $(ls -A "$root")"

echo "update: all checks passed." >&2
