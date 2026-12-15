#!/system/bin/sh
# 供 KernelSU WebUI 调用的小工具
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
PIDFILE="$DATA/mihomo.pid"
SUBURL_FILE="$DATA/sub_url.txt"
LIST_FILE="$DATA/sub_list.txt"
APPS_FILE="$DATA/tun_apps.txt"
API_HOST=${TGPROXY_API_HOST:-127.0.0.1}
API_PORT=${TGPROXY_API_PORT:-9095}

BB=${TGPROXY_BUSYBOX:-}
if [ -z "$BB" ]; then
    for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox; do
        if [ -x "$b" ]; then
            BB="$b"
            break
        fi
    done
fi

NC=""
for c in /system/bin/nc /system/xbin/nc; do
    if [ -x "$c" ]; then
        NC="$c"
        break
    fi
done
if [ -z "$NC" ]; then
    for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox; do
        if [ -x "$b" ]; then
            NC="$b nc"
            break
        fi
    done
fi
[ -n "$NC" ] || NC="nc"

mkdir -p "$DATA" 2>/dev/null
# 升级后首次使用时也清理旧内置订阅
[ -x "$MODDIR/legacy-clean.sh" ] && TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/legacy-clean.sh" >/dev/null 2>&1

kill_core() {
    # 杀掉本模块启动的所有 mihomo 实例（不只 PID 文件里的那一个），
    # 避免升级/切换后旧实例继续占着 7890/9095。
    for p in /proc/[0-9]*; do
        pid=${p#/proc/}
        [ -d "$p" ] || continue
        cmdline=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null)
        case "$cmdline" in
            *"$MODDIR/bin/mihomo"*|*"/tgproxy/bin/mihomo"*)
                kill "$pid" 2>/dev/null
                ;;
        esac
    done
    return 0
}

restart_service() {
    if [ -x "$MODDIR/service-ctl.sh" ]; then
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/service-ctl.sh" restart >/dev/null 2>&1
        return $?
    fi
    kill_core
    return 0
}

validate_url() {
    case "$1" in
        http://*|https://*) ;;
        *) return 1 ;;
    esac
    if printf '%s' "$1" | grep -q "[[:space:]'\"]"; then
        return 1
    fi
    if printf '%s' "$1" | grep -q '\\'; then
        return 1
    fi
    return 0
}

rebuild() {
    TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/build-config.sh" >/dev/null 2>&1
}

decode_b64() {
    if printf '%s' "$1" | base64 -d 2>/dev/null; then
        return 0
    fi
    if [ -x /data/adb/ksu/bin/busybox ]; then
        printf '%s' "$1" | /data/adb/ksu/bin/busybox base64 -d 2>/dev/null && return 0
    fi
    if [ -x /data/adb/magisk/busybox ]; then
        printf '%s' "$1" | /data/adb/magisk/busybox base64 -d 2>/dev/null && return 0
    fi
    return 1
}

list_has() {
    [ -f "$LIST_FILE" ] || return 1
    while IFS= read -r line; do
        [ "$line" = "$1" ] && return 0
    done < "$LIST_FILE"
    return 1
}

ensure_list() {
    mkdir -p "$DATA" 2>/dev/null
    [ -f "$LIST_FILE" ] || : > "$LIST_FILE" 2>/dev/null
    if [ -s "$SUBURL_FILE" ]; then
        active=$(cat "$SUBURL_FILE" 2>/dev/null)
        active=$(printf '%s' "$active" | tr -d '\r')
        if [ -n "$active" ] && ! list_has "$active"; then
            printf '%s\n' "$active" >> "$LIST_FILE"
        fi
    fi
}

