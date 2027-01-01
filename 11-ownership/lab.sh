#!/bin/sh
# 每道题独立检查，普通的 b test 不加载 .bad 或 .fixed 文件。
set -eu
cd "$(dirname "$0")"
root=$PWD
tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-lab.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

check_pair() (
    topic=$1
    expected=$2
    dir="$tmp/$topic"
    mkdir "$dir"
    cp "$root/starter/package.blood" "$dir/"
    cd "$dir"
    printf '\n== %s · 预期 %s ==\n' "$topic" "$expected"
    cp "$root/labs/$topic.bad" main.blood
    if blood check --no-color >diagnostic.txt 2>&1; then
        echo "错误版意外通过，请检查 .bad 文件。" >&2
        exit 1
    fi
    cat diagnostic.txt
    if ! grep -Fq "rejected $expected:" diagnostic.txt; then
        echo "没有得到预期诊断，请检查工具链版本与上面的错误。" >&2
        exit 1
    fi
    cp "$root/labs/$topic.fixed" main.blood
    blood check
    blood run
    echo "修正版已通过检查并运行。"
)

case "${1:-all}" in
    all) topics="1 2 3 4 5 6 7" ;;
    [1-7]) topics=$1 ;;
    *) echo "用法：./lab.sh [1-7|all]" >&2; exit 2 ;;
esac
for n in $topics; do
    case "$n" in
        1) check_pair 01-read cannot_mutate_immutable_borrow ;;
        2) check_pair 02-move use_after_move ;;
        3) check_pair 03-key convention_mismatch ;;
        4) check_pair 04-view live_view ;;
        5) check_pair 05-escape view_escapes ;;
        6) check_pair 06-copy invalid_copy ;;
        7) check_pair 07-rebind live_view ;;
    esac
done
