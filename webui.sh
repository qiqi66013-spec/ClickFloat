#!/system/bin/sh
# 供 KernelSU WebUI 调用的小工具
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

# ColorOS 等系统会冻结后台应用的整个 cgroup。通过 KernelSU WebUI 点“重启代理”时，
# 新进程会继承 KernelSU 应用的 cgroup（/apps/uid_xxxx），离开 WebUI 几秒后连同
# mihomo 一起被冻结（API/TUN 卡死、代理断网）。这里先把自己移到根 cgroup，
# 后面拉起的 service.sh / watcher / mihomo 都会继承根 cgroup，不再被冻结。

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
PIDFILE="$DATA/mihomo.pid"
SUBURL_FILE="$DATA/sub_url.txt"
LIST_FILE="$DATA/sub_list.txt"
SUB_NAMES_FILE="$DATA/sub_names.txt"
APPS_FILE="$DATA/tun_apps.txt"
ALL_APPS_FILE="$DATA/all_apps.txt"
SUB_UA_FILE="$DATA/sub_ua.txt"
NET_AUTO_FILE="$DATA/net_auto_restart"
HOTSPOT_FILE="$DATA/hotspot"
RULE_CN_FILE="$DATA/rule_cn_direct"
RULE_DIRECT_FILE="$DATA/rule_direct.txt"
RULE_PROXY_FILE="$DATA/rule_proxy.txt"
RULE_REJECT_FILE="$DATA/rule_reject.txt"
AUTO_SUB_FILE="$DATA/auto_sub_switch"
AUTO_UPDATE_FILE="$DATA/auto_update"
IPV6_FILE="$DATA/ipv6_enable"
AD_BLOCK_FILE="$DATA/ad_block"
TOLERANCE_FILE="$DATA/tolerance"
POWER_SAVE_FILE="$DATA/power_save_speed"
NEW_APP_POLICY_FILE="$DATA/new_app_policy"
UPDATE_STATUS_FILE="$DATA/auto_update_status"
UPDATE_RESULT_FILE="$DATA/auto_update_result.txt"
PROXY_ENABLED_FILE="$DATA/proxy_enabled"
SWITCH_RESULT_FILE="$DATA/switch_result.txt"
SUB_ERROR_MARK="$DATA/sub_error_mark"
CFG="$DATA/config.yaml"
CN_DOMAINS_FILE="$DATA/cn-domains.txt"
APP_PROXY_FILE="$DATA/app_proxy.txt"
APP_DIRECT_FILE="$DATA/app_direct.txt"
RULE_APPS_FILE="$DATA/rule_apps.txt"
API_HOST=${TGPROXY_API_HOST:-127.0.0.1}
API_PORT=${TGPROXY_API_PORT:-9095}

EVENTS_LOG="$DATA/events.log"
evt_log() { # $1=事件类型 $2=说明
    printf '%s|%s|%s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$1" "$2" >> "$EVENTS_LOG" 2>/dev/null
    evn=$(wc -l < "$EVENTS_LOG" 2>/dev/null | tr -dc '0-9')
    if [ -n "$evn" ] && [ "$evn" -gt 500 ]; then
        tail -n 300 "$EVENTS_LOG" > "$EVENTS_LOG.tmp.$$" 2>/dev/null && mv -f "$EVENTS_LOG.tmp.$$" "$EVENTS_LOG" 2>/dev/null
    fi
}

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
# 旧内置订阅清理已并入 cleanup-data.sh（安装/更新时执行），启动/打开页面不再生成标记文件

pgrep_f() {
    for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox; do
        if [ -x "$b" ]; then
            "$b" pgrep -f "$1" 2>/dev/null
            return $?
        fi
    done
    if command -v pgrep >/dev/null 2>&1; then
        pgrep -f "$1" 2>/dev/null
        return $?
    fi
    return 1
}

kill_core() {
    # 杀掉本模块启动的所有 mihomo / sing-box 实例（切换版本或更新后不能留下旧内核）
    pids=$(pgrep_f "$MODDIR/bin/mihomo"; pgrep_f "/tgproxy/bin/mihomo"; pgrep_f "$MODDIR/bin/sing-box"; pgrep_f "/tgproxy/bin/sing-box")
    if [ -n "$pids" ]; then
        for p in $pids; do
            [ -n "$p" ] && kill "$p" 2>/dev/null
        done
    fi
    for pf in "$DATA/mihomo.pid" "$DATA/sing-box.pid"; do
        [ -f "$pf" ] || continue
        pid=$(tr -dc '0-9' < "$pf" 2>/dev/null)
        [ -n "$pid" ] && [ -d "/proc/$pid" ] || continue
        cmdline=$(timeout 1 dd if="/proc/$pid/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
        case "$cmdline" in
            *tgproxy/bin/mihomo*|*tgproxy/bin/sing-box*) kill "$pid" 2>/dev/null ;;
        esac
    done
    return 0
}

restart_service() {
    if [ -f "$MODDIR/service-ctl.sh" ]; then
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/service-ctl.sh" restart >/dev/null 2>&1
        return $?
    fi
    kill_core
    return 0
}

restart_service_bg() {
    if [ -f "$MODDIR/service-ctl.sh" ]; then
        if command -v setsid >/dev/null 2>&1; then
            setsid sh "$MODDIR/service-ctl.sh" restart </dev/null >/dev/null 2>&1 &
        else
            sh "$MODDIR/service-ctl.sh" restart </dev/null >/dev/null 2>&1 &
        fi
        return 0
    fi
    restart_service >/dev/null 2>&1 &
    return 0
}

proxy_enabled_state() {
    pv=$(cat "$PROXY_ENABLED_FILE" 2>/dev/null | tr -dc '0-9')
    case "$pv" in 0) echo 0 ;; *) echo 1 ;; esac
}

proxy_core_pid() {
    pp=""
    if [ -s "$PIDFILE" ]; then pp=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null); fi
    if [ -n "$pp" ] && [ -d "/proc/$pp" ]; then
        pcmd=$(tr '\0' ' ' < "/proc/$pp/cmdline" 2>/dev/null)
        case "$pcmd" in
            *tgproxy/bin/mihomo*|*tgproxy/bin/sing-box*) echo "$pp"; return 0 ;;
        esac
    fi
    return 1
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

current_channel() {
    if grep -q '^name=.*eBPF' "$MODDIR/module.prop" 2>/dev/null; then
        echo ebpf
    elif [ -x "$MODDIR/bin/sing-box" ] && [ ! -x "$MODDIR/bin/mihomo" ]; then
        echo ebpf
    else
        echo normal
    fi
}

