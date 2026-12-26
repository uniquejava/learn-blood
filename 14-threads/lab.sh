#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-threads.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

check_pair() {
    printf '\n== %s · 预期 %s ==\n' "$1" "$2"
    mkdir "$tmp/$1"
    cp solution/package.blood "$tmp/$1/"
    cp "labs/$1.bad" "$tmp/$1/main.blood"
    if (cd "$tmp/$1" && blood check --no-color) >"$tmp/log" 2>&1; then
        echo "错误版意外通过" >&2
        exit 1
    fi
    cat "$tmp/log"
    grep -Fq "rejected $2:" "$tmp/log"
    cp "labs/$1.fixed" "$tmp/$1/main.blood"
    (cd "$tmp/$1" && blood check && blood run)
    echo "修正版已通过检查和运行。"
}

case "${1:-all}" in
    join) check_pair join linear_not_consumed ;;
    move) check_pair move use_after_move ;;
    all) check_pair join linear_not_consumed; check_pair move use_after_move ;;
    *) echo "用法：./lab.sh [join|move]" >&2; exit 2 ;;
esac
