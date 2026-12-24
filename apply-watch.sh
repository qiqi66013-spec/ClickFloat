#!/system/bin/sh
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

# ColorOS 等系统会冻结后台应用的整个 cgroup。通过 KernelSU WebUI 点“重启代理”时，
# 新进程会继承 KernelSU 应用的 cgroup（/apps/uid_xxxx），离开 WebUI 几秒后连同
# sing-box 一起被冻结（API/TUN 卡死、代理断网）。这里先把自己移到根 cgroup，
# 后面拉起的 service.sh / watcher / sing-box 都会继承根 cgroup，不再被冻结。
escape_app_cgroup() {
    # Android/ColorOS 把 App 的内存/调度控制放在 v1 控制器（/dev/memcg、/dev/cpuset、/dev/cpuctl 等），
    # 旧逻辑只写 cgroup v2 的 /sys/fs/cgroup/cgroup.procs，进程仍留在 App 的 memory/cpuset 组里，
    # 锁屏几小时后会被系统按 App 组冻结/回收。这里把 v2 与 v1 全部移到根组并设为不可杀。
    for target in /sys/fs/cgroup/cgroup.procs /dev/memcg/cgroup.procs /dev/cpuset/cgroup.procs /dev/cpuctl/cgroup.procs /dev/blkio/cgroup.procs /dev/freezer/cgroup.procs; do
        if [ -w "$target" ]; then
            echo "$$" > "$target" 2>/dev/null
        fi
    done
    echo -1000 > "/proc/$$/oom_score_adj" 2>/dev/null
    return 0
}
escape_app_cgroup
MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
PIDFILE="$DATA/apply-watch.pid"
LOG="$DATA/core.log"
CORE_PIDFILE="$DATA/sing-box.pid"
CORE_NEEDLE="bin/sing-box"
PKG_LIST_FILE=${TGPROXY_PKG_LIST:-/data/system/packages.list}
BB=""
for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox; do
    if [ -x "$b" ]; then BB="$b"; break; fi
done
if [ -f "$PIDFILE" ]; then
    old=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then
        oldcmd=$(timeout 1 dd if="/proc/$old/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
        case "$oldcmd" in
            *apply-watch.sh*) exit 0 ;;
        esac
    fi
fi
echo "$$" > "$PIDFILE" 2>/dev/null
# 热修自愈：热修替换 apply-watch.sh 后旧 watcher 会 exec 新脚本。
# 若 watcher 自身已成功脱离 App cgroup，但旧 service.sh 启动的内核仍在 /apps/ 组里，
# 触发一次服务重启，让新版 service.sh 把 service/watcher/内核全部带出 App 组。
# 若 escape 本身失败（仍在 /apps/），不触发，避免重启循环。
if ! grep -q '/apps/' "/proc/$$/cgroup" 2>/dev/null; then
    __corep=$(cat "$DATA/sing-box.pid" 2>/dev/null)
    if [ -n "$__corep" ] && grep -q '/apps/' "/proc/$__corep/cgroup" 2>/dev/null; then
        : > "$DATA/.restart_pending"
        echo "[$(date)] hotfix: core still in app cgroup, request service restart" >> "$DATA/core.log" 2>/dev/null
    fi
fi
# 电话保护：清理名单里已有的电话/短信/IMS 包（覆盖各品牌包名）
strip_phone_list() {
    sf="$1"
    [ -f "$sf" ] || return 1
    stmp="$sf.ph.$$"
    : > "$stmp" 2>/dev/null || return 1
    while IFS= read -r sp; do
        sp=$(printf '%s' "$sp" | tr -d '\r')
        [ -n "$sp" ] || continue
        case "$(printf '%s' "$sp" | tr 'A-Z' 'a-z')" in
            *dialer*|*.phone|*phone.*|com.android.phone|*telecom*|*telephony*|*incallui*|*callservice*|*calllog*|*mms*|*simapp*|*simtoolkit*|*volte*|*vonr*|*contacts*|*ims*|com.android.stk|*ovoicemanager*|*aicall*|*newcall*|*phonenoareainquire*) continue ;;
        esac
        printf '%s\n' "$sp" >> "$stmp"
    done < "$sf"
    if ! cmp -s "$sf" "$stmp" 2>/dev/null; then
        mv -f "$stmp" "$sf" 2>/dev/null
        return 0
    fi
    rm -f "$stmp" 2>/dev/null
    return 1
}

