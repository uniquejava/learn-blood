#!/bin/sh
# 切换到脚本所在目录，避免误用外部项目的 package.blood。
set -eu
cd "$(dirname "$0")"
for lesson in [0-9][0-9]-*; do
    printf '\n== %s ==\n' "$lesson"
    (
        cd "$lesson"
        blood test
        blood check
        for file in *.blood; do
            if [ "$file" != package.blood ]; then blood lint "$file"; fi
        done
        blood build
    )
done
