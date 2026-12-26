#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "Usage: $0 [starter|solution]" >&2; exit 2 ;;
esac

export PATH="$HOME/.blood/bin:$HOME/.local/blood:$PATH"
if ! command -v rustc >/dev/null 2>&1; then
    export PATH="$PATH:$HOME/.cargo/bin"
fi

tmp=$(mktemp -d compare/.fetch.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

(cd "$target" && blood run --release -- compare) > "$tmp/blood.txt"
javac --release 21 -encoding UTF-8 -d "$tmp" compare/VirtualFetch.java
java -cp "$tmp" VirtualFetch > "$tmp/java.txt"
go run compare/goroutine_fetch.go > "$tmp/go.txt"
rustc --edition=2021 -O compare/std_fetch.rs -o "$tmp/std_fetch"
"$tmp/std_fetch" > "$tmp/rust.txt"
for lang in java go rust; do
    diff -u "$tmp/blood.txt" "$tmp/$lang.txt"
done
cat "$tmp/blood.txt"
echo "Blood, Java, Go and Rust outputs match."