current_version() {
    v=$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | head -1 | cut -d= -f2 | tr -d '\r')
    echo "${v:-0.0.0}"
}
ver_gt() {
    awk -v a="$1" -v b="$2" 'BEGIN{
        na=split(a,A,"."); nb=split(b,B,"."); n=(na>nb?na:nb);
        for(i=1;i<=n;i++){x=(i<=na?A[i]:0)+0; y=(i<=nb?B[i]:0)+0; if(x>y) exit 0; if(x<y) exit 1}
        exit 1
    }'
}
# 通过本地 mihomo 的 HTTP 代理 CONNECT 隧道 + ssl_client 取 HTTPS 资源。
# （busybox wget 的 HTTPS 走 http_proxy 会把请求发成绝对 URI，被 mihomo 回 502）
proxy_fetch() {
    pf_url="$1"; pf_out="$2"; pf_to="${3:-120}"
    case "$pf_to" in ''|*[!0-9]*) pf_to=120 ;; esac
    pf_rd=10; [ "$pf_to" -lt 10 ] && pf_rd="$pf_to"
    pf_tmp="$DATA/.pfetch.$$"
    mkdir -p "$pf_tmp" || return 1
    pf_cr=$(printf '\r')
    pf_n=0
    while [ "$pf_n" -lt 5 ]; do
        pf_n=$((pf_n + 1))
        case "$pf_url" in
            https://*) pf_rest=${pf_url#https://} ;;
            *) rm -rf "$pf_tmp"; return 1 ;;
        esac
        pf_host=${pf_rest%%/*}
        if [ "$pf_rest" = "$pf_host" ]; then pf_path=/; else pf_path="/${pf_rest#*/}"; fi
        pf_host=${pf_host%%:*}
        rm -f "$pf_tmp/in" "$pf_tmp/out" "$pf_tmp/raw" "$pf_tmp/body"
        "$BB" mkfifo "$pf_tmp/in" "$pf_tmp/out" || { rm -rf "$pf_tmp"; return 1; }
        exec 8<>"$pf_tmp/in"
        exec 9<>"$pf_tmp/out"
        "$BB" nc -w "$pf_to" 127.0.0.1 7890 <"$pf_tmp/in" >"$pf_tmp/out" 2>/dev/null &
        pf_nc=$!
        printf 'CONNECT %s:443 HTTP/1.1\r\nHost: %s:443\r\nProxy-Connection: keep-alive\r\n\r\n' "$pf_host" "$pf_host" >&8
        IFS= read -r -t "$pf_rd" pf_status <&9 || { kill "$pf_nc" 2>/dev/null; exec 8>&-; exec 9<&-; rm -rf "$pf_tmp"; return 1; }
        pf_status=$(printf '%s' "$pf_status" | tr -d '\r')
        while IFS= read -r -t "$pf_rd" pf_line <&9; do
            [ "$pf_line" = "$pf_cr" ] && break
        done
        case "$pf_status" in
            *" 200"*) ;;
            *) kill "$pf_nc" 2>/dev/null; exec 8>&-; exec 9<&-; rm -rf "$pf_tmp"; return 1 ;;
        esac
        printf 'GET %s HTTP/1.1\r\nHost: %s\r\nUser-Agent: SSQ-Downloader\r\nAccept: */*\r\nConnection: close\r\n\r\n' "$pf_path" "$pf_host" | timeout "$pf_to" "$BB" ssl_client -s 8 -r 9 -n "$pf_host" 8>"$pf_tmp/in" 9<"$pf_tmp/out" >"$pf_tmp/raw" 2>/dev/null
        pf_sr=$?
        kill "$pf_nc" 2>/dev/null
        exec 8>&-
        exec 9<&-
        [ "$pf_sr" = 0 ] || { rm -rf "$pf_tmp"; return 1; }
        exec 6<"$pf_tmp/raw"
        IFS= read -r pf_status <&6 || { exec 6<&-; rm -rf "$pf_tmp"; return 1; }
        pf_status=$(printf '%s' "$pf_status" | tr -d '\r')
        pf_loc=""; pf_chunked=0
        while IFS= read -r pf_line <&6; do
            pf_line=$(printf '%s' "$pf_line" | tr -d '\r')
            [ -z "$pf_line" ] && break
            case "$pf_line" in
                [Ll]ocation:*) pf_loc=$(printf '%s' "${pf_line#*:}" | sed 's/^[[:space:]]*//') ;;
                [Tt]ransfer-[Ee]ncoding:*chunked*) pf_chunked=1 ;;
            esac
        done
        cat <&6 >"$pf_tmp/body"
        exec 6<&-
        case "$pf_status" in
            *" 200"*)
                [ "$pf_chunked" = 0 ] || { rm -rf "$pf_tmp"; return 1; }
                mv -f "$pf_tmp/body" "$pf_out" || { rm -rf "$pf_tmp"; return 1; }
                rm -rf "$pf_tmp"
                return 0
                ;;
            *" 301"*|*" 302"*|*" 303"*|*" 307"*|*" 308"*)
                [ -n "$pf_loc" ] || { rm -rf "$pf_tmp"; return 1; }
                case "$pf_loc" in
                    https://*) pf_url="$pf_loc" ;;
                    /*) pf_url="https://$pf_host$pf_loc" ;;
                    *) rm -rf "$pf_tmp"; return 1 ;;
                esac
                ;;
            *) rm -rf "$pf_tmp"; return 1 ;;
        esac
    done
    rm -rf "$pf_tmp"
    return 1
}
take_update_lock() {
    lk="$DATA/.update.lock"
    if mkdir "$lk" 2>/dev/null; then
        printf '%s' "$$" > "$lk/pid" 2>/dev/null
        return 0
    fi
    lpid=$(cat "$lk/pid" 2>/dev/null | tr -dc '0-9')
    if [ -n "$lpid" ] && [ ! -d "/proc/$lpid" ]; then
        rm -rf "$lk"
        mkdir "$lk" 2>/dev/null && { printf '%s' "$$" > "$lk/pid" 2>/dev/null; return 0; }
    fi
    age=$(($(date +%s) - $(stat -c %Y "$lk" 2>/dev/null || echo 0)))
    if [ "$age" -ge 600 ]; then
        rm -rf "$lk"
        mkdir "$lk" 2>/dev/null && { printf '%s' "$$" > "$lk/pid" 2>/dev/null; return 0; }
    fi
    return 1
}
release_update_lock() {
    rm -rf "$DATA/.update.lock"
}
latest_json_fetch() { # $1=输出文件；直连 wget 优先（约1秒），失败再走本地代理，元数据请求全部限时
    ljf_out="$1"; ljf_url="https://qiqi66013-spec.github.io/ClickFloat/latest.json"
    rm -f "$ljf_out" 2>/dev/null
    [ -n "$BB" ] || return 1
    timeout 7 "$BB" wget -q -T 5 -O "$ljf_out" "$ljf_url" >/dev/null 2>&1 && [ -s "$ljf_out" ] && return 0
    rm -f "$ljf_out" 2>/dev/null
    https_proxy="http://127.0.0.1:7890" http_proxy="http://127.0.0.1:7890" timeout 7 "$BB" wget -q -T 5 -O "$ljf_out" "$ljf_url" >/dev/null 2>&1 && [ -s "$ljf_out" ] && return 0
    rm -f "$ljf_out" 2>/dev/null
    proxy_fetch "$ljf_url" "$ljf_out" 5 && [ -s "$ljf_out" ] && return 0
    rm -f "$ljf_out" 2>/dev/null
    return 1
}
fetch_latest_ver() {
    tmp="$DATA/.latest.$$"
    if latest_json_fetch "$tmp"; then
        sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([0-9][0-9.]*\)".*/\1/p' "$tmp" | head -1
    fi
    rm -f "$tmp"
}
download_and_install() {
    ch="$1"; ver="$2"
    [ -n "$ver" ] || { echo "error 无法获取最新版本号"; return 1; }
    if [ "$ch" = "ebpf" ]; then suf="-ebpf"; else suf=""; fi
    url="https://github.com/qiqi66013-spec/ClickFloat/releases/download/v${ver}${suf}/SSQ-v${ver}${suf}.zip"
    z="$DATA/.update.zip"; d="$DATA/.update.dir.$$"
    rm -rf "$d" "$z"; mkdir -p "$d"
    ok=0
    if [ -n "$BB" ]; then
        if proxy_fetch "$url" "$z" && [ -s "$z" ]; then
            ok=1
        fi
        if [ "$ok" = "0" ]; then
            https_proxy="http://127.0.0.1:7890" http_proxy="http://127.0.0.1:7890" "$BB" wget -q -T 20 -O "$z" "$url" >/dev/null 2>&1 && [ -s "$z" ] && ok=1
        fi
        if [ "$ok" = "0" ]; then
            "$BB" wget -q -T 20 -O "$z" "$url" >/dev/null 2>&1 && [ -s "$z" ] && ok=1
        fi
        [ "$ok" = "1" ] && "$BB" unzip -o -q "$z" -d "$d" >/dev/null 2>&1
    fi
    rm -f "$z"
    if [ ! -s "$d/module.prop" ]; then rm -rf "$d"; echo "error 下载或解压失败"; return 1; fi
    # 记录新包的文件清单，稍后清掉旧版本/另一版本留在模块目录里的文件
    MAN="$DATA/.update.manifest.$$"
    ( cd "$d" && find . -type f | sed 's|^\./||' ) > "$MAN" 2>/dev/null
    # 逐文件 mv 覆盖（当前脚本正在运行，mv 替换 inode 比 cp 覆盖安全）
    ( cd "$d" && for f in $(find . -type f | sed 's|^\./||'); do
          mkdir -p "$MODDIR/$(dirname "$f")" 2>/dev/null
          mv -f "$f" "$MODDIR/$f" 2>/dev/null || exit 1
      done ) || { rm -rf "$d"; echo "error 写入模块目录失败"; return 1; }
    # 清理新包中已不存在的旧模块文件（普通版/eBPF 互转后不残留旧内核、旧页面和旧规则）
    find "$MODDIR" -type f 2>/dev/null | while IFS= read -r oldf; do
        rel=${oldf#$MODDIR/}
        case "$rel" in
            disable|remove|update|skip_mount|sepolicy.rule) continue ;;
        esac
        grep -Fxq "$rel" "$MAN" 2>/dev/null || rm -f "$oldf" 2>/dev/null
    done
    rm -f "$MAN"
    chmod 755 "$MODDIR/bin/mihomo" "$MODDIR/bin/sing-box" 2>/dev/null
    chmod 755 "$MODDIR"/*.sh 2>/dev/null
    rm -rf "$d"
    # 升级/切换版本后自动清理旧数据，仅保留订阅相关文件
    if [ -f "$MODDIR/cleanup-data.sh" ]; then
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/cleanup-data.sh" >/dev/null 2>&1
    fi
    echo "ok $ver"
    return 0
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

# p32：整文件 tr+awk 一趟规范化与校验（等价原逐行 sed 逻辑，去掉逐行 fork tr/sed）
rule_write_list() {
    out="$1"; b64="$2"; tmp="$DATA/.rule.$$"; raw="$DATA/.rule.raw.$$"
    : > "$tmp"
    if [ -n "$b64" ]; then
        decode_b64 "$b64" > "$raw" 2>/dev/null || { rm -f "$tmp" "$raw"; return 1; }
        printf '\n' >> "$raw"
        tr -d '\r' < "$raw" | awk '
            {
                line = $0
                sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
                if (line == "") next
                sub(/^\+\./, "", line); sub(/^\*\./, "", line); sub(/^\./, "", line); sub(/\.$/, "", line)
                if (line == "" || line ~ /[^A-Za-z0-9._:\/-]/) exit 1
                print line
            }' > "$tmp" || { rm -f "$tmp" "$raw"; return 1; }
    fi
    rm -f "$raw"
    mv -f "$tmp" "$out" 2>/dev/null || { rm -f "$tmp"; return 1; }
    return 0
}


try_mihomo_reload() {
    [ -s "$CFG" ] || return 1
    body=$(printf '{"path":"%s"}' "$CFG")
    len=${#body}
    raw=$(printf 'PUT /configs?force=true HTTP/1.0\r\nHost: %s:%s\r\nContent-Type: application/json\r\nContent-Length: %s\r\n\r\n%s' "$API_HOST" "$API_PORT" "$len" "$body" | $NC -w 10 "$API_HOST" "$API_PORT" 2>/dev/null)
    status=$(printf '%s' "$raw" | tr -d '\r' | sed -n '1p')
    case "$status" in
        *" 200"*|*" 201"*|*" 204"*) return 0 ;;
    esac
    return 1
}

TUN_PATCH_HEAD='{"tun":{"enable":true,"stack":"gvisor","auto-route":true,"auto-detect-interface":true,"dns-hijack":["any:53","tcp://any:53"],"strict-route":true,"include-android-user":[0],"include-package":['

# 只改 TUN 的 include-package：PATCH /configs 只重建 TUN listener，不重建代理组，
# 不会重置「自动选择」当前节点；整份 PUT /configs 会把 url-test 组重建成列表第一个节点，
# 若第一个节点不可用会出现十几秒断网。
tun_patch_body() {
    if ! grep -q '^tun:' "$CFG" 2>/dev/null; then
        printf '{"tun":{"enable":false}}'
        return 0
    fi
    pkgs=$(awk '
        /^tun:/ { intun=1; next }
        intun && /^[^ ]/ { exit }
        intun && /^  include-package:/ { inp=1; next }
        intun && inp && /^    - / {
            v=substr($0,7)
            if (v ~ /^[A-Za-z0-9._]+$/) { if (n++) printf ","; printf "\"%s\"", v }
            next
        }
        intun && inp { exit }
    ' "$CFG" 2>/dev/null)
    [ -n "$pkgs" ] || return 1
    printf '%s%s]}}' "$TUN_PATCH_HEAD" "$pkgs"
}
try_tun_patch() {
    [ -s "$CFG" ] || return 1
    body=$(tun_patch_body) || return 1
    [ -n "$body" ] || return 1
    len=${#body}
    raw=$(printf 'PATCH /configs HTTP/1.0\r\nHost: %s:%s\r\nContent-Type: application/json\r\nContent-Length: %s\r\n\r\n%s' "$API_HOST" "$API_PORT" "$len" "$body" | $NC -w 10 "$API_HOST" "$API_PORT" 2>/dev/null)
    status=$(printf '%s' "$raw" | tr -d '\r' | sed -n '1p')
    case "$status" in
        *" 200"*|*" 201"*|*" 204"*) return 0 ;;
    esac
    return 1
}

# 立即热应用：重建配置并让 mihomo 原地重载（TUN 按新名单重建，约 0.3 秒）。
# 成功则清掉待处理标记；失败（比如内核没在运行）才交给后台 watcher 重启兜底。
apply_config_now() {
    if [ "$(proxy_enabled_state)" = "0" ]; then
        rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
        return 0
    fi
    if [ -s "$SUBURL_FILE" ] && rebuild && try_mihomo_reload; then
        rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
        evt_log "配置应用" "配置已重建并热重载生效"
        return 0
    fi
    : > "$DATA/.restart_pending"
    evt_log "配置应用" "配置重建或热重载失败，已交给后台重试"
    return 1
}



# ===== 自动热修：打开 WebUI 或后台定时检查官网 hotfix.json，校验 SHA-256 后热替换 =====
# 只替换白名单内的自有脚本/页面，绝不修改 module.prop（版本号不变）与 bin/*，
# 失败自动回滚；备份放在 $DATA/hotfix-backup/。
HOTFIX_MANIFEST_DEFAULT="https://qiqi66013-spec.github.io/ClickFloat/hotfix.json"
hotfix_manifest_url() { echo "${TGPROXY_HOTFIX_MANIFEST:-$HOTFIX_MANIFEST_DEFAULT}"; }

hf_fetch() {
    hf_url="$1"; hf_out="$2"
    rm -f "$hf_out" 2>/dev/null
    case "$hf_url" in
        http://127.0.0.1:*/*|http://localhost:*/*)
            [ -n "${TGPROXY_HOTFIX_TEST:-}" ] || return 1
            if [ -n "$BB" ]; then
                "$BB" wget -q -T 15 -O "$hf_out" "$hf_url" >/dev/null 2>&1 && [ -s "$hf_out" ] && return 0
            fi
            return 1
            ;;
    esac
    case "$hf_url" in https://*) ;; *) return 1 ;; esac
    if [ -n "$BB" ]; then
        timeout 8 "$BB" wget -q -T 6 -O "$hf_out" "$hf_url" >/dev/null 2>&1 && [ -s "$hf_out" ] && return 0
        rm -f "$hf_out" 2>/dev/null
        https_proxy="http://127.0.0.1:7890" http_proxy="http://127.0.0.1:7890" timeout 8 "$BB" wget -q -T 6 -O "$hf_out" "$hf_url" >/dev/null 2>&1 && [ -s "$hf_out" ] && return 0
        rm -f "$hf_out" 2>/dev/null
        if proxy_fetch "$hf_url" "$hf_out" 6 && [ -s "$hf_out" ]; then return 0; fi
    fi
    return 1
}

hf_json_str() { # $1=json-text $2=key
    printf '%s' "$1" | sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1
}
hf_json_num() { # $1=json-text $2=key
    printf '%s' "$1" | sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -1
}
hf_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" 2>/dev/null | awk '{print $1}'; return 0; fi
    if [ -n "$BB" ]; then "$BB" sha256sum "$1" 2>/dev/null | awk '{print $1}'; return 0; fi
    return 1
}
hf_path_ok() { # 允许热替换的模块文件白名单（module.prop 与 bin/* 永不在内）
    case "$1" in
        webui.sh|build-config.sh|apply-watch.sh|service.sh|service-ctl.sh|cleanup-data.sh|legacy-clean.sh|customize.sh|uninstall.sh|config.template.yaml|cn-domains.txt|cn-domains.json|ad-domains.txt) return 0 ;;
        webroot/index.html|webroot/icon.png|webroot/config.mmrl.json) return 0 ;;
    esac
    return 1
}
hf_log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$1" >> "$DATA/hotfix.log" 2>/dev/null; }
hf_result() { printf '%s' "$1" > "$DATA/hotfix_result" 2>/dev/null; }
hf_applied_patch() {
    hs=$(cat "$DATA/hotfix_state" 2>/dev/null | tr -d '\r\n')
    ap=${hs##*:}
    case "$ap" in ''|*[!0-9]*) ap=0 ;; esac
    echo "$ap"
}
hf_done() {
    hf_result "$1"
    rmdir "$DATA/.hotfix.lock" 2>/dev/null
    rm -rf "$DATA/.hotfix.dir.$$" "$DATA/.hotfix.zip" "$DATA/.hotfix.manifest.$$" 2>/dev/null
}

post_update_cleanup() {
    if [ -f "$MODDIR/cleanup-data.sh" ]; then
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/cleanup-data.sh" --update >/dev/null 2>&1
    fi
}