cmd=${1:-}
case "$cmd" in
    get-sub)
        ensure_list
        cat "$SUBURL_FILE" 2>/dev/null
        ;;
    list-subs)
        ensure_list
        cat "$LIST_FILE" 2>/dev/null
        ;;
    add-sub)
        b64=${2:-}
        if [ -z "$b64" ]; then
            echo "missing url"
            exit 1
        fi
        URL=$(decode_b64 "$b64")
        URL=$(printf '%s' "$URL" | tr -d '\r\n')
        if ! validate_url "$URL"; then
            echo "invalid url"
            exit 1
        fi
        ensure_list
        if list_has "$URL"; then
            echo "exists"
        else
            printf '%s\n' "$URL" >> "$LIST_FILE"
            echo "ok"
        fi
        ;;
    del-sub)
        b64=${2:-}
        if [ -z "$b64" ]; then
            echo "missing url"
            exit 1
        fi
        URL=$(decode_b64 "$b64")
        URL=$(printf '%s' "$URL" | tr -d '\r\n')
        if [ -z "$URL" ]; then
            echo "invalid url"
            exit 1
        fi
        ensure_list
        active=$(cat "$SUBURL_FILE" 2>/dev/null)
        active=$(printf '%s' "$active" | tr -d '\r')
        if [ "$URL" = "$active" ]; then
            echo "active"
            exit 1
        fi
        tmp="$LIST_FILE.$$"
        : > "$tmp"
        found=0
        while IFS= read -r line; do
            if [ "$line" = "$URL" ]; then
                found=1
                continue
            fi
            [ -n "$line" ] && printf '%s\n' "$line" >> "$tmp"
        done < "$LIST_FILE"
        if [ "$found" = 1 ]; then
            mv -f "$tmp" "$LIST_FILE"
            echo "ok"
        else
            rm -f "$tmp"
            echo "missing"
            exit 1
        fi
        ;;
    set-sub)
        b64=${2:-}
        if [ -z "$b64" ]; then
            echo "missing url"
            exit 1
        fi
        URL=$(decode_b64 "$b64")
        URL=$(printf '%s' "$URL" | tr -d '\r\n')
        if ! validate_url "$URL"; then
            echo "invalid url"
            exit 1
        fi
        ensure_list
        if ! list_has "$URL"; then
            printf '%s\n' "$URL" >> "$LIST_FILE"
        fi
        printf '%s\n' "$URL" > "$SUBURL_FILE"
        if ! rebuild; then
            echo "config error"
            exit 1
        fi
        rm -f "$DATA/sub.yaml"
        restart_service
        echo "ok"
        ;;
    get-apps)
        cat "$APPS_FILE" 2>/dev/null
        ;;
    set-apps)
        b64=${2:-}
        tmp="$DATA/.apps.$$"
        valid="$DATA/.apps.valid.$$"
        backup="$DATA/.apps.prev.$$"
        if [ -z "$b64" ]; then
            : > "$tmp"
        else
            if ! decode_b64 "$b64" > "$tmp" 2>/dev/null; then
                rm -f "$tmp"
                echo "decode failed"
                exit 1
            fi
        fi
        : > "$valid"
        # base64 解出来的最后一行可能没有换行，补一个，避免 read 丢最后一行
        printf '\n' >> "$tmp"
        bad=0
        while IFS= read -r pkg; do
            pkg=$(printf '%s' "$pkg" | tr -d '\r')
            [ -n "$pkg" ] || continue
            case "$pkg" in
                *[!A-Za-z0-9._]*) bad=1; break ;;
            esac
            printf '%s\n' "$pkg" >> "$valid"
        done < "$tmp"
        rm -f "$tmp"
        if [ "$bad" = 1 ]; then
            rm -f "$valid"
            echo "invalid app"
            exit 1
        fi
        if [ -f "$APPS_FILE" ]; then
            cp -f "$APPS_FILE" "$backup" 2>/dev/null
        fi
        mv -f "$valid" "$APPS_FILE" || { rm -f "$valid" "$backup"; echo "write failed"; exit 1; }
        # 还没添加订阅时，仅保存名单；等有订阅后启动内核会自动带上
        if [ ! -s "$SUBURL_FILE" ]; then
            rm -f "$backup"
            echo "ok"
            exit 0
        fi
        if ! rebuild; then
            if [ -f "$backup" ]; then
                cp -f "$backup" "$APPS_FILE" 2>/dev/null
                rebuild
            fi
            rm -f "$backup"
            echo "config error"
            exit 1
        fi
        rm -f "$backup"
        restart_service
        echo "ok"
        ;;
    api)
        method=${2:-}
        path=${3:-}
        body64=${4:-}
        case "$method" in
            GET|PUT) ;;
            *) echo "bad method"; exit 1 ;;
        esac
        case "$path" in
            /*) ;;
            *) echo "bad path"; exit 1 ;;
        esac
        if [ "$method" = "GET" ]; then
            # GET 可能耗时较长（测速会等所有节点），优先用 busybox wget，
            # 它会等响应完整结束再退出，不会像 nc 那样因为 stdin EOF 提前断开。
            if [ -n "$BB" ]; then
                outfile="$DATA/.api.get.$$"
                "$BB" wget -q -O "$outfile" "http://$API_HOST:$API_PORT$path" 2>/dev/null
                if [ -s "$outfile" ]; then
                    cat "$outfile"
                    rm -f "$outfile"
                    exit 0
                fi
                rm -f "$outfile"
            fi
            printf 'GET %s HTTP/1.0\r\nHost: %s:%s\r\n\r\n' "$path" "$API_HOST" "$API_PORT" \
                | $NC -w 8 "$API_HOST" "$API_PORT" 2>/dev/null \
                | tr -d '\r' | sed '1,/^$/d'
            exit 0
        fi
        if [ -n "$body64" ]; then
            bodyfile="$DATA/.api.body.$$"
            if ! decode_b64 "$body64" > "$bodyfile" 2>/dev/null; then
                rm -f "$bodyfile"
                echo "HTTP/1.0 400 Bad Request"
                exit 0
            fi
            len=$(wc -c < "$bodyfile" | tr -d ' ')
            raw=$( { printf 'PUT %s HTTP/1.0\r\nHost: %s:%s\r\nContent-Type: application/json\r\nContent-Length: %s\r\n\r\n' "$path" "$API_HOST" "$API_PORT" "$len"; cat "$bodyfile"; } | $NC -w 8 "$API_HOST" "$API_PORT" 2>/dev/null )
            rm -f "$bodyfile"
        else
            raw=$( printf 'PUT %s HTTP/1.0\r\nHost: %s:%s\r\n\r\n' "$path" "$API_HOST" "$API_PORT" | $NC -w 8 "$API_HOST" "$API_PORT" 2>/dev/null )
        fi
        printf '%s' "$raw" | tr -d '\r' | sed -n '1p'
        exit 0
        ;;
    refresh)
        rm -f "$DATA/sub.yaml"
        restart_service
        echo "ok"
        ;;
    restart)
        restart_service
        echo "ok"
        ;;
    log)
        tail -n 80 "$DATA/core.log" 2>/dev/null
        ;;
    *)
        echo "unknown command"
        exit 1
        ;;
esac
