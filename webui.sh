#!/system/bin/sh
# 供 KernelSU WebUI 调用的小工具
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
PIDFILE="$DATA/sing-box.pid"
SUBURL_FILE="$DATA/sub_url.txt"
LIST_FILE="$DATA/sub_list.txt"
APPS_FILE="$DATA/tun_apps.txt"
SUB_UA_FILE="$DATA/sub_ua.txt"
NET_AUTO_FILE="$DATA/net_auto_restart"
HOTSPOT_FILE="$DATA/hotspot"
RULE_CN_FILE="$DATA/rule_cn_direct"
RULE_DIRECT_FILE="$DATA/rule_direct.txt"
RULE_PROXY_FILE="$DATA/rule_proxy.txt"
RULE_REJECT_FILE="$DATA/rule_reject.txt"
CN_DOMAINS_FILE="$DATA/cn-domains.txt"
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
ensure_cn_domains() { [ -s "$CN_DOMAINS_FILE" ] || cp "$MODDIR/cn-domains.txt" "$CN_DOMAINS_FILE" 2>/dev/null; }
ensure_cn_domains
# 升级后首次使用时也清理旧内置订阅
[ -x "$MODDIR/legacy-clean.sh" ] && TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/legacy-clean.sh" >/dev/null 2>&1

kill_core() {
    # 杀掉本模块启动的所有 sing-box 实例（不只 PID 文件里的那一个），
    # 避免升级/切换后旧实例继续占着 7890/9095。
    for p in /proc/[0-9]*; do
        pid=${p#/proc/}
        [ -d "$p" ] || continue
        cmdline=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null)
        case "$cmdline" in
            *"$MODDIR/bin/sing-box"*|*"/tgproxy/bin/sing-box"*)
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


sub_ua_default() {
    printf '%s' 'ClashMetaForAndroid/2.11.38'
}

sub_ua_read() {
    if [ -f "$SUB_UA_FILE" ]; then
        cat "$SUB_UA_FILE" 2>/dev/null
    else
        sub_ua_default
    fi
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


# ===== TikTok 地区 / 运营商 =====
RP_FILE="$DATA/tiktok.props"
TIKTOK_COUNTRY_FILE="$DATA/tiktok.country"
TIKTOK_PROFILES="$MODDIR/tiktok-profiles.txt"
TIKTOK_PKGS="com.ss.android.ugc.trill com.zhiliaoapp.musically com.ss.android.ugc.aweme"
TIKTOK_DEVICE_PROPS='ro.product.brand=US
ro.product.manufacturer=US
ro.product.model=SM-S928U
ro.product.device=SM-S928U
ro.product.name=SM-S928U
ro.build.product=SM-S928U
'

find_resetprop() {
    for p in /data/adb/ksu/bin/resetprop /data/adb/magisk/resetprop \
             /data/adb/ksu/bin/magisk /data/adb/magisk/magisk \
             /data/adb/ap/bin/resetprop; do
        if [ -x "$p" ]; then
            case "$p" in
                */magisk) echo "$p resetprop" ;;
                *) echo "$p" ;;
            esac
            return 0
        fi
    done
    return 1
}

# 写入属性：能 resetprop 就 resetprop -n，否则退回 setprop
set_prop_any() {
    key=$1; val=$2
    rp=$3
    if [ -n "$rp" ]; then
        $rp -n "$key" "$val" >/dev/null 2>&1 && return 0
        $rp "$key" "$val" >/dev/null 2>&1 && return 0
    fi
    setprop "$key" "$val" >/dev/null 2>&1
}

apply_tiktok_props() {
    [ -f "$RP_FILE" ] || return 0
    rp=$(find_resetprop || true)
    while IFS='=' read -r k v; do
        [ -n "$k" ] || continue
        case "$k" in
            persist.sys.timezone) continue ;;
            \#*) continue ;;
        esac
        set_prop_any "$k" "$v" "$rp" || true
    done < "$RP_FILE"
    return 0
}

