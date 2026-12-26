#!/bin/sh
set -eu
export PATH="$HOME/.blood/bin:$HOME/.local/blood:$PATH"
cd "$(dirname "$0")/.."
target=${1:-solution}
case "$target" in
    starter|solution) ;;
    *) echo "Usage: $0 [starter|solution]" >&2; exit 2 ;;
esac

tmp=$(mktemp -d "$PWD/.blood-pipeline.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

cat > "$tmp/expected.txt" <<'EXPECTED'
probe accepted=2 overflow=3
pipeline total=12 workers=2 cap=2 written=12 bounded=true
EXPECTED
(cd "$target" && blood run --release -- compare) > "$tmp/blood.txt"
javac --release 17 -encoding UTF-8 -d "$tmp" compare/Pipeline.java
java -cp "$tmp" Pipeline > "$tmp/java.txt"
go run compare/pipeline.go > "$tmp/go.txt"
rustc --edition=2021 -O -C overflow-checks=yes compare/pipeline.rs -o "$tmp/pipeline"
"$tmp/pipeline" > "$tmp/rust.txt"
for lang in blood java go rust; do
    diff -u "$tmp/expected.txt" "$tmp/$lang.txt"
done
cat "$tmp/blood.txt"
echo "Blood, Java, Go and Rust outputs match."
