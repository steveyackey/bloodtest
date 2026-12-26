#!/bin/sh
# Installs bloodtest, or puts a newer one in its place:
#
#     curl -fsSL https://raw.githubusercontent.com/steveyackey/bloodtest/main/install.sh | sh
#
# BLOODTEST_DIR: the folder it goes to, ~/.local/bin unless said. BLOODTEST_VERSION: such as 0.2.0,
# the newest unless said. It changes nothing else, and needs curl or a copy of the release.
set -eu
repo=https://github.com/steveyackey/bloodtest/releases
fail() { echo "bloodtest: $1" >&2; exit 1; }
main() {
    case "$(uname -s) $(uname -m)" in
        "Darwin arm64") host=macos-arm64 ;;
        "Linux x86_64") host=linux-x86_64 ;;
        "Linux aarch64" | "Linux arm64") host=linux-arm64 ;;
        *) fail "there is no program for $(uname -s) on $(uname -m)" ;;
    esac
    command -v curl > /dev/null || fail "curl is needed"
    version=${BLOODTEST_VERSION:-}
    # Where a test has put the files of a release.
    from=${BLOODTEST_FROM:-}
    if [ -z "$version" ] && [ -z "$from" ]; then
        version=$(curl -fsSL -o /dev/null -w '%{url_effective}' "$repo/latest") || fail "cannot reach $repo"
        version=${version##*/}
    fi
    version=${version#v}
    have=${BLOODTEST_HAVE:-}
    if [ -n "$have" ] && [ "$(printf '%s\n' "$version" "$have" | sort -V | tail -n 1)" = "$have" ]; then echo "bloodtest $have is the newest"; return; fi
    if [ -n "${BLOODTEST_CHECK:-}" ]; then echo "bloodtest $version is there: bloodtest update"; return; fi
    from=${from:-$repo/download/v$version}
    dir=${BLOODTEST_DIR:-$HOME/.local/bin}
    mkdir -p "$dir" || fail "cannot make $dir"
    # Beside its place, so that it can be moved there in one step.
    work=$(mktemp -d "$dir/.bloodtest.XXXXXX") || fail "cannot write to $dir"
    trap 'rm -rf "$work"' EXIT
    file=bloodtest-$host.tar.gz
    curl -fsSL "$from/$file" -o "$work/$file" || fail "cannot fetch $from/$file"
    curl -fsSL "$from/SHA256SUMS" -o "$work/all" || fail "cannot fetch $from/SHA256SUMS"
    grep "  $file\$" "$work/all" > "$work/sum" || fail "SHA256SUMS does not name $file"
    if command -v sha256sum > /dev/null; then check="sha256sum -c"; else check="shasum -a 256 -c"; fi
    (cd "$work" && $check sum > /dev/null 2>&1) || fail "$file is not what SHA256SUMS says, so nothing was changed"
    tar -xzf "$work/$file" -C "$work" bloodtest
    said=$("$work/bloodtest" --version) || fail "it does not run here, so nothing was changed"
    mv -f "$work/bloodtest" "$dir/bloodtest"
    echo "$said is in $dir"
    command -v git > /dev/null || echo "It needs git, which is not here."
    case ":$PATH:" in *":$dir:"*) ;; *) echo "That folder is not in PATH yet: export PATH=\"$dir:\$PATH\"" ;; esac
}
main