cmd_tiktok_profiles() {
    [ -f "$TIKTOK_PROFILES" ] && cat "$TIKTOK_PROFILES"
}

cmd_tiktok_apply() {
    code=${1:-}
    case "$code" in
        ''|*[!a-z0-9]*) echo "invalid country"; return 1 ;;
    esac
    [ -f "$TIKTOK_PROFILES" ] || { echo "missing profiles"; return 1; }
    line=$(awk -F'|' -v c="$code" '$1==c {print; exit}' "$TIKTOK_PROFILES" 2>/dev/null)
    [ -n "$line" ] || { echo "unknown country"; return 1; }
    IFS='|' read -r pcode pname pcarrier pmcc plocale ptz <<EOF
$line
EOF
    [ -n "$pcode" ] || { echo "bad profile"; return 1; }
    lang=${plocale%%-*}
    region=${plocale##*-}
    tmp="$RP_FILE.$$"
    {
        printf '%s' "$TIKTOK_DEVICE_PROPS"
        printf 'ro.product.locale=%s\n' "$plocale"
        printf 'ro.product.locale.language=%s\n' "$lang"
        printf 'ro.product.locale.region=%s\n' "$region"
        printf 'persist.sys.locale=%s\n' "$plocale"
        printf 'persist.sys.language=%s\n' "$lang"
        printf 'persist.sys.country=%s\n' "$region"
        printf 'gsm.sim.operator.alpha=%s\n' "$pcarrier"
        printf 'gsm.sim.operator.numeric=%s\n' "$pmcc"
        printf 'gsm.operator.alpha=%s\n' "$pcarrier"
        printf 'gsm.operator.numeric=%s\n' "$pmcc"
        printf 'gsm.operator.iso-country=%s\n' "$pcode"
        printf 'gsm.sim.operator.iso-country=%s\n' "$pcode"
        printf 'gsm.current.phone-type=1\n'
        printf 'gsm.network.type=LTE\n'
        printf 'gsm.operator.isroaming=false\n'
    } > "$tmp" || { rm -f "$tmp"; echo "write failed"; return 1; }
    chmod 600 "$tmp" 2>/dev/null
    if ! mv -f "$tmp" "$RP_FILE"; then
        rm -f "$tmp"
        echo "write failed"
        return 1
    fi
    printf '%s' "$pcode" > "$TIKTOK_COUNTRY_FILE" 2>/dev/null
    apply_tiktok_props
    for pkg in $TIKTOK_PKGS; do
        am force-stop "$pkg" >/dev/null 2>&1
    done
    for pkg in $TIKTOK_PKGS; do
        if pm path "$pkg" >/dev/null 2>&1; then
            monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
            break
        fi
    done
    echo "ok"
}

# 开机时只恢复上次选中的属性，不重新打开 TikTok
cmd_tiktok_reapply() {
    [ -f "$RP_FILE" ] || return 0
    apply_tiktok_props
    echo "ok"
}

cmd_tiktok_restore() {
    rp=$(find_resetprop || true)
    if [ -f "$RP_FILE" ]; then
        while IFS='=' read -r k v; do
            [ -n "$k" ] || continue
            case "$k" in
                persist.sys.timezone) continue ;;
                \#*) continue ;;
            esac
            if [ -n "$rp" ]; then
                $rp -p --delete "$k" >/dev/null 2>&1 || $rp --delete "$k" >/dev/null 2>&1
            else
                setprop "$k" "" >/dev/null 2>&1
            fi
        done < "$RP_FILE"
        rm -f "$RP_FILE" 2>/dev/null
    fi
    rm -f "$TIKTOK_COUNTRY_FILE" 2>/dev/null
    for pkg in $TIKTOK_PKGS; do
        am force-stop "$pkg" >/dev/null 2>&1
    done
    echo "ok"
}