# ---- patch 8: watcher 作为最后看门狗（service.sh 在时由它巡检；service.sh 消失时兜底拉起）----
svc_alive() {
    lp=$(cat "$DATA/service.lock/pid" 2>/dev/null | tr -dc '0-9')
    if [ -n "$lp" ] && [ -d "/proc/$lp" ]; then
        lc=$(timeout 1 dd if="/proc/$lp/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
        case "$lc" in *service.sh*) return 0 ;; esac
    fi
    return 1
}

core_alive() {
    cp=$(cat "$CORE_PIDFILE" 2>/dev/null | tr -dc '0-9')
    [ -n "$cp" ] && [ -d "/proc/$cp" ] || return 1
    cc=$(timeout 1 dd if="/proc/$cp/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
    case "$cc" in *"$CORE_NEEDLE"*) return 0 ;; esac
    return 1
}

api_ok_wd() {
    [ -n "$BB" ] || return 0
    "$BB" wget -q -T 3 -O /dev/null "http://127.0.0.1:9095/version" >/dev/null 2>&1
}

installed_pkgs() {
    ilout="$1"
    : > "$ilout" 2>/dev/null || return 1
    if [ -r "$PKG_LIST_FILE" ]; then
        cut -d' ' -f1 "$PKG_LIST_FILE" 2>/dev/null | grep -E '^[A-Za-z0-9._]+$' > "$ilout"
    fi
    if [ ! -s "$ilout" ]; then
        (pm list packages 2>/dev/null || cmd package list packages 2>/dev/null) | sed 's/^package://' | grep -E '^[A-Za-z0-9._]+$' > "$ilout"
    fi
    [ -s "$ilout" ]
}

strip_missing_list() {
    msf="$1"
    [ -f "$msf" ] || return 1
    mil="$DATA/.installed.$$"
    installed_pkgs "$mil" || { rm -f "$mil" 2>/dev/null; return 1; }
    mtmp="$msf.miss.$$"
    : > "$mtmp" 2>/dev/null || { rm -f "$mil" "$mtmp" 2>/dev/null; return 1; }
    mchanged=0
    while IFS= read -r msp; do
        msp=$(printf '%s' "$msp" | tr -d '\r')
        [ -n "$msp" ] || continue
        if grep -qxF "$msp" "$mil"; then
            printf '%s\n' "$msp" >> "$mtmp"
        else
            mchanged=1
        fi
    done < "$msf"
    rm -f "$mil" 2>/dev/null
    if [ "$mchanged" = "1" ]; then
        mv -f "$mtmp" "$msf" 2>/dev/null
        return 0
    fi
    rm -f "$mtmp" 2>/dev/null
    return 1
}

__phone_changed=0
strip_phone_list "$DATA/tun_apps.txt" && __phone_changed=1
strip_phone_list "$DATA/app_proxy.txt"
strip_phone_list "$DATA/rule_apps.txt"
strip_missing_list "$DATA/tun_apps.txt" && { : > "$DATA/.apply_pending"; echo "[$(date)] watchdog: pruned uninstalled packages from tun_apps" >> "$LOG" 2>/dev/null; }
if [ "$__phone_changed" = "1" ]; then
    : > "$DATA/.apply_pending"
    echo "[$(date)] phone-protect: cleaned telephony packages from tun_apps" >> "$DATA/core.log" 2>/dev/null
fi
# patch 3 首次运行：强制重启一次，确保按新名单重建后的配置立即生效
if [ "$(cat "$DATA/hotfix_state" 2>/dev/null | tr -d '\r\n')" = "5.9.10:3" ] && [ ! -f "$DATA/.p3_restart_done" ]; then
    : > "$DATA/.p3_restart_done"
    : > "$DATA/.restart_pending"
