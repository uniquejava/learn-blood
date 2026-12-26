#!/bin/sh
set -eu
export PATH="$HOME/.blood/bin:$HOME/.local/blood:$PATH"
export PATH="$PATH:$HOME/.cargo/bin"
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "Usage: $0 [starter|solution]" >&2; exit 2 ;;
esac

tmp=$(mktemp -d "$PWD/.blood-timeout.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

cat > "$tmp/expected.txt" <<'EXPECTED'
race winner=from-backup
race_ok winner=from-backup
timeout status=timed_out clean=true
complete status=ok lines=3 clean=true
EXPECTED
(cd "$target" && blood run --release -- compare) > "$tmp/blood.txt"
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Mirrors.java
java -cp "$tmp" Mirrors > "$tmp/java.txt"
go run compare/mirrors.go > "$tmp/go.txt"
rustc --edition=2021 -O -C overflow-checks=yes compare/mirrors.rs -o "$tmp/mirrors"
"$tmp/mirrors" > "$tmp/rust.txt"
for lang in blood java go rust; do
    diff -u "$tmp/expected.txt" "$tmp/$lang.txt"
done
cat "$tmp/blood.txt"
echo "Blood, Java, Go and Rust outputs match."