cmd_tiktok_timezone() {
    rp=$(find_resetprop || true)
    set_prop_any persist.sys.timezone Asia/Shanghai "$rp" || true
    echo "ok"
}

cmd_tiktok_status() {
    rp=$(find_resetprop || true)
    if [ -f "$RP_FILE" ]; then
        echo "applied=1"
    else
        echo "applied=0"
    fi
    if [ -n "$rp" ]; then
        echo "resetprop=1"
    else
        echo "resetprop=0"
    fi
    sel=$(cat "$TIKTOK_COUNTRY_FILE" 2>/dev/null)
    if [ -z "$sel" ] && [ -f "$RP_FILE" ]; then
        sel="us"
    fi
    echo "selected=$sel"
    echo "operator=$(getprop gsm.operator.alpha 2>/dev/null)"
    echo "country=$(getprop persist.sys.country 2>/dev/null)"
}

cmd=${1:-}

rule_valid() {
    case "$1" in
        ""|*[!A-Za-z0-9._:/-]*) return 1 ;;
    esac
    return 0
}

rule_match_list() {
    f="$1"; q="$2"
    [ -s "$f" ] || return 1
    while :; do
        if grep -Fxq "$q" "$f" 2>/dev/null; then return 0; fi
        case "$q" in
            *.*) q=${q#*.} ;;
            *) return 1 ;;
        esac
    done
}

rule_encode_file() {
    f="$1"
    [ -s "$f" ] || return 0
    if base64 "$f" 2>/dev/null; then return 0; fi
    if [ -n "$BB" ]; then "$BB" base64 "$f" 2>/dev/null && return 0; fi
    return 1
}

