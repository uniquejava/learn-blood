#!/bin/sh
set -eu
cd "$(dirname "$0")"
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "Usage: ./run.sh [starter|solution]" >&2; exit 2 ;;
esac
case "$(uname -s)" in
    Darwin) ext=dylib; rpath='@loader_path' ;;
    Linux) ext=so; rpath='$ORIGIN' ;;
    *) echo "This checkout example needs macOS or Linux." >&2; exit 2 ;;
esac

tmp=$(mktemp -d "$PWD/.checkout.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
cat > "$tmp/expected" <<'END'
书款 0 元，实付 0 元
书款 99 元，实付 105 元
书款 100 元，实付 100 元
END
(cd "$target" && blood run --release) > "$tmp/blood.txt"
diff -u "$tmp/expected" "$tmp/blood.txt"

for kind in staticlib cdylib; do
    case "$kind" in
        staticlib) lib="$tmp/libcheckout.a" ;;
        cdylib) lib="$tmp/libcheckout.$ext" ;;
    esac
    (cd "$target" && blood build lesson22 --release --emit "$kind" \
        --emit-header "$tmp/checkout.h" -o "$lib")
    "${BLOOD_CC:-clang}" -std=c11 -Wall -Wextra -Werror -I"$tmp" checkout.c \
        "$lib" "-Wl,-rpath,$rpath" -lm -lpthread -ldl -o "$tmp/register"
    "$tmp/register" > "$tmp/$kind.txt"
    diff -u "$tmp/expected" "$tmp/$kind.txt"
done
if [ "${VERIFY_DART:-0}" = 1 ]; then
    dart checkout.dart "$lib" > "$tmp/dart.txt"
    diff -u "$tmp/expected" "$tmp/dart.txt"
fi
cat "$tmp/blood.txt"
