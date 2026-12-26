#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "用法：$0 [starter|solution]" >&2; exit 2 ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-grades.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

(cd "$target" && blood run --release -- compare) > "$tmp/blood.txt"
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Grades.java
java -cp "$tmp" Grades > "$tmp/java.txt"
rustc --edition=2021 -O -C overflow-checks=yes compare/grades.rs -o "$tmp/grades"
"$tmp/grades" > "$tmp/rust.txt"
for lang in java rust; do
    diff -u "$tmp/blood.txt" "$tmp/$lang.txt"
done
cat "$tmp/blood.txt"
echo "Blood、Java 和 Rust 输出一致。"