rule_write_list() {
    out="$1"; b64="$2"; tmp="$DATA/.rule.$$"; raw="$DATA/.rule.raw.$$"
    : > "$tmp"
    if [ -n "$b64" ]; then
        decode_b64 "$b64" > "$raw" 2>/dev/null || { rm -f "$tmp" "$raw"; return 1; }
        while IFS= read -r line; do
            line=$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -n "$line" ] || continue
            line=$(printf '%s' "$line" | sed 's/^+\.//;s/^\*\.//')
            rule_valid "$line" || { rm -f "$tmp" "$raw"; return 1; }
            printf '%s\n' "$line" >> "$tmp"
        done < "$raw"
    fi
    rm -f "$raw"
    mv -f "$tmp" "$out" || { rm -f "$tmp" "$raw"; return 1; }
    return 0
}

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
            if [ "$URL" = "$active" ]; then
                rm -f "$SUBURL_FILE" "$DATA/sub.yaml" "$DATA/sub.yaml.bak"
                restart_service
                echo "ok_active"
            else
                echo "ok"
            fi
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
        oldurl=$(cat "$SUBURL_FILE" 2>/dev/null)
        printf '%s\n' "$URL" > "$SUBURL_FILE"
        if ! rebuild; then
            echo "config error"
            exit 1
        fi
        if [ "$oldurl" != "$URL" ]; then
            rm -f "$DATA/sub.yaml"
        fi
        restart_service
        echo "ok"
        ;;

    get-rules)
        echo "cn_direct=$(cat "$RULE_CN_FILE" 2>/dev/null || echo 0)"
        echo "direct_b64=$(rule_encode_file "$RULE_DIRECT_FILE" | tr -d '\n')"
        echo "proxy_b64=$(rule_encode_file "$RULE_PROXY_FILE" | tr -d '\n')"
        echo "reject_b64=$(rule_encode_file "$RULE_REJECT_FILE" | tr -d '\n')"
        ;;
    set-rules)
        cn=${2:-0}; d=${3:-}; p=${4:-}; r=${5:-}
        [ "$cn" = "1" ] || cn=0
        rule_write_list "$RULE_DIRECT_FILE" "$d" || { echo "invalid direct rule"; exit 1; }
        rule_write_list "$RULE_PROXY_FILE" "$p" || { echo "invalid proxy rule"; exit 1; }
        rule_write_list "$RULE_REJECT_FILE" "$r" || { echo "invalid reject rule"; exit 1; }
        printf '%s' "$cn" > "$RULE_CN_FILE"
        if ! rebuild; then echo "config error"; exit 1; fi
        restart_service
        echo ok
        ;;
    rule-test)
        d=$(printf '%s' "${2:-}" | tr 'A-Z' 'a-z' | tr -d '\r')
        rule_valid "$d" || { echo invalid; exit 1; }
        if rule_match_list "$RULE_REJECT_FILE" "$d"; then echo reject; exit 0; fi
        if rule_match_list "$RULE_DIRECT_FILE" "$d"; then echo direct; exit 0; fi
        if rule_match_list "$RULE_PROXY_FILE" "$d"; then echo proxy; exit 0; fi
        if [ "$(cat "$RULE_CN_FILE" 2>/dev/null)" = "1" ]; then
            case "$d" in *.cn|cn) echo direct; exit 0 ;; esac
            if rule_match_list "$CN_DOMAINS_FILE" "$d"; then echo direct; exit 0; fi
        fi
        echo proxy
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
    get-flags)
        v=$(cat "$NET_AUTO_FILE" 2>/dev/null)
        case "$v" in 0) echo "net_auto=0" ;; *) echo "net_auto=1" ;; esac
        v=$(cat "$HOTSPOT_FILE" 2>/dev/null)
        [ "$v" = "1" ] && echo "hotspot=1" || echo "hotspot=0"
        ;;
    set-net-auto)
        v=${2:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        printf '%s' "$v" > "$NET_AUTO_FILE"
        echo "ok"
        ;;
    set-hotspot)
        v=${2:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        old=$(cat "$HOTSPOT_FILE" 2>/dev/null)
        printf '%s' "$v" > "$HOTSPOT_FILE"
        if [ -s "$SUBURL_FILE" ]; then
            if ! rebuild; then
                printf '%s' "$old" > "$HOTSPOT_FILE"
                echo "config error"
                exit 1
            fi
            restart_service
        fi
        echo "ok"
        ;;
    lan-info)
        ip -4 addr show 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | grep -E '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' | sort -u | sed 's/$/:7890/'
        ;;
    get-sub-ua)
        sub_ua_read
        ;;
    set-sub-ua)
        b64=${2:-}
        if [ -z "$b64" ]; then
            echo "missing ua"
            exit 1
        fi
        ua=$(decode_b64 "$b64")
        ua=$(printf '%s' "$ua" | tr -d '\r\n')
        if [ -z "$ua" ]; then
            echo "empty ua"
            exit 1
        fi
        if [ "${#ua}" -gt 300 ]; then
            echo "ua too long"
            exit 1
        fi
        case "$ua" in
            *"'"*|*'"'*|*\\*) echo "invalid ua"; exit 1 ;;
        esac
        printf '%s' "$ua" > "$SUB_UA_FILE"
        if [ -s "$SUBURL_FILE" ]; then
            if ! rebuild; then
                echo "config error"
                exit 1
            fi
            restart_service
        fi
        echo "ok"
        ;;
    sub-error)
        grep -E 'sub pull error|initial proxy provider sub error|proxy provider.*error|403 Forbidden|404 Not Found' "$DATA/core.log" 2>/dev/null | tail -n 5
        ;;
    tiktok-apply) cmd_tiktok_apply "${2:-}"; exit $? ;;
    tiktok-reapply) cmd_tiktok_reapply; exit $? ;;
    tiktok-restore) cmd_tiktok_restore; exit $? ;;
    tiktok-status) cmd_tiktok_status; exit $? ;;
    tiktok-profiles) cmd_tiktok_profiles ;;
    tiktok-timezone) cmd_tiktok_timezone; exit $? ;;
    *)
        echo "unknown command"
        exit 1
        ;;
esac
