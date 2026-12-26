#!/bin/sh
# 可选对照实验，要求 JDK 17+ 和 Rust 2021 或更新版本。
set -eu
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "用法：$0 [starter|solution]" >&2; exit 2 ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-compare.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

(cd "$target" && blood run) > "$tmp/blood.txt"
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Grades.java
java -ea -Dfile.encoding=UTF-8 -cp "$tmp" Grades > "$tmp/java.txt"
rustc --edition=2021 compare/grades.rs -o "$tmp/grades"
"$tmp/grades" > "$tmp/rust.txt"
diff -u "$tmp/blood.txt" "$tmp/java.txt"
diff -u "$tmp/blood.txt" "$tmp/rust.txt"
cat "$tmp/blood.txt"
echo "Blood、Java 和 Rust 的标准输出一致。"
