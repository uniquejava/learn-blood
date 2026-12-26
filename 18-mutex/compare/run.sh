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

tmp=$(mktemp -d "$PWD/.blood-ledger.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

cat > "$tmp/expected.txt" <<'EXPECTED'
mutex_two succeeded=1 rejected=1 balance=20 entries=1
actor_two succeeded=1 rejected=1 balance=20 entries=1
mutex_ten succeeded=5 rejected=5 balance=0 entries=5
actor_ten succeeded=5 rejected=5 balance=0 entries=5
EXPECTED
(cd "$target" && blood run --release -- compare) > "$tmp/blood.txt"
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Ledger.java
java -cp "$tmp" Ledger > "$tmp/java.txt"
go run compare/ledger.go > "$tmp/go.txt"
rustc --edition=2021 -O -C overflow-checks=yes compare/ledger.rs -o "$tmp/ledger"
"$tmp/ledger" > "$tmp/rust.txt"
for lang in blood java go rust; do
    diff -u "$tmp/expected.txt" "$tmp/$lang.txt"
done
cat "$tmp/blood.txt"
echo "Blood, Java, Go and Rust outputs match."
