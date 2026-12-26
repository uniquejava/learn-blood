#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "用法：$0 [starter|solution]" >&2; exit 2 ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-lazy.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

(cd "$target" && blood run --release -- compare) > "$tmp/blood.txt"
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Lazy.java
java -Dfile.encoding=UTF-8 -cp "$tmp" Lazy > "$tmp/java.txt"
rustc --edition=2021 -O -C overflow-checks=yes compare/lazy.rs -o "$tmp/lazy"
"$tmp/lazy" > "$tmp/rust.txt"
node compare/lazy.mjs > "$tmp/js.txt"
for lang in java rust js; do
    diff -u "$tmp/blood.txt" "$tmp/$lang.txt"
done
cat "$tmp/blood.txt"
echo "Blood、Java、Rust 和 JavaScript 输出一致。"
