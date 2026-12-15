#!/system/bin/sh
# 根据 sub_url.txt 生成 /data/adb/tgproxy/config.yaml
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
TEMPLATE="$MODDIR/config.template.yaml"
SUBURL_FILE="$DATA/sub_url.txt"
APPS_FILE="$DATA/tun_apps.txt"
CFG="$DATA/config.yaml"

mkdir -p "$DATA" || exit 1

if [ ! -s "$SUBURL_FILE" ]; then
    echo "no subscription url" >&2
    exit 1
fi

URL=$(cat "$SUBURL_FILE" 2>/dev/null)
URL=$(printf '%s' "$URL" | tr -d '\r')

case "$URL" in
    http://*|https://*) ;;
    *) echo "invalid subscription url" >&2; exit 1 ;;
esac
if printf '%s' "$URL" | grep -q "[[:space:]'\"]"; then
    echo "invalid subscription url" >&2
    exit 1
fi
if printf '%s' "$URL" | grep -q '\\'; then
    echo "invalid subscription url" >&2
    exit 1
fi

ESC=$(printf '%s' "$URL" | sed 's/[\\&|]/\\&/g') || exit 1
TMP="$CFG.tmp"
if ! sed "s|__SUB_URL__|$ESC|g" "$TEMPLATE" > "$TMP"; then
    rm -f "$TMP"
    echo "build config failed" >&2
    exit 1
fi
# 勾选了应用就追加 root TUN 段，只路由这些应用的流量
if [ -s "$APPS_FILE" ]; then
    LIST_TMP="$DATA/.tun_packages.$$"
    : > "$LIST_TMP"
    while IFS= read -r pkg; do
        pkg=$(printf '%s' "$pkg" | tr -d '\r')
        [ -n "$pkg" ] || continue
        case "$pkg" in
            *[!A-Za-z0-9._]*) continue ;;
        esac
        printf '    - %s\n' "$pkg" >> "$LIST_TMP"
    done < "$APPS_FILE"
    if [ -s "$LIST_TMP" ]; then
        {
            printf '\ntun:\n'
            printf '  enable: true\n'
            printf '  stack: gvisor\n'
            printf '  auto-route: true\n'
            printf '  auto-detect-interface: true\n'
            printf '  dns-hijack:\n'
            printf '    - any:53\n'
            printf '    - tcp://any:53\n'
            printf '  strict-route: true\n'
            printf '  include-android-user:\n'
            printf '    - 0\n'
            printf '  include-package:\n'
            cat "$LIST_TMP"
        } >> "$TMP"
    fi
    rm -f "$LIST_TMP"
fi

if ! mv -f "$TMP" "$CFG"; then
    rm -f "$TMP"
    echo "write config failed" >&2
    exit 1
fi
