#!/bin/sh
set -eu
export PATH="$HOME/.blood/bin:$HOME/.local/blood:$PATH"
cd "$(dirname "$0")"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-pool.XXXXXX")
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
    task_join|all) check_pair task_join linear_not_consumed ;;
    *) echo "用法：./lab.sh [task_join]" >&2; exit 2 ;;
esac
