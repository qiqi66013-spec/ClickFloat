#!/system/bin/sh
# v2.5: 移除旧版本内置在模块里的那条订阅链接（由 cleanup-data 在安装/更新清理阶段调用）。
# 只按 SHA-256 匹配删除这一条；用户自己添加的其他订阅会保留；不写任何残留标记文件。
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
HASHFILE="$MODDIR/legacy-default.sha256"

mkdir -p "$DATA" 2>/dev/null

LEGACY=$(cat "$HASHFILE" 2>/dev/null | tr -d '\r\n')
[ -n "$LEGACY" ] || exit 0

if command -v sha256sum >/dev/null 2>&1; then
    SHA="sha256sum"
elif [ -x /data/adb/ksu/bin/busybox ]; then
    SHA="/data/adb/ksu/bin/busybox sha256sum"
elif [ -x /data/adb/magisk/busybox ]; then
    SHA="/data/adb/magisk/busybox sha256sum"
else
    exit 0
fi

hash_of() {
    h=$(printf '%s' "$1" | $SHA 2>/dev/null)
    printf '%s' "${h%% *}"
}

# 当前订阅
if [ -s "$DATA/sub_url.txt" ]; then
    active=$(cat "$DATA/sub_url.txt" 2>/dev/null | tr -d '\r\n')
    if [ "$(hash_of "$active")" = "$LEGACY" ]; then
        rm -f "$DATA/sub_url.txt" "$DATA/sub.yaml" "$DATA/config.yaml" "$DATA/config.yaml.tmp"
    fi
fi

# 旧版保存的上一个订阅（现已不再使用）
if [ -s "$DATA/sub_url.prev" ]; then
    prev=$(cat "$DATA/sub_url.prev" 2>/dev/null | tr -d '\r\n')
    if [ "$(hash_of "$prev")" = "$LEGACY" ]; then
        rm -f "$DATA/sub_url.prev"
    fi
fi

# 订阅列表
if [ -f "$DATA/sub_list.txt" ]; then
    tmp="$DATA/.sub_list.$$"
    : > "$tmp"
    changed=0
    while IFS= read -r line || [ -n "$line" ]; do
        line=$(printf '%s' "$line" | tr -d '\r')
        [ -n "$line" ] || continue
        if [ "$(hash_of "$line")" = "$LEGACY" ]; then
            changed=1
            continue
        fi
        printf '%s\n' "$line" >> "$tmp"
    done < "$DATA/sub_list.txt"
    if [ "$changed" = "1" ]; then
        mv -f "$tmp" "$DATA/sub_list.txt" 2>/dev/null
    else
        rm -f "$tmp" 2>/dev/null
    fi
fi

exit 0
