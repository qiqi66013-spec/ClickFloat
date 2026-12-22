#!/system/bin/sh
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

# ColorOS 等系统会冻结后台应用的整个 cgroup。通过 KernelSU WebUI 点“重启代理”时，
# 新进程会继承 KernelSU 应用的 cgroup（/apps/uid_xxxx），离开 WebUI 几秒后连同
# sing-box 一起被冻结（API/TUN 卡死、代理断网）。这里先把自己移到根 cgroup，
# 后面拉起的 service.sh / watcher / sing-box 都会继承根 cgroup，不再被冻结。
escape_app_cgroup() {
    cg=$(cat "/proc/$$/cgroup" 2>/dev/null | tail -n 1)
    [ -n "$cg" ] || return 0
    case "$cg" in
        "0::/") return 0 ;;
    esac
    for target in /sys/fs/cgroup/cgroup.procs /sys/fs/cgroup/system/uid_0/cgroup.procs; do
        if [ -w "$target" ]; then
            if echo "$$" > "$target" 2>/dev/null; then
                return 0
            fi
        fi
    done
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
        ( TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/webui.sh" hotfix-run >/dev/null 2>&1 ) &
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