fi
WATCH_STAMP=$(stat -c %Y "$MODDIR/apply-watch.sh" 2>/dev/null)
pw_tick=0
hf_tick=870
wd_tick=0
wd_fail=0
wd_until=0
while [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]; do
    cur_stamp=$(stat -c %Y "$MODDIR/apply-watch.sh" 2>/dev/null)
    if [ -n "$cur_stamp" ] && [ "$cur_stamp" != "$WATCH_STAMP" ]; then
        exec sh "$MODDIR/apply-watch.sh"
    fi
    if [ -f "$DATA/.restart_pending" ]; then
        rm -f "$DATA/.restart_pending"
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/service-ctl.sh" restart >/dev/null 2>&1
        sleep 1
        continue
    fi
    if [ -f "$DATA/.auto_sub_pending" ]; then
        rm -f "$DATA/.auto_sub_pending"
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" auto-sub >/dev/null 2>&1
        sleep 1
        continue
    fi
    if [ -f "$DATA/.update_pending" ]; then
        rm -f "$DATA/.update_pending"
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" check-update > "$DATA/update_check_result.json" 2>/dev/null
        sleep 1
        continue
    fi
    if [ -f "$DATA/.diagnose_pending" ]; then
        rm -f "$DATA/.diagnose_pending"
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" diagnose > "$DATA/diagnose_result.txt" 2>&1
        sleep 1
        continue
    fi
    if [ -f "$DATA/.apply_pending" ]; then
        rm -f "$DATA/.apply_pending"
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" apply >/dev/null 2>&1
        sleep 1
        continue
    fi
    if [ -f "$DATA/.hotfix_pending" ]; then
        rm -f "$DATA/.hotfix_pending"
        ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" hotfix-run force >/dev/null 2>&1 ) &
        sleep 1
        continue
    fi
    if [ -f "$DATA/.autoupd_pending" ]; then
        rm -f "$DATA/.autoupd_pending"
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" do-auto-update >/dev/null 2>&1
        sleep 1
        continue
    fi
    if [ -f "$DATA/.switch_edition_pending" ]; then
        rm -f "$DATA/.switch_edition_pending"
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" do-switch-edition >/dev/null 2>&1
        sleep 1
        continue
    fi
    pw_tick=$((pw_tick + 1))
    if [ "$pw_tick" -ge 15 ]; then
        pw_tick=0
        TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" power-watch >/dev/null 2>&1
    fi
    hf_tick=$((hf_tick + 1))
    if [ "$hf_tick" -ge 900 ]; then
        hf_tick=0
        ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" hotfix-run >/dev/null 2>&1 ) &
    fi
    wd_tick=$((wd_tick + 1))
    if [ "$wd_tick" -ge 10 ]; then
        wd_tick=0
        wd_now=$(date +%s 2>/dev/null | tr -dc '0-9')
        [ -n "$wd_now" ] || wd_now=0
        if [ "$wd_now" -ge "$wd_until" ]; then
            wd_reason=""
            if ! svc_alive; then wd_reason="service-missing"
            elif ! core_alive; then wd_reason="core-missing"
            elif ! api_ok_wd; then wd_reason="api-down"
            fi
            if [ -n "$wd_reason" ]; then
                wd_fail=$((wd_fail + 1))
                echo "[$(date)] watchdog: $wd_reason ($wd_fail/2)" >> "$LOG" 2>/dev/null
                if [ "$wd_fail" -ge 2 ]; then
                    wd_fail=0
                    wd_until=$((wd_now + 90))
                    echo "[$(date)] watchdog: restart service ($wd_reason)" >> "$LOG" 2>/dev/null
                    if command -v setsid >/dev/null 2>&1; then
                        setsid sh "$MODDIR/service-ctl.sh" restart </dev/null >/dev/null 2>&1 &
                    else
                        sh "$MODDIR/service-ctl.sh" restart </dev/null >/dev/null 2>&1 &
                    fi
                fi
            else
                wd_fail=0
            fi
        fi
    fi
    sleep 2
done
rm -f "$PIDFILE"
