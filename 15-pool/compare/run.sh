#!/bin/sh
set -eu
export PATH="$HOME/.blood/bin:$HOME/.local/blood:$PATH"
export PATH="$PATH:$HOME/.cargo/bin"
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "用法：$0 [starter|solution]" >&2; exit 2 ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-pool.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

(cd "$target" && blood run --release -- compare) > "$tmp/blood.txt"
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Pool.java
java -cp "$tmp" Pool > "$tmp/java.txt"
rustc --edition=2021 -O -C overflow-checks=yes compare/pool.rs -o "$tmp/pool"
"$tmp/pool" > "$tmp/rust.txt"
for lang in java rust; do
    diff -u "$tmp/blood.txt" "$tmp/$lang.txt"
done
cat "$tmp/blood.txt"
echo "Blood、Java 和 Rust 输出一致。"
