#!/bin/sh
set -eu
export PATH="$HOME/.blood/bin:$HOME/.local/blood:$PATH"
cd "$(dirname "$0")"
tmp=$(mktemp -d "$PWD/.blood-channel.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

check_pair() {
    printf '\n== %s · expected %s ==\n' "$1" "$2"
    mkdir "$tmp/$1"
    cp solution/package.blood "$tmp/$1/"
    cp "labs/$1.bad" "$tmp/$1/main.blood"
    if (cd "$tmp/$1" && blood check --no-color) >"$tmp/log" 2>&1; then
        echo "Bad example unexpectedly passed" >&2
        exit 1
    fi
    cat "$tmp/log"
    grep -Fq "rejected $2:" "$tmp/log"
    cp "labs/$1.fixed" "$tmp/$1/main.blood"
    (cd "$tmp/$1" && blood check && blood run)
    echo "Fixed example passed check and run."
}

case "${1:-all}" in
    channel) check_pair channel linear_not_consumed ;;
    sink) check_pair sink linear_not_consumed ;;
    all) check_pair channel linear_not_consumed; check_pair sink linear_not_consumed ;;
    *) echo "Usage: ./lab.sh [channel|sink]" >&2; exit 2 ;;
esac