hotfix_run() { # $1=force 可选
    hfl="$DATA/.hotfix.lock"
    if ! mkdir "$hfl" 2>/dev/null; then
        age=$(($(date +%s) - $(stat -c %Y "$hfl" 2>/dev/null || echo 0)))
        if [ "$age" -ge 600 ]; then rm -rf "$hfl"; mkdir "$hfl" 2>/dev/null || return 0; else return 0; fi
    fi
    now=$(date +%s 2>/dev/null); case "$now" in ''|*[!0-9]*) now=0 ;; esac
    last=$(cat "$DATA/hotfix_last" 2>/dev/null | tr -dc '0-9')
    if [ "${1:-}" != "force" ] && [ -n "$last" ] && [ "$now" -gt 0 ] && [ $((now - last)) -lt 600 ]; then
        hf_done "$(cat "$DATA/hotfix_result" 2>/dev/null || echo none)"
        return 0
    fi
    [ "$now" -gt 0 ] && printf '%s' "$now" > "$DATA/hotfix_last" 2>/dev/null
    ch=$(current_channel); cur=$(current_version)
    man="$DATA/.hotfix.manifest.$$"
    if ! hf_fetch "$(hotfix_manifest_url)" "$man"; then
        hf_log "manifest fetch failed ($ch $cur)"; hf_done "error manifest"; return 0
    fi
    obj=$(tr -d '\r' < "$man" | grep -E "^[[:space:]]*\"$ch\"[[:space:]]*:" | head -1)
    if [ -z "$obj" ]; then hf_log "no channel entry ($ch)"; hf_done "none $cur"; return 0; fi
    base=$(hf_json_str "$obj" base)
    patch=$(hf_json_num "$obj" patch)
    url=$(hf_json_str "$obj" url)
    sha=$(hf_json_str "$obj" sha256)
    reload=$(hf_json_num "$obj" reload)
    note=$(hf_json_str "$obj" note)
    case "$patch" in ''|*[!0-9]*) patch=0 ;; esac
    if [ "$base" != "$cur" ]; then hf_log "manifest base $base != $cur"; hf_done "none $cur"; return 0; fi
    if [ "$patch" -lt 1 ]; then hf_done "latest $cur"; return 0; fi
    ap=$(hf_applied_patch)
    if [ "$patch" -le "$ap" ]; then hf_done "latest $cur p$ap"; return 0; fi
    case "$url" in
        https://qiqi66013-spec.github.io/ClickFloat/*) ;;
        http://127.0.0.1:*/*|http://localhost:*/*) [ -n "${TGPROXY_HOTFIX_TEST:-}" ] || { hf_log "bad url"; hf_done "error url"; return 0; } ;;
        *) hf_log "bad url $url"; hf_done "error url"; return 0 ;;
    esac
    case "$sha" in *[!0-9a-f]*|'') hf_log "bad sha"; hf_done "error sha"; return 0 ;; esac
    if [ ${#sha} -ne 64 ]; then hf_log "bad sha length"; hf_done "error sha"; return 0; fi
    z="$DATA/.hotfix.zip"
    if ! hf_fetch "$url" "$z"; then hf_log "patch download failed p$patch"; hf_done "error download p$patch"; return 0; fi
    zsize=$(wc -c < "$z" 2>/dev/null | tr -dc '0-9'); case "$zsize" in ''|*[!0-9]*) zsize=0 ;; esac
    if [ "$zsize" -le 0 ] || [ "$zsize" -gt 8388608 ]; then hf_log "zip size bad $zsize"; hf_done "error size p$patch"; return 0; fi
    got=$(hf_sha256 "$z")
    if [ "$got" != "$sha" ]; then hf_log "sha mismatch p$patch got $got"; hf_done "error sha p$patch"; return 0; fi
    d="$DATA/.hotfix.dir.$$"
    rm -rf "$d"; mkdir -p "$d" || { hf_done "error tmpdir"; return 0; }
    if [ -z "$BB" ] || ! "$BB" unzip -o -q "$z" -d "$d" >/dev/null 2>&1; then
        hf_log "unzip failed p$patch"; hf_done "error unzip p$patch"; return 0
    fi
    bad=0
    [ -n "$(find "$d" -type l 2>/dev/null)" ] && bad=1
    filelist="$d/.filelist"
    ( cd "$d" && find . -type f 2>/dev/null | sed 's|^\./||' | grep -v '^\.filelist$' ) > "$filelist" 2>/dev/null
    count=$(wc -l < "$filelist" 2>/dev/null | tr -dc '0-9'); case "$count" in ''|*[!0-9]*) count=0 ;; esac
    if [ "$count" -lt 1 ] || [ "$count" -gt 40 ]; then bad=1; fi
    if [ "$bad" = "0" ]; then
        while IFS= read -r rel; do
            [ -n "$rel" ] || continue
            case "$rel" in *..*|/*|*'\\'*|*' '*|*$'\t'*|*$'\r'*) bad=1; break ;; esac
            hf_path_ok "$rel" || { bad=1; break; }
            fsize=$(wc -c < "$d/$rel" 2>/dev/null | tr -dc '0-9'); case "$fsize" in ''|*[!0-9]*) fsize=0 ;; esac
            if [ "$fsize" -le 0 ] || [ "$fsize" -gt 2097152 ]; then bad=1; break; fi
        done < "$filelist"
    fi
    if [ "$bad" = "0" ] && [ -f "$d/webui.sh" ]; then sh -n "$d/webui.sh" >/dev/null 2>&1 || bad=1; fi
    if [ "$bad" = "0" ] && [ -f "$d/build-config.sh" ]; then sh -n "$d/build-config.sh" >/dev/null 2>&1 || bad=1; fi
    if [ "$bad" = "0" ] && [ -f "$d/webroot/index.html" ]; then grep -q '</html>' "$d/webroot/index.html" 2>/dev/null || bad=1; fi
    if [ "$bad" = "1" ]; then hf_log "invalid patch p$patch"; hf_done "error invalid p$patch"; return 0; fi
    # 备份将覆盖的文件；记录本次新增文件，失败时精确回滚
    bk="$DATA/hotfix-backup/${cur}-p${patch}"
    rm -rf "$bk"; mkdir -p "$bk/files" "$bk/new" 2>/dev/null
    cp -f "$filelist" "$bk/filelist" 2>/dev/null
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        if [ -f "$MODDIR/$rel" ]; then
            mkdir -p "$bk/files/$(dirname "$rel")" 2>/dev/null
            cp -f "$MODDIR/$rel" "$bk/files/$rel" 2>/dev/null || { bad=1; break; }
        else
            printf '%s\n' "$rel" >> "$bk/new/list"
        fi
    done < "$filelist"
    if [ "$bad" = "0" ]; then
        while IFS= read -r rel; do
            [ -n "$rel" ] || continue
            mkdir -p "$MODDIR/$(dirname "$rel")" 2>/dev/null
            if ! cp -f "$d/$rel" "$MODDIR/.hf_new.$$" 2>/dev/null || ! mv -f "$MODDIR/.hf_new.$$" "$MODDIR/$rel" 2>/dev/null; then
                bad=1; break
            fi
            case "$rel" in *.sh) chmod 755 "$MODDIR/$rel" 2>/dev/null ;; esac
        done < "$filelist"
    fi
    if [ "$bad" = "1" ]; then
        rm -f "$MODDIR/.hf_new.$$" 2>/dev/null
        if [ -f "$bk/filelist" ]; then
            while IFS= read -r rel; do
                [ -n "$rel" ] || continue
                if [ -f "$bk/files/$rel" ]; then cp -f "$bk/files/$rel" "$MODDIR/$rel" 2>/dev/null; fi
            done < "$bk/filelist"
        fi
        if [ -f "$bk/new/list" ]; then while IFS= read -r rel; do rm -f "$MODDIR/$rel" 2>/dev/null; done < "$bk/new/list"; fi
        hf_log "apply failed, rolled back p$patch"; hf_done "error apply p$patch"; return 0
    fi
    ui=0
    while IFS= read -r rel; do [ "$rel" = "webroot/index.html" ] && ui=1; done < "$filelist" 2>/dev/null
    hf_svc_restart=0
    if grep -qx "service.sh" "$filelist" 2>/dev/null || grep -qx "apply-watch.sh" "$filelist" 2>/dev/null || grep -qx "build-config.sh" "$filelist" 2>/dev/null; then
        hf_svc_restart=1
    fi
    hf_reconfig=0
    if [ "${reload:-0}" = "1" ] || [ -f "$d/build-config.sh" ] || [ -f "$d/config.template.yaml" ] || [ -f "$d/service.sh" ]; then
        hf_reconfig=1
    fi
    # 每次热更新成功后彻底清空旧数据与模块残留（首次安装状态），随后重启服务让新模块从干净状态运行
    post_update_cleanup
    printf '%s:%s' "$cur" "$patch" > "$DATA/hotfix_state" 2>/dev/null
    hf_log "applied $cur p$patch files=$count ui=$ui reload=${reload:-0} note=$note"
    restart_service
    hf_done "ok $cur p$patch ui=$ui ts=$(date +%s 2>/dev/null) note=$note"
}

hotfix_rollback() {
    cur=$(current_version); ap=$(hf_applied_patch)
    if [ "$ap" -lt 1 ]; then echo "no hotfix"; return 0; fi
    bk="$DATA/hotfix-backup/${cur}-p${ap}"
    if [ ! -f "$bk/filelist" ]; then echo "no backup"; return 0; fi
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        if [ -f "$bk/files/$rel" ]; then cp -f "$bk/files/$rel" "$MODDIR/$rel" 2>/dev/null; fi
    done < "$bk/filelist"
    if [ -f "$bk/new/list" ]; then while IFS= read -r rel; do rm -f "$MODDIR/$rel" 2>/dev/null; done < "$bk/new/list"; fi
    if [ "$ap" -le 1 ]; then rm -f "$DATA/hotfix_state"; else printf '%s:%s' "$cur" "$((ap - 1))" > "$DATA/hotfix_state"; fi
    echo "ok rolled back"
    return 0
}

# 电话保护：写入/清理名单时剔除电话/短信/IMS 包（覆盖各品牌包名）
strip_phone_file() {
    sf="$1"
    [ -f "$sf" ] || return 0
    stmp="$sf.ph.$$"
    : > "$stmp" 2>/dev/null || return 0
    while IFS= read -r spkg; do
        spkg=$(printf '%s' "$spkg" | tr -d '\r')
        [ -n "$spkg" ] || continue
        case "$(printf '%s' "$spkg" | tr 'A-Z' 'a-z')" in
            *dialer*|*.phone|*phone.*|com.android.phone|*telecom*|*telephony*|*incallui*|*callservice*|*calllog*|*mms*|*simapp*|*simtoolkit*|*volte*|*vonr*|*contacts*|*ims*|com.android.stk|*ovoicemanager*|*aicall*|*newcall*|*phonenoareainquire*) continue ;;
        esac
        printf '%s\n' "$spkg" >> "$stmp"
    done < "$sf"
    mv -f "$stmp" "$sf" 2>/dev/null || rm -f "$stmp" 2>/dev/null
    return 0
}

app_list_write() {
    outfile="$1"; b64="$2"; tmp="$outfile.$$"; valid="$outfile.valid.$$"
    : > "$valid"
    if [ -n "$b64" ]; then
        decode_b64 "$b64" > "$tmp" 2>/dev/null || { rm -f "$tmp" "$valid"; return 1; }
        printf '\n' >> "$tmp"
        while IFS= read -r pkg; do
            pkg=$(printf '%s' "$pkg" | tr -d '\r')
            [ -n "$pkg" ] || continue
            case "$pkg" in *[!A-Za-z0-9._]*) rm -f "$tmp" "$valid"; return 1 ;; esac
            printf '%s\n' "$pkg" >> "$valid"
        done < "$tmp"
    fi
    rm -f "$tmp"
    mv -f "$valid" "$outfile"
}

# p18 快速写名单：整文件 tr+awk 一次处理，避免逐行 fork 导致保存卡顿
app_list_write_fast() {
    fout="$1"; fb64="$2"; ftmp="$fout.$$"; fraw="$fout.raw.$$"
    : > "$ftmp" 2>/dev/null || return 1
    if [ -n "$fb64" ]; then
        decode_b64 "$fb64" > "$fraw" 2>/dev/null || { rm -f "$ftmp" "$fraw"; return 1; }
        tr -d '\r' < "$fraw" | awk 'NF { if ($0 !~ /^[A-Za-z0-9._]+$/) exit 1; print }' > "$ftmp" || { rm -f "$ftmp" "$fraw"; return 1; }
    fi
    rm -f "$fraw"
    mv -f "$ftmp" "$fout" 2>/dev/null || { rm -f "$ftmp"; return 1; }
    return 0
}

# p18 快速电话保护过滤：等价原 strip_phone_file 的包名规则，整文件 awk 一次完成
strip_phone_file_fast() {
    sf="$1"
    [ -f "$sf" ] || return 0
    stmp="$sf.ph.$$"
    tr -d '\r' < "$sf" | awk '
        {
            l = tolower($0)
            if (l == "") next
            if (l ~ /dialer|telecom|telephony|incallui|callservice|calllog|mms|simapp|simtoolkit|volte|vonr|contacts|ims|com\.android\.stk|ovoicemanager|aicall|newcall|phonenoareainquire/) next
            if (l ~ /\.phone$|^com\.android\.phone$|phone\./) next
            print
        }' > "$stmp" 2>/dev/null || { rm -f "$stmp"; return 0; }
    mv -f "$stmp" "$sf" 2>/dev/null || rm -f "$stmp" 2>/dev/null
    return 0
}


diag_api_up() {
    tmp="$DATA/.diag.api.$$"
    ok=0
    if [ -n "$BB" ] && "$BB" wget -q -T 3 -O "$tmp" "http://$API_HOST:$API_PORT/version" >/dev/null 2>&1 && grep -q '"version"' "$tmp" 2>/dev/null; then
        ok=1
    fi
    rm -f "$tmp" 2>/dev/null
    [ "$ok" = "1" ]
}

diag_nodes_count() {
    tmp="$DATA/.diag.prov.$$"
    n=0
    if [ -n "$BB" ] && "$BB" wget -q -T 4 -O "$tmp" "http://$API_HOST:$API_PORT/providers/proxies/sub" >/dev/null 2>&1; then
        n=$(grep -o '"name"[[:space:]]*:[[:space:]]*"[^"]*"' "$tmp" 2>/dev/null | wc -l | tr -d ' ')
    fi
    rm -f "$tmp" 2>/dev/null
    [ -n "$n" ] || n=0
    printf '%s' "$n"
}

diag_collect() {
    d_core=0; d_api=0; d_nodes=0; d_apps=0; d_cfgerr=0; d_bad=0; d_err=""
    if [ -s "$PIDFILE" ]; then
        dpid=$(cat "$PIDFILE" 2>/dev/null | tr -dc '0-9')
        [ -n "$dpid" ] && [ -d "/proc/$dpid" ] && d_core=1
    fi
    d_api=0; diag_api_up && d_api=1
    if [ "$d_api" = "1" ]; then
        d_nodes=$(diag_nodes_count)
    fi
    d_apps=$(grep -c . "$APPS_FILE" 2>/dev/null | tr -d ' ')
    [ -n "$d_apps" ] || d_apps=0
    d_suburl=$(cat "$SUBURL_FILE" 2>/dev/null | tr -d '\r\n')
    d_cfgerr=0; [ -s "$CFG" ] || d_cfgerr=1
    if [ -f "$DATA/core.log" ]; then
        d_total=$(wc -l < "$DATA/core.log" 2>/dev/null | tr -d ' ')
    else
        d_total=0
    fi
    [ -n "$d_total" ] || d_total=0
    d_mark=$(cat "$SUB_ERROR_MARK" 2>/dev/null | tr -dc '0-9')
    [ -n "$d_mark" ] || d_mark=0
    [ "$d_mark" -le "$d_total" ] 2>/dev/null || d_mark=0
    d_err=$(tail -n "+$((d_mark + 1))" "$DATA/core.log" 2>/dev/null | grep -E 'sub pull error|initial proxy provider sub error|proxy provider.*error|403 Forbidden|404 Not Found' | tail -n 3)
    if [ "$d_api" = "0" ]; then d_bad=1; fi
    if [ "$d_cfgerr" = "1" ]; then d_bad=1; fi
    if [ -z "$d_suburl" ]; then
        d_bad=1
    elif [ "$d_api" = "1" ] && [ "$d_nodes" = "0" ]; then
        d_bad=1
    fi
}

diag_print() {
    d_bad=0
    if [ "$d_api" = "0" ]; then d_bad=1; fi
    if [ "$d_cfgerr" = "1" ]; then d_bad=1; fi
    if [ -z "$d_suburl" ]; then
        d_bad=1
    elif [ "$d_api" = "1" ] && [ "$d_nodes" = "0" ]; then
        d_bad=1
    fi
    printf '检查时间：%s\n\n' "$(date)"
    if [ "$d_api" = "0" ]; then
        if [ "$d_core" = "1" ]; then
            printf '【模块问题】内核进程在，但 9095 管理接口没有响应。\n'
        else
            printf '【模块问题】代理内核没有运行。\n'
        fi
        printf '解决办法：点「一键修复问题」会自动清理残留状态并重启内核；还不行就重新安装模块，或换普通版/eBPF 版测试。\n\n'
    else
        printf '【模块】内核运行，9095 管理接口正常。\n'
        if [ "$d_cfgerr" = "1" ]; then
            printf '【模块问题】没有找到运行配置。\n解决办法：点「一键修复问题」自动重建配置并重启。\n\n'
        fi
    fi
    if [ -z "$d_suburl" ]; then
        printf '【订阅问题】还没有保存订阅链接。\n解决办法：打开订阅管理，填入订阅链接并点「保存并应用」。\n\n'
    elif [ "$d_api" = "1" ] && [ "$d_nodes" = "0" ]; then
        printf '【订阅问题】订阅链接已保存，但当前没有加载出任何节点。\n'
        if [ -n "$d_err" ]; then printf '最近错误：\n%s\n' "$d_err"; fi
        printf '解决办法：点「一键修复问题」会自动清理订阅缓存并重启；如果订阅本身失效，请更新订阅链接。\n\n'
    elif [ "$d_api" = "1" ]; then
        printf '【订阅】已加载 %s 个节点。\n' "$d_nodes"
    fi
    if [ "$d_api" = "1" ] && [ "$d_nodes" -gt 0 ] && [ "$d_apps" = "0" ]; then
        printf '【提示】没有勾选代理应用，除 Telegram 外其他应用不会走 TUN。\n解决办法：到「代理应用」勾选需要走代理的应用。\n\n'
    fi
    if [ "$d_bad" = "0" ]; then
        printf '【结论】模块和订阅目前没有发现明显问题。\n'
        echo "RESULT=ok"
    else
        printf '【结论】上面标出的就是当前问题。\n'
        echo "RESULT=bad"
    fi
}

repair_wait_api() {
    wait_limit=${1:-15}
    wait_i=0
    while [ "$wait_i" -lt "$wait_limit" ]; do
        diag_api_up && return 0
        sleep 1
        wait_i=$((wait_i + 1))
    done
    return 1
}

repair_wait_nodes() {
    wait_limit=${1:-12}
    wait_i=0
    while [ "$wait_i" -lt "$wait_limit" ]; do
        diag_api_up || { sleep 1; wait_i=$((wait_i + 1)); continue; }
        wait_n=$(diag_nodes_count)
        [ "$wait_n" -gt 0 ] 2>/dev/null && return 0
        sleep 1
        wait_i=$((wait_i + 1))
    done
    return 1
}

repair_pick_sub() {
    rep_skip=${1:-0}
    ensure_list
    [ -s "$LIST_FILE" ] || return 1
    rep_cur=$(cat "$SUBURL_FILE" 2>/dev/null | tr -d '\r\n')
    rep_ua=$(sub_ua_read)
    rep_probe="$DATA/.repair.probe.$$"
    rep_count=0
    while IFS= read -r rep_u; do
        [ -n "$rep_u" ] || continue
        validate_url "$rep_u" || continue
        if [ "$rep_skip" = "1" ] && [ "$rep_u" = "$rep_cur" ]; then continue; fi
        rep_count=$((rep_count + 1))
        [ "$rep_count" -le 3 ] || break
        if [ -n "$BB" ]; then
            if "$BB" wget -q -T 4 -U "$rep_ua" -O "$rep_probe" "$rep_u" >/dev/null 2>&1 && [ -s "$rep_probe" ]; then
                if ! grep -qiE 'token is error|invalid token|403 Forbidden|404 Not Found' "$rep_probe" 2>/dev/null; then
                    rm -f "$rep_probe" 2>/dev/null
                    printf '%s' "$rep_u"
                    return 0
                fi
            fi
        fi
    done < "$LIST_FILE"
    rm -f "$rep_probe" 2>/dev/null
    while IFS= read -r rep_u; do
        [ -n "$rep_u" ] || continue
        validate_url "$rep_u" || continue
        if [ "$rep_skip" = "1" ] && [ "$rep_u" = "$rep_cur" ]; then continue; fi
        printf '%s' "$rep_u"
        return 0
    done < "$LIST_FILE"
    return 1
}

cmd_repair_run() {
    mkdir -p "$DATA" 2>/dev/null
    ensure_cn_domains
    diag_collect
    if [ "$d_bad" = "0" ]; then
        printf '【一键修复】检查没有发现问题，无需修复。\n\n'
        diag_print
        return 0
    fi
    printf '【一键修复】开始从底层修复问题…\n\n'
    printf '1/6 修复运行目录与文件权限…\n'
    mkdir -p "$DATA" 2>/dev/null
    chmod 755 "$MODDIR/bin/"* "$MODDIR/"*.sh 2>/dev/null
    ensure_cn_domains

    printf '2/6 清理残留锁、中断标记与旧缓存…\n'
    rm -f "$DATA/service.lock" "$DATA/.restart_pending" "$DATA/.apply_pending" "$DATA/.auto_sub_pending" "$DATA/sub.yaml.tmp" "$DATA/sub.yaml.bak" 2>/dev/null

    printf '3/6 检查订阅地址…\n'
    rep_cur=$(cat "$SUBURL_FILE" 2>/dev/null | tr -d '\r\n')
    if ! validate_url "$rep_cur"; then
        rep_new=$(repair_pick_sub 0)
        if [ -n "$rep_new" ]; then
            printf '%s\n' "$rep_new" > "$SUBURL_FILE"
            ensure_list
            rep_cur="$rep_new"
            printf '已从订阅列表恢复当前订阅地址。\n'
        fi
    fi

    printf '4/6 重建运行配置…\n'
    rm -f "$DATA/sub.yaml" 2>/dev/null
    rep_config_ok=0
    if [ -n "$rep_cur" ]; then
        if rebuild; then rep_config_ok=1; else printf '配置重建失败，继续尝试清理并重启内核…\n'; fi
    fi

    printf '5/6 重启内核并等待接口与节点…\n'
    if validate_url "$rep_cur"; then
        restart_service
        if ! repair_wait_api 12; then
            printf '首次启动接口未就绪，清理残留内核后重试…\n'
            kill_core 2>/dev/null || true
            restart_service
            repair_wait_api 8
        fi
        if diag_api_up; then
            if ! repair_wait_nodes 10; then
                rep_alt=$(repair_pick_sub 1)
                if [ -n "$rep_alt" ] && [ "$rep_alt" != "$rep_cur" ]; then
                    printf '当前订阅未加载出节点，尝试切换备用订阅…\n'
                    printf '%s\n' "$rep_alt" > "$SUBURL_FILE"
                    ensure_list
                    rep_cur="$rep_alt"
                    rm -f "$DATA/sub.yaml" 2>/dev/null
                    if rebuild; then
                        restart_service
                        repair_wait_api 8
                        repair_wait_nodes 10
                    fi
                else
                    repair_wait_nodes 6
                fi
            fi
        fi
    else
        printf '订阅地址为空，无法启动内核；请在订阅管理里添加订阅链接后重试。\n'
    fi

    printf '\n6/6 复查修复结果…\n\n'
    diag_collect
    diag_print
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
    get-sub-name)
        b64=${2:-}
        [ -n "$b64" ] || exit 0
        [ -f "$SUB_NAMES_FILE" ] || exit 0
        while IFS='	' read -r u n; do
            if [ "$u" = "$b64" ] && [ -n "$n" ]; then decode_b64 "$n"; fi
        done < "$SUB_NAMES_FILE"
        ;;
    list-sub-names)
        [ -f "$SUB_NAMES_FILE" ] && cat "$SUB_NAMES_FILE"
        ;;
    set-sub-name)
        urlb64=${2:-}; nameb64=${3:-}
        [ -n "$urlb64" ] || { echo "missing url"; exit 1; }
        tmp="$SUB_NAMES_FILE.$$"
        : > "$tmp"
        if [ -f "$SUB_NAMES_FILE" ]; then
            awk -F '	' -v u="$urlb64" '$1 != u' "$SUB_NAMES_FILE" > "$tmp"
        fi
        if [ -n "$nameb64" ]; then
            name=$(decode_b64 "$nameb64" 2>/dev/null | tr -d '\r\n\t')
            if [ -n "$name" ]; then
                nb=$(printf '%s' "$name" | base64 | tr -d '\n')
                printf '%s\t%s\n' "$urlb64" "$nb" >> "$tmp"
            fi
        fi
        mv -f "$tmp" "$SUB_NAMES_FILE"
        echo ok
        ;;
    next-sub)
        ensure_list
        [ -s "$LIST_FILE" ] || { echo "no list"; exit 1; }
        cur=$(cat "$SUBURL_FILE" 2>/dev/null)
        first=$(sed -n '1p' "$LIST_FILE")
        next="$first"; found=0
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            if [ "$found" = "1" ]; then next="$line"; found=2; break; fi
            [ "$line" = "$cur" ] && found=1
        done < "$LIST_FILE"
        if [ "$next" = "$cur" ] || [ -z "$next" ]; then echo "no next"; exit 1; fi
        printf '%s\n' "$next" > "$SUBURL_FILE"
        rm -f "$DATA/sub.yaml" "$DATA/sub.yaml.tmp"
        : > "$DATA/.apply_pending"
        echo ok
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
                rm -f "$SUBURL_FILE" "$DATA/sub.yaml" "$DATA/sub.yaml.tmp" "$DATA/sub.yaml.bak"
                evt_log "订阅更新" "已删除当前订阅，代理即将关闭"
                : > "$DATA/.restart_pending"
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
    del-current)
        ensure_list
        cur=$(cat "$SUBURL_FILE" 2>/dev/null | tr -d '\r\n')
        tmp="$LIST_FILE.$$"
        : > "$tmp"
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            [ "$line" = "$cur" ] && continue
            printf '%s\n' "$line" >> "$tmp"
        done < "$LIST_FILE"
        mv -f "$tmp" "$LIST_FILE"
        rm -f "$SUBURL_FILE" "$DATA/sub.yaml" "$DATA/sub.yaml.tmp" "$DATA/sub.yaml.bak"
        evt_log "订阅更新" "已删除当前订阅，代理即将关闭"
        : > "$DATA/.restart_pending"
        echo "ok_active"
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
        if [ "$oldurl" != "$URL" ]; then
            rm -f "$DATA/sub.yaml"
        fi
        evt_log "订阅更新" "已保存新的订阅地址，正在应用配置"
        : > "$DATA/.apply_pending"
        echo "ok"
        ;;

    backup)
        bfiles="sub_url.txt sub_list.txt sub_ua.txt tun_apps.txt hotspot net_auto_restart rule_cn_direct dns_safe rule_direct.txt rule_proxy.txt rule_reject.txt app_proxy.txt app_direct.txt auto_sub_switch auto_update ipv6_enable ad_block tolerance power_save_speed new_app_policy"
        set --; for f in $bfiles; do [ -f "$DATA/$f" ] && set -- "$@" "$f"; done
        if [ "$#" -eq 0 ]; then echo ""; exit 0; fi
        tmp="$DATA/.backup.$$.tar.gz"
        (cd "$DATA" && tar -czf "$tmp" "$@") >/dev/null 2>&1 || { rm -f "$tmp"; echo "backup failed"; exit 1; }
        rule_encode_file "$tmp" | tr -d '\n'
        rm -f "$tmp"
        ;;
    restore)
        b64=${2:-}
        [ -n "$b64" ] || { echo "missing backup"; exit 1; }
        tmp="$DATA/.restore.$$.tar.gz"; listf="$DATA/.restore.list.$$"
        decode_b64 "$b64" > "$tmp" 2>/dev/null || { rm -f "$tmp"; echo "decode failed"; exit 1; }
        tar -tzf "$tmp" > "$listf" 2>/dev/null || { rm -f "$tmp" "$listf"; echo "invalid backup"; exit 1; }
        bad=0
        while IFS= read -r f; do
            case "$f" in
                */*|""|.*) bad=1; break ;;
                sub_url.txt|sub_list.txt|sub_ua.txt|tun_apps.txt|hotspot|net_auto_restart|rule_cn_direct|dns_safe|rule_direct.txt|rule_proxy.txt|rule_reject.txt|app_proxy.txt|app_direct.txt|auto_sub_switch|auto_update|ipv6_enable|ad_block|tolerance|power_save_speed|new_app_policy) ;;
                *) bad=1; break ;;
            esac
        done < "$listf"
        rm -f "$listf"
        if [ "$bad" = "1" ]; then rm -f "$tmp"; echo "invalid backup"; exit 1; fi
        tar -xzf "$tmp" -C "$DATA" 2>/dev/null || { rm -f "$tmp"; echo "restore failed"; exit 1; }
        rm -f "$tmp"
        if ! rebuild; then echo "config error"; exit 1; fi
        restart_service
        echo ok
        ;;
    diagnostics)
        ver=$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | head -1 | cut -d= -f2)
        echo "version=${ver:-unknown}"
        run=0
        [ -n "$(pgrep_f "$MODDIR/bin/mihomo")" ] && run=1
        if [ "$run" != "1" ] && [ -f "$PIDFILE" ]; then
            pid=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
            [ -n "$pid" ] && [ -d "/proc/$pid" ] && run=1
        fi
        echo "core_running=$run"
        [ -s "$SUBURL_FILE" ] && echo "subscription_configured=1" || echo "subscription_configured=0"
        [ -s "$CFG" ] && echo "config_exists=1" || echo "config_exists=0"
        [ -s "$CN_DOMAINS_FILE" ] && echo "cn_domains_exists=1" || echo "cn_domains_exists=0"
        echo "kernel=$(uname -r 2>/dev/null)"
        echo "selinux=$(getenforce 2>/dev/null)"
        echo "other_vpn=$(ps -A 2>/dev/null | grep -Ei 'clash|mihomo|sing-box|v2ray|xray|netproxy' | grep -v "$MODDIR/bin/" | grep -v '/tgproxy/bin/' | grep -v grep | head -3 | tr '\n' ';')"
        echo "sub_error=$(grep -E 'sub pull error|provider.*error|403 Forbidden|404 Not Found' "$DATA/core.log" 2>/dev/null | tail -1)"
        ;;
    set-auto-sub)
        v=${2:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        printf '%s' "$v" > "$AUTO_SUB_FILE"
        echo ok
        ;;
    auto-sub)
        wc -l < "$DATA/core.log" > "$SUB_ERROR_MARK" 2>/dev/null || true
        ensure_list
        if [ ! -s "$LIST_FILE" ]; then
            [ ! -s "$SUBURL_FILE" ] && : > "$DATA/.restart_pending"
            echo none
            exit 1
        fi
        ua=$(sub_ua_read)
        cur=$(cat "$SUBURL_FILE" 2>/dev/null | tr -d '\r')
        cand="$DATA/.auto_sub.cand.$$"; probe="$DATA/.auto_sub.probe.$$"
        : > "$cand"
        [ -n "$cur" ] && printf '%s\n' "$cur" >> "$cand"
        while IFS= read -r u; do
            [ -n "$u" ] || continue
            [ "$u" = "$cur" ] && continue
            printf '%s\n' "$u" >> "$cand"
        done < "$LIST_FILE"
        good=""
        while IFS= read -r u; do
            validate_url "$u" || continue
            ok=0
            if [ -n "$BB" ]; then
                "$BB" wget -q -T 6 -U "$ua" -O "$probe" "$u" >/dev/null 2>&1 && [ -s "$probe" ] && ok=1
            fi
            if [ "$ok" = "1" ] && grep -qiE 'token is error|invalid token|403 Forbidden' "$probe" 2>/dev/null; then ok=0; fi
            rm -f "$probe"
            if [ "$ok" = "1" ]; then good="$u"; break; fi
        done < "$cand"
        rm -f "$cand" "$probe"
        if [ -z "$good" ]; then
            [ ! -s "$SUBURL_FILE" ] && : > "$DATA/.restart_pending"
            echo none
            exit 1
        fi
        if [ "$good" = "$cur" ]; then echo current; exit 0; fi
        printf '%s\n' "$good" > "$SUBURL_FILE"
        rm -f "$DATA/sub.yaml" "$DATA/sub.yaml.tmp"
        : > "$DATA/.apply_pending"
        echo switched
        ;;
    request-update-check)
        rm -f "$DATA/update_check_result.json" "$DATA/.update_pending"
        : > "$DATA/.update_pending"
        echo ok
        ;;
    get-update-check)
        if [ -s "$DATA/update_check_result.json" ]; then
            cat "$DATA/update_check_result.json"
        else
            echo pending
        fi
        ;;
    check-update)
        if [ "${TGPROXY_UPDCHK_BG:-0}" != "1" ]; then
            ( TGPROXY_UPDCHK_BG=1 TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" TGPROXY_BUSYBOX="$BB" sh "$MODDIR/webui.sh" check-update >/dev/null 2>&1 & )
            exit 0
        fi
        tmp="$DATA/.update_check.$$"
        if latest_json_fetch "$tmp"; then
            cp -f "$tmp" "$DATA/.update_check_result.$$" 2>/dev/null && mv -f "$DATA/.update_check_result.$$" "$DATA/update_check_result.json" 2>/dev/null
            cat "$tmp"
        else
            echo '{}' > "$DATA/.update_check_result.$$" 2>/dev/null
            mv -f "$DATA/.update_check_result.$$" "$DATA/update_check_result.json" 2>/dev/null
            echo '{}'
        fi
        rm -f "$tmp"
        ;;
    request-auto-update)
        lk="$DATA/.update.lock"; lpid=$(cat "$lk/pid" 2>/dev/null | tr -dc '0-9')
        if [ -d "$lk" ] && [ -n "$lpid" ] && [ -d "/proc/$lpid" ]; then
            echo "ok"
        else
            rm -f "$UPDATE_STATUS_FILE" "$UPDATE_RESULT_FILE" "$DATA/.autoupd_pending"
            : > "$DATA/.autoupd_pending"
            echo "ok"
        fi
        ;;
    get-auto-update)
        if [ -s "$UPDATE_RESULT_FILE" ]; then
            cat "$UPDATE_RESULT_FILE"
        elif [ -s "$UPDATE_STATUS_FILE" ]; then
            cat "$UPDATE_STATUS_FILE"
        else
            echo "pending"
        fi
        ;;
    request-switch-edition)
        rm -f "$DATA/.switch_edition_pending"
        printf '版本切换功能已移除' > "$SWITCH_RESULT_FILE"
        echo "版本切换功能已移除"
        ;;
    get-switch-result)
        if [ -s "$SWITCH_RESULT_FILE" ]; then
            cat "$SWITCH_RESULT_FILE"
        else
            echo "pending"
        fi
        ;;
    do-auto-update)
        if [ "${TGPROXY_AUTOUPD_BG:-0}" != "1" ]; then
            ( TGPROXY_AUTOUPD_BG=1 TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" TGPROXY_BUSYBOX="$BB" sh "$MODDIR/webui.sh" do-auto-update >/dev/null 2>&1 & )
            exit 0
        fi
        if ! take_update_lock; then
            printf 'error 已有更新任务在运行，请稍后再试' > "$UPDATE_RESULT_FILE"
            exit 0
        fi
        trap release_update_lock 0
        ch=$(current_channel)
        cur=$(current_version)
        printf 'checking' > "$UPDATE_STATUS_FILE"
        latest=$(fetch_latest_ver "$ch")
        if [ -z "$latest" ]; then
            printf 'error 检查更新失败（网络不可用）' > "$UPDATE_RESULT_FILE"
            exit 0
        fi
        if ! ver_gt "$latest" "$cur"; then
            printf 'latest %s' "$cur" > "$UPDATE_RESULT_FILE"
            exit 0
        fi
        printf 'downloading %s' "$latest" > "$UPDATE_STATUS_FILE"
        res=$(download_and_install "$ch" "$latest")
        case "$res" in
            ok*) printf 'ok %s' "$latest" > "$UPDATE_RESULT_FILE"; restart_service ;;
            *) printf '%s' "$res" > "$UPDATE_RESULT_FILE" ;;
        esac
        exit 0
        ;;
    do-switch-edition)
        rm -f "$DATA/.switch_edition_pending"
        printf 'error 版本切换功能已移除' > "$SWITCH_RESULT_FILE"
        exit 0
        ;;
    request-diagnose)
        rm -f "$DATA/diagnose_result.txt" "$DATA/.diagnose_pending"
        : > "$DATA/.diagnose_pending"
        echo ok
        ;;
    get-diagnose)
        if [ -s "$DATA/diagnose_result.txt" ]; then
            cat "$DATA/diagnose_result.txt"
        else
            echo "RESULT=pending"
        fi
        ;;
    diagnose)
        diag_collect
        diag_print
        ;;
    repair-start)
        lock="$DATA/.repair.lock"
        if [ -f "$lock" ]; then
            rp=$(cat "$lock" 2>/dev/null | tr -dc '0-9')
            if [ -n "$rp" ] && [ -d "/proc/$rp" ] && timeout 1 dd if="/proc/$rp/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ' | grep -q 'repair-run'; then
                echo busy
                exit 0
            fi
        fi
        rm -f "$DATA/repair_result.txt" "$lock" "$DATA/.repair_result.$$" 2>/dev/null
        tmp="$DATA/.repair_result.$$"
        if command -v setsid >/dev/null 2>&1; then
            setsid sh -c 'echo $$ > "$1"; TGPROXY_MODDIR="$2" TGPROXY_DATA="$3" sh "$4" repair-run > "$5" 2>&1; mv -f "$5" "$6"; rm -f "$1"' _ "$lock" "$MODDIR" "$DATA" "$MODDIR/webui.sh" "$tmp" "$DATA/repair_result.txt" < /dev/null > /dev/null 2>&1 &
        else
            ( echo $$ > "$lock"; TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" repair-run > "$tmp" 2>&1; mv -f "$tmp" "$DATA/repair_result.txt"; rm -f "$lock" ) < /dev/null > /dev/null 2>&1 &
        fi
        echo started
        ;;
    repair-status)
        if [ -s "$DATA/repair_result.txt" ]; then
            cat "$DATA/repair_result.txt"
        else
            echo pending
        fi
        ;;
    repair-run)
        cmd_repair_run
        ;;
    request-apply)
        : > "$DATA/.apply_pending"
        echo ok
        ;;
    event-watch-start)
        epf="$DATA/.event_watch.pid"
        epid=""
        [ -f "$epf" ] && epid=$(tr -dc '0-9' < "$epf" 2>/dev/null)
        if [ -n "$epid" ] && [ -d "/proc/$epid" ]; then
            echo ok
            exit 0
        fi
        rm -f "$epf" 2>/dev/null
        if command -v setsid >/dev/null 2>&1; then
            TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" setsid sh "$MODDIR/webui.sh" event-watch-daemon < /dev/null > /dev/null 2>&1 &
        else
            ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" event-watch-daemon < /dev/null > /dev/null 2>&1 & )
        fi
        echo ok
        ;;
    get-events)
        printf '@STATUS|统计时间|%s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
        em_pid=""
        if [ -s "$PIDFILE" ]; then
            em_pid=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
        fi
        if [ -n "$em_pid" ] && [ -d "/proc/$em_pid" ]; then
            em_cmd=$(tr '\0' ' ' < "/proc/$em_pid/cmdline" 2>/dev/null)
            case "$em_cmd" in
                *tgproxy/bin/mihomo*|*tgproxy/bin/sing-box*) printf '@STATUS|内核状态|运行中（PID %s）\n' "$em_pid" ;;
                *) printf '@STATUS|内核状态|未运行\n' ;;
            esac
        else
            printf '@STATUS|内核状态|未运行\n'
        fi
        em_ver=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -1 | tr -d '\r')
        em_chname="普通版（mihomo）"
        em_ch_name=$(sed -n 's/^name=//p' "$MODDIR/module.prop" 2>/dev/null | head -1)
        case "$em_ch_name" in
            *eBPF*) em_chname="eBPF 版（sing-box）" ;;
            *) if [ -x "$MODDIR/bin/sing-box" ] && [ ! -x "$MODDIR/bin/mihomo" ]; then em_chname="eBPF 版（sing-box）"; fi ;;
        esac
        printf '@STATUS|当前版本|%s · %s\n' "${em_ver:-未知}" "$em_chname"
        em_hs=$(cat "$DATA/hotfix_state" 2>/dev/null | tr -d '\r\n')
        if [ -n "$em_hs" ]; then
            printf '@STATUS|热修状态|版本 %s · 补丁 %s\n' "${em_hs%%:*}" "${em_hs##*:}"
        else
            printf '@STATUS|热修状态|未应用热修\n'
        fi
        printf '@STATUS|代理端口|127.0.0.1:7890（HTTP / SOCKS5）\n'
        if [ -s "$SUBURL_FILE" ]; then printf '@STATUS|订阅状态|已配置订阅\n'; else printf '@STATUS|订阅状态|未配置订阅\n'; fi
        base_hf=0; base_core=0
        if [ -f "$DATA/.log_clear_base" ]; then
            read -r _bt base_hf base_core < "$DATA/.log_clear_base" 2>/dev/null
            case "$base_hf" in ''|*[!0-9]*) base_hf=0 ;; esac
            case "$base_core" in ''|*[!0-9]*) base_core=0 ;; esac
        fi
        if [ -f "$EVENTS_LOG" ]; then tail -n 300 "$EVENTS_LOG" 2>/dev/null; fi
        if [ -f "$DATA/hotfix.log" ]; then
            tail -n "+$((base_hf + 1))" "$DATA/hotfix.log" 2>/dev/null | awk '
            $3 == "applied" {
                files=$6; sub(/^files=/,"",files);
                ui=$7; sub(/^ui=/,"",ui); ui=(ui=="1"?"界面已刷新":"界面无需刷新");
                rl=$8; sub(/^reload=/,"",rl); rl=(rl=="1"?"已热重载配置":"未重启内核");
                note="";
                for (i=9;i<=NF;i++) note=note (note==""?"":" ") $i;
                sub(/^note=/,"",note);
                printf "%s %s|热修更新|已应用版本 %s 补丁 %s；更新 %s 个文件，%s，%s%s\n", $1, $2, $4, $5, files, ui, rl, (note==""?"":"；说明：" note);
            }' 2>/dev/null
        fi
        if [ -f "$DATA/core.log" ]; then
            em_take=4000
            if [ "$base_core" -gt 0 ]; then
                em_total=$(wc -l < "$DATA/core.log" 2>/dev/null | tr -dc '0-9')
                [ -n "$em_total" ] || em_total=0
                em_take=$((em_total - base_core))
                if [ "$em_take" -lt 0 ]; then em_take=$em_total; fi
                if [ "$em_take" -gt 4000 ]; then em_take=4000; fi
            fi
            if [ "$em_take" -gt 0 ]; then
                tail -n "$em_take" "$DATA/core.log" 2>/dev/null | awk '
