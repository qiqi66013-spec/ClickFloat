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
__phone_changed=0
strip_phone_list "$DATA/tun_apps.txt" && __phone_changed=1
strip_phone_list "$DATA/app_proxy.txt"
strip_phone_list "$DATA/rule_apps.txt"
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
    sleep 2
done
rm -f "$PIDFILE"
