#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d "$PWD/.shipping.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/shop" "$tmp/plugin"
cp solution/main.blood "$tmp/shop/"
cd "$tmp"
echo 'Workspace { members: ["shop", "plugin"] }' > workspace.blood
echo 'Package { name: "lesson09" }' > shop/package.blood
echo 'Package { name: "plugin", deps: [Dep { name: "lesson09" }] }' > plugin/package.blood
cat > plugin/main.blood <<'BLOOD'
namespace plugin

pub layer Promotion: lesson09.Shipping {
    fn fee(_subtotal: u64) -> u64 { 1 }
}
BLOOD

blood check
sed 's/^pub service Shipping/@sealed\
pub service Shipping/' shop/main.blood > shop/sealed.tmp
mv shop/sealed.tmp shop/main.blood
if blood check --no-color > result 2>&1; then
    echo "Unexpectedly accepted Promotion" >&2
    exit 1
fi
cat result
grep -Fq 'privacy_violation: @sealed service' result