function emit_json(line,   ts,msg,det) {
  if (seen_json[line]++) return;
  ts=substr(line,7,19); gsub(/T/," ",ts);
  msg="";
  if (match(line, /msg="[^"]*"/)) msg=substr(line,RSTART+5,RLENGTH-6);
  if (line ~ /sub pull error|initial proxy provider sub error|proxy provider.*error/) {
    printf "%s|订阅异常|订阅拉取或节点加载失败\n", ts; return;
  }
  if (index(line,"level=error") > 0) {
    det=msg;
    if (det ~ /^fswatch: watcher removed/) det="系统应用监听已移除（不影响代理）";
    else if (det ~ /dial .*error:/ || det ~ /error: dial/) det="节点连接失败：" det;
    else if (det == "") det="内核错误";
    else det="内核异常：" det;
    printf "%s|异常|%s\n", ts, det; return;
  }
  if (msg == "Start initial configuration in progress") {
    printf "%s|配置加载|内核开始加载配置（配置重建或热重载）\n", ts; return;
  }
}
function emit_conn(line,   ts,msg,proto,body,detail,li,src,rest,rule,node,dst,mi,rr,ui) {
  ts=substr(line,7,19); gsub(/T/," ",ts);
  msg="";
  if (match(line, /msg="[^"]*"/)) msg=substr(line,RSTART+5,RLENGTH-6);
  proto=""; body=msg;
  if (body ~ /^\[TCP\] /) { proto="TCP"; body=substr(body,7); }
  else if (body ~ /^\[UDP\] /) { proto="UDP"; body=substr(body,7); }
  else return;
  detail=body;
  if (index(body," --> ") > 0) {
    li=index(body," --> ");
    src=substr(body,1,li-1);
    rest=substr(body,li+5);
    rule=""; node=""; dst=rest;
    if (index(rest," match ") > 0) {
      mi=index(rest," match ");
      dst=substr(rest,1,mi-1);
      rr=substr(rest,mi+7);
      if (index(rr," using ") > 0) {
        ui=index(rr," using ");
        rule=substr(rr,1,ui-1);
        node=substr(rr,ui+7);
      } else rule=rr;
    } else if (index(rest," using ") > 0) {
      ui=index(rest," using ");
      dst=substr(rest,1,ui-1);
      node=substr(rest,ui+7);
    }
    detail=src " → " dst;
    if (rule != "") detail=detail "；规则 " rule;
    if (node != "") detail=detail "；节点 " node;
  }
  printf "%s|连接记录|%s %s\n", ts, proto, detail;
}
function emit_svc(line,   ts,msg,outts,n,a,ym,mm,dd,tt,typ,det,ci,raw) {
  if (line !~ /^\[/) return;
  raw=line; sub(/^\[/,"",raw);
  ci=index(raw,"]");
  if (ci > 0) { ts=substr(raw,1,ci-1); msg=substr(raw,ci+1); sub(/^ /,"",msg); } else { ts=""; msg=raw; }
  outts="时间未知";
  if (ts != "") {
    n=split(ts,a,/[ ]+/);
    ym=a[6]; mm=mon[a[2]]; dd=a[3]; tt=a[4];
    if (ym != "" && mm != "" && dd != "" && tt != "") {
      if (length(dd)==1) dd="0" dd;
      outts=ym "-" mm "-" dd " " tt;
    }
  }
  typ=""; det="";
  if (msg ~ /^watchdog: service-missing \(1\/2\)/) { typ="服务守护"; det="后台服务未运行（第 1 次检查）"; }
  else if (msg ~ /^watchdog: service-missing \(2\/2\)/) { typ="服务守护"; det="后台服务未运行（第 2 次检查），即将重启服务"; }
  else if (msg ~ /^watchdog: restart service/) { typ="服务守护"; det="后台服务缺失，已自动重启服务"; }
  else if (msg ~ /^watchdog: pruned uninstalled/) { typ="应用清理"; det="已从代理名单移除已卸载应用"; }
  else if (msg ~ /^phone-protect: cleaned/) { typ="电话保护"; det="已从代理名单移除电话/短信应用"; }
  else if (msg ~ /^network changed:/) { det=msg; sub(/^network changed: /,"",det); sub(/, restart core.*$/,"",det); typ="网络切换"; det="默认网络切换：" det "，已自动重启内核"; }
  else if (msg ~ /^(node check failed twice|health check failed twice)/) { typ="节点检测"; det="连续两次检测无法联网，已自动重启内核"; }
  else if (msg ~ /^(node check failed|health check failed), restart skipped/) { typ="节点检测"; det="节点检测失败，当前处于冷却中，暂不重启"; }
  else if (msg ~ /^build config failed/) { typ="配置生成"; det="配置生成失败"; }
  else if (msg ~ /^missing .* binary/) { typ="内核文件"; det="缺少内核文件：" msg; }
  else if (msg ~ /^hotfix: core still in app cgroup/) { typ="热修更新"; det="内核仍在应用分组，已请求重启服务"; }
  else if (msg ~ /^config error/) { typ="配置生成"; det="配置校验失败"; }
  else if (msg ~ /^no subscription url/) { typ="代理关闭"; det="当前没有订阅地址，未启动内核"; }
  if (typ != "") printf "%s|%s|%s\n", outts, typ, det;
}
BEGIN {
  mon["Jan"]="01"; mon["Feb"]="02"; mon["Mar"]="03"; mon["Apr"]="04"; mon["May"]="05"; mon["Jun"]="06";
  mon["Jul"]="07"; mon["Aug"]="08"; mon["Sep"]="09"; mon["Oct"]="10"; mon["Nov"]="11"; mon["Dec"]="12";
}
{
  line=$0;
  if (line ~ /^time="/) {
    if (line ~ /msg="\[(TCP|UDP)\]/) { nc++; conns[nc]=line; }
    if (index(line,"level=error") > 0) { ne++; errs[ne]=line; }
    if (index(line,"sub pull error") > 0) { ns++; subs[ns]=line; }
    if (index(line,"initial proxy provider sub error") > 0) { ni++; inits[ni]=line; }
    if (index(line,"Start initial configuration in progress") > 0) { nt++; starts[nt]=line; }
  } else if (line ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9:]+.*(inbound\/|outbound\/)/) {
    nb++; sbs[nb]=line;
  } else {
    nsvc++; svcs[nsvc]=line;
  }
}
END {
  st=nsvc-120+1; if (st<1) st=1; for (i=st;i<=nsvc;i++) emit_svc(svcs[i]);
  st=ne-60+1; if (st<1) st=1; for (i=st;i<=ne;i++) emit_json(errs[i]);
  st=ns-20+1; if (st<1) st=1; for (i=st;i<=ns;i++) emit_json(subs[i]);
  st=ni-20+1; if (st<1) st=1; for (i=st;i<=ni;i++) emit_json(inits[i]);
  st=nt-25+1; if (st<1) st=1; for (i=st;i<=nt;i++) emit_json(starts[i]);
  st=nc-60+1; if (st<1) st=1; for (i=st;i<=nc;i++) emit_conn(conns[i]);
  st=nb-30+1; if (st<1) st=1; for (i=st;i<=nb;i++) printf "%s|连接记录|%s\n", substr(sbs[i],1,19), substr(sbs[i],21);
}
                ' 2>/dev/null
            fi
        fi
        ;;
    clear-events)
        : > "$EVENTS_LOG" 2>/dev/null
        chf=0; ccore=0
        if [ -f "$DATA/hotfix.log" ]; then chf=$(wc -l < "$DATA/hotfix.log" 2>/dev/null | tr -dc '0-9'); fi
        if [ -f "$DATA/core.log" ]; then ccore=$(wc -l < "$DATA/core.log" 2>/dev/null | tr -dc '0-9'); fi
        [ -n "$chf" ] || chf=0
        [ -n "$ccore" ] || ccore=0
        printf '%s %s %s\n' "$(date +%s 2>/dev/null)" "$chf" "$ccore" > "$DATA/.log_clear_base" 2>/dev/null
        echo ok
        ;;
    delay-start)
        dpath=${2:-}
        case "$dpath" in
            /group/*) ;;
            *) echo "bad path"; exit 1 ;;
        esac
        case "$dpath" in
            *"'"*|*' '*|*$'\t'*|*$'\r'*) echo "bad path"; exit 1 ;;
        esac
        rm -f "$DATA/.delay_done" "$DATA/.delay_result.json" 2>/dev/null
        if command -v setsid >/dev/null 2>&1; then
            TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" setsid sh "$MODDIR/webui.sh" delay-worker "$dpath" < /dev/null > /dev/null 2>&1 &
        else
            ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" delay-worker "$dpath" < /dev/null > /dev/null 2>&1 & )
        fi
        echo ok
        ;;
    delay-worker)
        for cg in /sys/fs/cgroup/cgroup.procs /dev/memcg/cgroup.procs /dev/cpuset/cgroup.procs /dev/cpuctl/cgroup.procs /dev/blkio/cgroup.procs /dev/freezer/cgroup.procs; do
            if [ -w "$cg" ]; then echo $$ > "$cg" 2>/dev/null; fi
        done
        echo -1000 > "/proc/$$/oom_score_adj" 2>/dev/null
        dpath=${2:-}
        dout="$DATA/.delay_result.tmp.$$"
        rm -f "$dout" 2>/dev/null
        dok=0
        if [ -n "$BB" ]; then
            if "$BB" wget -q -T 12 -O "$dout" "http://$API_HOST:$API_PORT$dpath" 2>/dev/null && [ -s "$dout" ]; then dok=1; fi
        fi
        if [ "$dok" != "1" ]; then
            printf 'GET %s HTTP/1.0\r\nHost: %s:%s\r\n\r\n' "$dpath" "$API_HOST" "$API_PORT" | $NC -w 12 "$API_HOST" "$API_PORT" 2>/dev/null | tr -d '\r' | sed '1,/^$/d' > "$dout"
        fi
        if [ -s "$dout" ]; then mv -f "$dout" "$DATA/.delay_result.json" 2>/dev/null; else rm -f "$dout" 2>/dev/null; fi
        : > "$DATA/.delay_done" 2>/dev/null
        ;;
    delay-status)
        if [ -f "$DATA/.delay_done" ]; then
            echo "@@DONE"
            [ -f "$DATA/.delay_result.json" ] && cat "$DATA/.delay_result.json" 2>/dev/null
            rm -f "$DATA/.delay_done" "$DATA/.delay_result.json" 2>/dev/null
        else
            echo "@@PENDING"
        fi
        ;;
    event-watch-daemon)
        for cg in /sys/fs/cgroup/cgroup.procs /dev/memcg/cgroup.procs /dev/cpuset/cgroup.procs /dev/cpuctl/cgroup.procs /dev/blkio/cgroup.procs /dev/freezer/cgroup.procs; do
            if [ -w "$cg" ]; then echo $$ > "$cg" 2>/dev/null; fi
        done
        echo -1000 > "/proc/$$/oom_score_adj" 2>/dev/null
        echo $$ > "$DATA/.event_watch.pid"
        core_alive() {
            [ -n "$1" ] && [ -d "/proc/$1" ] || return 1
            ccmd=$(tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null)
            case "$ccmd" in *tgproxy/bin/mihomo*|*tgproxy/bin/sing-box*) return 0 ;; esac
            return 1
        }
        last_pid=""
        seen_core=0
        logmark=0
        netbad=0
        tick=0
        if [ -f "$DATA/core.log" ]; then
            logmark=$(wc -l < "$DATA/core.log" 2>/dev/null | tr -dc '0-9')
        fi
        [ -n "$logmark" ] || logmark=0
        if [ -s "$PIDFILE" ]; then
            bp=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
            if core_alive "$bp"; then last_pid="$bp"; seen_core=1; fi
        fi
        while :; do
            if [ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ]; then
                evt_log "代理关闭" "模块已停用或卸载"
                break
            fi
            cur_pid=""
            if [ -s "$PIDFILE" ]; then
                cp=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
                if core_alive "$cp"; then cur_pid="$cp"; fi
            fi
            if [ -n "$last_pid" ] && [ "$cur_pid" != "$last_pid" ]; then
                pe_now=$(cat "$PROXY_ENABLED_FILE" 2>/dev/null | tr -dc '0-9')
                if [ "$pe_now" = "0" ]; then
                    evt_log "代理关闭" "用户已手动关闭代理，代理已停止运行"
                else
                    evt_log "内核关闭" "内核进程已退出（PID $last_pid）"
                    if [ -z "$cur_pid" ]; then
                        if [ -s "$SUBURL_FILE" ]; then
                            evt_log "代理断网" "内核已退出，代理暂时断开"
                        else
                            evt_log "代理关闭" "当前没有订阅，代理已关闭"
                        fi
                    fi
                fi
                last_pid=""
            fi
            if [ -n "$cur_pid" ] && [ -z "$last_pid" ]; then
                if [ "$seen_core" = "1" ]; then
                    evt_log "内核重启" "内核已重新启动（PID $cur_pid）"
                    evt_log "代理重启" "代理已恢复运行"
                else
                    evt_log "内核重启" "内核已启动（PID $cur_pid）"
                fi
                seen_core=1
                last_pid="$cur_pid"
            fi
            tick=$((tick + 1))
            if [ "$tick" -ge 8 ]; then
                tick=0
                if [ -f "$DATA/core.log" ]; then
                    total=$(wc -l < "$DATA/core.log" 2>/dev/null | tr -dc '0-9')
                    [ -n "$total" ] || total=0
                    if [ "$total" -lt "$logmark" ]; then logmark=0; fi
                    if [ "$total" -gt "$logmark" ]; then
                        if tail -n "+$((logmark + 1))" "$DATA/core.log" 2>/dev/null | grep -qE "node check failed twice|node check failed, restart skipped"; then
                            evt_log "代理断网" "节点连通检测失败，当前代理无法联网"
                        fi
                        logmark="$total"
                    fi
                fi
                sig=$(ip route get 8.8.8.8 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p' | head -n 1)
                if [ -z "$sig" ]; then
                    netbad=$((netbad + 1))
                    if [ "$netbad" = 2 ]; then evt_log "代理断网" "设备网络已断开（无默认网络）"; fi
                else
                    netbad=0
                fi
            fi
            sleep 2
        done
        rm -f "$DATA/.event_watch.pid" 2>/dev/null
        ;;
    request-auto-sub)
        : > "$DATA/.auto_sub_pending"
        echo ok
        ;;
    request-restart)
        : > "$DATA/.restart_pending"
        echo ok
        ;;
    net-restart-status)
        if [ -f "$DATA/net_restart_status" ]; then
            st=$(cat "$DATA/net_restart_status" 2>/dev/null)
            printf '%s\n' "$st"
            [ "$st" = "success" ] && rm -f "$DATA/net_restart_status"
        fi
        ;;
    proxy-status)
        if pp=$(proxy_core_pid); then echo "on $pp"; else echo "off"; fi
        ;;
    start-now)
        printf '1' > "$PROXY_ENABLED_FILE" 2>/dev/null
        evt_log "操作记录" "用户打开代理，正在启动代理"
        rm -f "$DATA/.restart_pending" "$DATA/.apply_pending" "$DATA/net_restart_status" "$DATA/net_restart_wait"
        if ! proxy_core_pid >/dev/null 2>&1; then
            sp=""
            if [ -s "$DATA/service.lock/pid" ]; then sp=$(tr -dc '0-9' < "$DATA/service.lock/pid" 2>/dev/null); fi
            if [ -z "$sp" ] || [ ! -d "/proc/$sp" ]; then
                restart_service_bg
            fi
        fi
        echo ok
        ;;
    stop-now)
        printf '0' > "$PROXY_ENABLED_FILE" 2>/dev/null
        evt_log "操作记录" "用户关闭代理，正在停止代理运行"
        rm -f "$DATA/.restart_pending" "$DATA/.apply_pending" "$DATA/net_restart_status" "$DATA/net_restart_wait"
        restart_service_bg
        echo ok
        ;;
    restart-now)
        printf '1' > "$PROXY_ENABLED_FILE" 2>/dev/null
        evt_log "操作记录" "用户点击“重启代理”，正在重启服务与内核"
        rm -f "$DATA/.restart_pending" "$DATA/.apply_pending" "$DATA/net_restart_status" "$DATA/net_restart_wait"
        if command -v setsid >/dev/null 2>&1; then
            setsid sh "$MODDIR/service-ctl.sh" restart </dev/null >/dev/null 2>&1 &
        else
            sh "$MODDIR/service-ctl.sh" restart </dev/null >/dev/null 2>&1 &
        fi
        echo ok
        ;;
    get-rules)
        echo "cn_direct=$(cat "$RULE_CN_FILE" 2>/dev/null || echo 1)"
        echo "direct_b64=$(rule_encode_file "$RULE_DIRECT_FILE" | tr -d '\n')"
        echo "proxy_b64=$(rule_encode_file "$RULE_PROXY_FILE" | tr -d '\n')"
        echo "reject_b64=$(rule_encode_file "$RULE_REJECT_FILE" | tr -d '\n')"
        echo "dns_safe=$(cat "$DATA/dns_safe" 2>/dev/null || echo 1)"
        echo "app_proxy_b64=$(rule_encode_file "$APP_PROXY_FILE" | tr -d '\n')"
        echo "app_direct_b64=$(rule_encode_file "$APP_DIRECT_FILE" | tr -d '\n')"
        ;;
    set-rule-switch)
        which=${2:-}; v=${3:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        case "$which" in
            cn) printf '%s' "$v" > "$RULE_CN_FILE" ;;
            dns) printf '%s' "$v" > "$DATA/dns_safe" ;;
            *) echo "bad switch"; exit 1 ;;
        esac
        evt_log "配置应用" "规则开关已保存，正在后台应用"
        rm -f "$DATA/.rules_apply_result" 2>/dev/null
        echo ok
        if [ -s "$SUBURL_FILE" ]; then
            if command -v setsid >/dev/null 2>&1; then
                TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" setsid sh "$MODDIR/webui.sh" apply-rules-async < /dev/null > /dev/null 2>&1 &
            else
                ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" apply-rules-async < /dev/null > /dev/null 2>&1 & )
            fi
        fi
        ;;
    set-rules)
        cn=${2:-0}; d=${3:-}; p=${4:-}; r=${5:-}; dns=${6:-0}; ap=${7:-}; ad=${8:-}
        [ "$cn" = "1" ] || cn=0
        rule_write_list "$RULE_DIRECT_FILE" "$d" || { echo "invalid direct rule"; exit 1; }
        rule_write_list "$RULE_PROXY_FILE" "$p" || { echo "invalid proxy rule"; exit 1; }
        rule_write_list "$RULE_REJECT_FILE" "$r" || { echo "invalid reject rule"; exit 1; }
        rule_write_list "$APP_PROXY_FILE" "$ap" || { echo "invalid app proxy rule"; exit 1; }
        rule_write_list "$APP_DIRECT_FILE" "$ad" || { echo "invalid app direct rule"; exit 1; }
        printf '%s' "$cn" > "$RULE_CN_FILE"
        [ "$dns" = "1" ] || dns=0
        printf '%s' "$dns" > "$DATA/dns_safe"
        evt_log "配置应用" "规则已保存，正在后台应用"
        rm -f "$DATA/.rules_apply_result" 2>/dev/null
        echo ok
        if [ -s "$SUBURL_FILE" ]; then
            if command -v setsid >/dev/null 2>&1; then
                TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" setsid sh "$MODDIR/webui.sh" apply-rules-async < /dev/null > /dev/null 2>&1 &
            else
                ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" apply-rules-async < /dev/null > /dev/null 2>&1 & )
            fi
        fi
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
    list-apps)
        pm list packages -3 2>/dev/null | sed 's/^package://' | sed 's/^/user\t/'
        pm list packages -s 2>/dev/null | sed 's/^package://' | sed 's/^/system\t/'
        ;;
    get-app-modes)
        [ -f "$APP_PROXY_FILE" ] && sed 's/^/proxy\t/' "$APP_PROXY_FILE" 2>/dev/null
        [ -f "$APP_DIRECT_FILE" ] && sed 's/^/direct\t/' "$APP_DIRECT_FILE" 2>/dev/null
        [ -f "$RULE_APPS_FILE" ] && sed 's/^/rule\t/' "$RULE_APPS_FILE" 2>/dev/null
        ;;
    set-app-modes)
        proxyb64=${2:-}; directb64=${3:-}; ruleb64=${4:-}; allb64=${5:-}
        app_list_write "$APP_PROXY_FILE" "$proxyb64" || { echo "invalid proxy app"; exit 1; }
        app_list_write "$APP_DIRECT_FILE" "$directb64" || { echo "invalid direct app"; exit 1; }
        app_list_write "$RULE_APPS_FILE" "$ruleb64" || { echo "invalid rule app"; exit 1; }
        if [ -n "$allb64" ]; then
            app_list_write "$ALL_APPS_FILE" "$allb64" || { echo "invalid all app"; exit 1; }
        fi
        strip_phone_file "$APP_PROXY_FILE"
        strip_phone_file "$RULE_APPS_FILE"
        {
            cat "$APP_PROXY_FILE" 2>/dev/null
            cat "$RULE_APPS_FILE" 2>/dev/null
        } | awk 'NF && !seen[$0]++' > "$APPS_FILE"
        if [ -s "$SUBURL_FILE" ] && rebuild && try_tun_patch; then
            rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
            evt_log "配置应用" "应用名单已生效（仅重建 TUN，未重载节点）"
        else
            apply_config_now
        fi
        echo ok
        ;;
    save-app-modes)
        proxyb64=${2:-}; directb64=${3:-}; ruleb64=${4:-}; allb64=${5:-}
        app_list_write_fast "$APP_PROXY_FILE" "$proxyb64" || { echo "invalid proxy app"; exit 1; }
        app_list_write_fast "$APP_DIRECT_FILE" "$directb64" || { echo "invalid direct app"; exit 1; }
        app_list_write_fast "$RULE_APPS_FILE" "$ruleb64" || { echo "invalid rule app"; exit 1; }
        if [ -n "$allb64" ]; then
            app_list_write_fast "$ALL_APPS_FILE" "$allb64" || { echo "invalid all app"; exit 1; }
        fi
        strip_phone_file_fast "$APP_PROXY_FILE"
        strip_phone_file_fast "$RULE_APPS_FILE"
        {
            cat "$APP_PROXY_FILE" 2>/dev/null
            cat "$RULE_APPS_FILE" 2>/dev/null
        } | awk 'NF && !seen[$0]++' > "$APPS_FILE"
        evt_log "配置应用" "应用名单已保存，正在后台应用"
        echo ok
        if [ -s "$SUBURL_FILE" ]; then
            if command -v setsid >/dev/null 2>&1; then
                TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" setsid sh "$MODDIR/webui.sh" apply-async < /dev/null > /dev/null 2>&1 &
            else
                ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" apply-async < /dev/null > /dev/null 2>&1 & )
            fi
        fi
        ;;
    apply-async)
        if [ "$(proxy_enabled_state)" = "0" ]; then
            rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
            evt_log "配置应用" "代理已关闭，配置将在打开代理时自动应用"
            exit 0
        fi
        for cg in /sys/fs/cgroup/cgroup.procs /dev/memcg/cgroup.procs /dev/cpuset/cgroup.procs /dev/cpuctl/cgroup.procs /dev/blkio/cgroup.procs /dev/freezer/cgroup.procs; do
            if [ -w "$cg" ]; then echo $$ > "$cg" 2> /dev/null; fi
        done
        echo -1000 > "/proc/$$/oom_score_adj" 2> /dev/null
        if [ -s "$SUBURL_FILE" ] && rebuild && try_tun_patch; then
            rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
            evt_log "配置应用" "应用名单已保存，TUN 名单已即时更新"
        elif [ -s "$SUBURL_FILE" ] && try_mihomo_reload; then
            rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
            evt_log "配置应用" "应用名单已保存，后台热重载生效"
        else
            : > "$DATA/.apply_pending"
            evt_log "配置应用" "应用名单已保存，TUN 更新失败，已交给后台重试"
        fi
        ;;
    apply-rules-async)
        if [ "$(proxy_enabled_state)" = "0" ]; then
            rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
            printf 'ok %s' "$(date +%s)" > "$DATA/.rules_apply_result" 2>/dev/null
            evt_log "配置应用" "代理已关闭，规则将在打开代理时自动应用"
            exit 0
        fi
        for cg in /sys/fs/cgroup/cgroup.procs /dev/memcg/cgroup.procs /dev/cpuset/cgroup.procs /dev/cpuctl/cgroup.procs /dev/blkio/cgroup.procs /dev/freezer/cgroup.procs; do
            if [ -w "$cg" ]; then echo $$ > "$cg" 2>/dev/null; fi
        done
        echo -1000 > "/proc/$$/oom_score_adj" 2>/dev/null
        if apply_config_now; then
            printf 'ok %s' "$(date +%s)" > "$DATA/.rules_apply_result" 2>/dev/null
        else
            printf 'fail %s' "$(date +%s)" > "$DATA/.rules_apply_result" 2>/dev/null
        fi
        ;;
    rules-apply-result)
        cat "$DATA/.rules_apply_result" 2>/dev/null
        ;;
    get-apps)
        cat "$APPS_FILE" 2>/dev/null
        ;;
    remove-app-now)
        b64=${2:-}
        pkg=$(decode_b64 "$b64" 2>/dev/null | tr -d '\r\n')
        case "$pkg" in
            ''|*[!A-Za-z0-9._]*) echo "invalid app"; exit 1 ;;
        esac
        for f in "$APPS_FILE" "$APP_PROXY_FILE"; do
            [ -f "$f" ] || continue
            tmp="$f.$$"
            : > "$tmp"
            while IFS= read -r line; do
                [ "$line" = "$pkg" ] && continue
                [ -n "$line" ] && printf '%s\n' "$line" >> "$tmp"
            done < "$f"
            mv -f "$tmp" "$f"
        done
        if [ -s "$SUBURL_FILE" ] && rebuild && try_tun_patch; then
            rm -f "$DATA/.restart_pending" "$DATA/.apply_pending"
            evt_log "配置应用" "应用已移除并更新 TUN 名单（未重载节点）"
        else
            apply_config_now
        fi
        echo ok
        ;;
    set-apps)
        b64=${2:-}
        allb64=${3:-}
        allfile="$DATA/all_apps.txt"
        if [ -n "$allb64" ]; then
            tmpall="$DATA/.allapps.$$"
            if decode_b64 "$allb64" > "$tmpall" 2>/dev/null; then
                printf '\n' >> "$tmpall"
                : > "$DATA/.allapps.valid.$$"
                while IFS= read -r pkg; do
                    pkg=$(printf '%s' "$pkg" | tr -d '\r')
                    [ -n "$pkg" ] || continue
                    case "$pkg" in *[!A-Za-z0-9._]*) continue ;; esac
                    printf '%s\n' "$pkg" >> "$DATA/.allapps.valid.$$"
                done < "$tmpall"
                mv -f "$DATA/.allapps.valid.$$" "$allfile"
            fi
            rm -f "$tmpall"
        fi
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
        strip_phone_file "$valid"
        mv -f "$valid" "$APPS_FILE" || { rm -f "$valid" "$backup"; echo "write failed"; exit 1; }
        # 还没添加订阅时，仅保存名单；等有订阅后启动内核会自动带上
        if [ ! -s "$SUBURL_FILE" ]; then
            rm -f "$backup"
            echo "ok"
            exit 0
        fi
        rm -f "$backup"
        apply_config_now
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
    apply)
        if [ "$(proxy_enabled_state)" = "0" ]; then
            rm -f "$DATA/.apply_pending" "$DATA/.restart_pending"
            echo ok
            exit 0
        fi
        wc -l < "$DATA/core.log" > "$SUB_ERROR_MARK" 2>/dev/null || true
        if ! rebuild; then
            echo "config error"
            exit 1
        fi
        if try_mihomo_reload; then
            evt_log "配置应用" "后台配置应用完成，已热重载生效"
            echo ok
            exit 0
        fi
        restart_service
        evt_log "配置应用" "后台应用时热重载失败，已重启服务兜底"
        echo ok
        ;;
    refresh-sub)
        if [ ! -s "$SUBURL_FILE" ]; then
            echo "no subscription"
            exit 1
        fi
        wc -l < "$DATA/core.log" > "$SUB_ERROR_MARK" 2>/dev/null || true
        rm -f "$DATA/sub.yaml" "$DATA/sub.yaml.tmp" "$DATA/sub.yaml.bak"
        evt_log "订阅更新" "已请求刷新订阅，正在后台更新"
        : > "$DATA/.apply_pending"
        echo ok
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
    hotfix-run)
        hotfix_run "${2:-}"
        echo "ok"
        ;;
    post-update-cleanup)
        rev=$(cat "$MODDIR/.cleanup_rev" 2>/dev/null | tr -d '\r\n')
        if [ "$rev" != "30" ]; then
            TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/cleanup-data.sh" --update >/dev/null 2>&1
            restart_service
        fi
        echo ok
        ;;
    request-hotfix)
        mkdir -p "$DATA" 2>/dev/null
        : > "$DATA/.hotfix_pending"
        echo "ok"
        ;;
    get-hotfix)
        if [ -s "$DATA/hotfix_result" ]; then cat "$DATA/hotfix_result"; else echo "none"; fi
        ;;
    hotfix-status)
        printf 'channel=%s version=%s patch=%s\n' "$(current_channel)" "$(current_version)" "$(hf_applied_patch)"
        [ -s "$DATA/hotfix_result" ] && printf 'last=%s\n' "$(cat "$DATA/hotfix_result" 2>/dev/null)"
        [ -s "$DATA/hotfix.log" ] && tail -n 5 "$DATA/hotfix.log"
        ;;
    hotfix-rollback)
        hotfix_rollback
        ;;
    get-flags)
        v=$(cat "$NET_AUTO_FILE" 2>/dev/null)
        case "$v" in 0) echo "net_auto=0" ;; *) echo "net_auto=1" ;; esac
        v=$(cat "$HOTSPOT_FILE" 2>/dev/null)
        [ "$v" = "1" ] && echo "hotspot=1" || echo "hotspot=0"
        v=$(cat "$AUTO_SUB_FILE" 2>/dev/null)
        [ "$v" = "1" ] && echo "auto_sub=1" || echo "auto_sub=0"
        v=$(cat "$AUTO_UPDATE_FILE" 2>/dev/null)
        [ "$v" = "1" ] && echo "auto_update=1" || echo "auto_update=0"
        v=$(cat "$IPV6_FILE" 2>/dev/null | tr -d '\r\n')
        [ "$v" = "1" ] && echo "ipv6=1" || echo "ipv6=0"
        v=$(cat "$AD_BLOCK_FILE" 2>/dev/null)
        [ "$v" = "1" ] && echo "ad_block=1" || echo "ad_block=0"
        v=$(cat "$POWER_SAVE_FILE" 2>/dev/null)
        [ "$v" = "1" ] && echo "power_save=1" || echo "power_save=0"
        v=$(cat "$TOLERANCE_FILE" 2>/dev/null)
        case "$v" in 100|200) echo "tolerance=$v" ;; *) echo "tolerance=50" ;; esac
        v=$(cat "$NEW_APP_POLICY_FILE" 2>/dev/null)
        case "$v" in proxy|rule) echo "new_app_policy=$v" ;; *) echo "new_app_policy=direct" ;; esac
        ;;
    set-auto-update)
        v=${2:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        printf '%s' "$v" > "$AUTO_UPDATE_FILE"
        echo "ok"
        ;;
    set-ipv6)
        v=${2:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        mkdir -p "$DATA" 2>/dev/null
        tmp="$IPV6_FILE.tmp.$$"
        if printf '%s\n' "$v" > "$tmp" 2>/dev/null && mv -f "$tmp" "$IPV6_FILE" 2>/dev/null; then
            if [ "$(cat "$IPV6_FILE" 2>/dev/null | tr -d '\r\n')" != "$v" ]; then
                printf '%s\n' "$v" > "$IPV6_FILE" 2>/dev/null
            fi
        else
            rm -f "$tmp" 2>/dev/null
            echo "write failed"
            exit 1
        fi
        if [ "$(cat "$IPV6_FILE" 2>/dev/null | tr -d '\r\n')" != "$v" ]; then echo "write failed"; exit 1; fi
        : > "$DATA/.apply_pending"
        echo "ok"
        ;;
    set-ad-block)
        v=${2:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        printf '%s' "$v" > "$AD_BLOCK_FILE"
        : > "$DATA/.apply_pending"
        echo "ok"
        ;;
    set-tolerance)
        v=${2:-}
        case "$v" in 50|100|200) ;; *) echo "bad value"; exit 1 ;; esac
        printf '%s' "$v" > "$TOLERANCE_FILE"
        : > "$DATA/.apply_pending"
        echo "ok"
        ;;
    set-power-save)
        v=${2:-}
        case "$v" in 0|1) ;; *) echo "bad value"; exit 1 ;; esac
        printf '%s' "$v" > "$POWER_SAVE_FILE"
        : > "$DATA/.apply_pending"
        echo "ok"
        ;;
    set-new-app-policy)
        v=${2:-}
        case "$v" in direct|proxy|rule) ;; *) echo "bad value"; exit 1 ;; esac
        printf '%s' "$v" > "$NEW_APP_POLICY_FILE"
        echo "ok"
        ;;
    power-watch)
        flag=$(cat "$POWER_SAVE_FILE" 2>/dev/null)
        [ "$flag" = "1" ] || exit 0
        st=0
        dumpsys battery 2>/dev/null | grep -Eq '^[[:space:]]*(AC|USB|Wireless) powered: true' && st=1
        lp=$(settings get global low_power 2>/dev/null)
        [ "$lp" = "1" ] && st=1
        prev=$(cat "$DATA/power_save_state" 2>/dev/null)
        if [ "$st" != "$prev" ]; then
            printf '%s' "$st" > "$DATA/power_save_state"
            : > "$DATA/.apply_pending"
        fi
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
        printf '%s' "$v" > "$HOTSPOT_FILE"
        : > "$DATA/.apply_pending"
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
        : > "$DATA/.apply_pending"
        echo "ok"
        ;;
    sub-error)
        total=$(wc -l < "$DATA/core.log" 2>/dev/null || echo 0)
        mark=$(cat "$SUB_ERROR_MARK" 2>/dev/null | tr -dc '0-9')
        [ -n "$mark" ] || mark=0
        [ "$mark" -le "$total" ] 2>/dev/null || mark=0
        tail -n "+$((mark + 1))" "$DATA/core.log" 2>/dev/null | grep -E 'sub pull error|initial proxy provider sub error|proxy provider.*error|403 Forbidden|404 Not Found' | tail -n 5
        ;;
    *)
        echo "unknown command"
        exit 1
        ;;
esac
