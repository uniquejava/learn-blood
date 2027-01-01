#!/bin/sh
set -eu
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$HOME/.local/blood:$PATH"
blood --version

printf '\n== 参考实现 ==\n'
blood test
blood check
blood lint

for lesson in [0-9][0-9]-*; do
    printf '\n== %s/solution ==\n' "$lesson"
    (
        cd "$lesson/solution"
        blood build
        rm -f lesson[0-9][0-9]
    )

    printf '\n== %s/starter ==\n' "$lesson"
    (
        cd "$lesson/starter"
        case "$lesson" in
            03-config) test -f config.json ;;
            05-client|06-api|07-sqlite|08-download|16-io-concurrency|21-verify) test -f package.lock ;;
            20-bookstore) test -f package.lock && test -f catalog.json ;;
        esac
        blood check
        blood test --list
    )

    if [ "$lesson" = 22-ffi ]; then
        "$lesson/run.sh" solution
    fi
    if [ -f "$lesson/lab.sh" ]; then
        "$lesson/lab.sh"
    fi
    if [ -f "$lesson/compare/run.sh" ]; then
        sh -n "$lesson/compare/run.sh"
        if [ "${VERIFY_COMPARE:-0}" = 1 ]; then
            "$lesson/compare/run.sh" solution
        fi
    fi
done
