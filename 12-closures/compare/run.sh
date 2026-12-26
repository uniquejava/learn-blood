#!/bin/sh
# 对比最终结果，并显示相同操作的实际调用顺序。
set -eu
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "用法：$0 [starter|solution]" >&2; exit 2 ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-closures.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

(cd "$target" && blood build -o "$tmp/scores-blood")
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Scores.java
rustc --edition=2021 compare/scores.rs -o "$tmp/scores-rust"
"$tmp/scores-blood" > "$tmp/blood.txt"
java -Dfile.encoding=UTF-8 -cp "$tmp" Scores > "$tmp/java.txt"
"$tmp/scores-rust" > "$tmp/rust.txt"
diff -u "$tmp/blood.txt" "$tmp/java.txt"
diff -u "$tmp/blood.txt" "$tmp/rust.txt"
echo "三份成绩报告一致"
cat "$tmp/blood.txt"
printf '\nBlood   '
"$tmp/scores-blood" trace
printf 'Java    '
java -cp "$tmp" Scores trace
printf 'Rust    '
"$tmp/scores-rust" trace
