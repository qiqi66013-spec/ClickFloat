#!/system/bin/sh
# 管理本模块的 service 循环和 sing-box 实例，避免多个旧实例抢端口/TUN。
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
BIN="$MODDIR/bin/sing-box"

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

# 查找进程用 pgrep（busybox 优先，其次系统 toybox）。
# 不再用 shell for 循环逐个 fork 去读 /proc/[0-9]*/cmdline：Android 的 mksh 在
# 高频 fork 下会偶发卡在信号处理里，导致重启服务一直不返回，旧的 sing-box/TUN 残留，
# 切换应用模式看起来“不生效”。
PGREP=""
for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/bin/pgrep; do
    if [ -x "$b" ]; then
        case "$b" in
            *busybox) PGREP="$b pgrep" ;;
            *) PGREP="$b" ;;
        esac
        break
    fi
done

# 记录自己和所有祖先进程，cleanup 时不能杀到调用者
ancestors=""
p=$$
i=0
while [ "$i" -lt 12 ] && [ "$p" != "1" ]; do
    ppid=$(timeout 1 grep '^PPid:' "/proc/$p/status" 2>/dev/null | tr -dc '0-9')
    [ -n "$ppid" ] || break
    ancestors="$ancestors $ppid"
    p=$ppid
    i=$((i + 1))
done

is_ancestor() {
    case " $ancestors " in
        *" $1 "*) return 0 ;;
    esac
    return 1
}

# kill_pattern PATTERN KEEP_ANCESTORS
kill_pattern() {
    pat="$1"; keep="$2"
    [ -n "$PGREP" ] || return 1
    $PGREP -f "$pat" 2>/dev/null | while IFS= read -r pid; do
        [ -n "$pid" ] || continue
        [ "$pid" = "$$" ] && continue
        if [ "$keep" = "1" ] && is_ancestor "$pid"; then continue; fi
        kill -9 "$pid" 2>/dev/null
    done
    return 0
}

# 没有 pgrep 时的兜底：只按 PID 文件清理，避免整表遍历 /proc
kill_by_pidfile() {
    pf="$1"; needle="$2"; keep="$3"
    [ -f "$pf" ] || return 0
    pid=$(tr -dc '0-9' < "$pf" 2>/dev/null)
    [ -n "$pid" ] || return 0
    [ -d "/proc/$pid" ] || return 0
    [ "$pid" = "$$" ] && return 0
    if [ "$keep" = "1" ] && is_ancestor "$pid"; then return 0; fi
    cmd=$(timeout 1 dd if="/proc/$pid/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
    case "$cmd" in
        *"$needle"*) kill -9 "$pid" 2>/dev/null ;;
    esac
}

kill_service_loops() {
    keep="$1"
    if [ -n "$PGREP" ]; then
        kill_pattern "$MODDIR/service.sh" "$keep"
        kill_pattern "/tgproxy/service.sh" "$keep"
    else
        kill_by_pidfile "$DATA/service.lock/pid" "service.sh" "$keep"
    fi
}

kill_watcher() {
    keep="$1"
    if [ -n "$PGREP" ]; then
        kill_pattern "$MODDIR/apply-watch.sh" "$keep"
        kill_pattern "/tgproxy/apply-watch.sh" "$keep"
    fi
    kill_by_pidfile "$DATA/apply-watch.pid" "apply-watch.sh" "$keep"
    rm -f "$DATA/apply-watch.pid"
}

kill_cores() {
    # 普通版与 eBPF 版共用模块 ID，升级/互转时必须同时清理两种内核，避免旧内核残留抢占端口/TUN
    if [ -n "$PGREP" ]; then
        kill_pattern "$MODDIR/bin/mihomo" ""
        kill_pattern "/tgproxy/bin/mihomo" ""
        kill_pattern "$MODDIR/bin/sing-box" ""
        kill_pattern "/tgproxy/bin/sing-box" ""
    fi
    kill_by_pidfile "$DATA/mihomo.pid" "bin/mihomo" ""
    kill_by_pidfile "$DATA/sing-box.pid" "bin/sing-box" ""
    rm -f "$DATA/mihomo.pid" "$DATA/sing-box.pid"
}

start_service() {
    [ -f "$MODDIR/service.sh" ] || return 1
    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/service.sh" < /dev/null > /dev/null 2>&1 &
        return 0
    fi
    if command -v nohup >/dev/null 2>&1; then
        nohup sh "$MODDIR/service.sh" < /dev/null > /dev/null 2>&1 &
        return 0
    fi
    if [ -x /data/adb/ksu/bin/busybox ]; then
        /data/adb/ksu/bin/busybox setsid sh "$MODDIR/service.sh" < /dev/null > /dev/null 2>&1 &
        return 0
    fi
    sh "$MODDIR/service.sh" < /dev/null > /dev/null 2>&1 &
    return 0
}

case "${1:-}" in
    cleanup)
        # 卸载：彻底停止本模块所有进程并删除全部数据与旧残留
        kill_service_loops 1
        kill_watcher 1
        if [ -n "$PGREP" ]; then
            kill_pattern "$MODDIR/webui.sh" 1
            kill_pattern "/tgproxy/webui.sh" 1
        fi
        sleep 1
        kill_cores
        sleep 1
        kill_cores
        if [ -d "$DATA" ]; then
            KEEP=" sub_url.txt sub_list.txt sub_names.txt sub_ua.txt tun_apps.txt app_proxy.txt app_direct.txt rule_apps.txt "
            for entry in "$DATA"/* "$DATA"/.[!.]* "$DATA"/..?*; do
                [ -e "$entry" ] || [ -L "$entry" ] || continue
                name=${entry##*/}
                case "$KEEP" in *" $name "*) continue ;; esac
                rm -rf "$entry" 2>/dev/null
            done
        fi
        rm -rf /data/adb/modules_update/tgproxy 2>/dev/null
        ;;
    restart)
        # 重启时连旧的 service 循环（即使它是本次调用的祖先进程，比如由 apply-watch 触发）
        # 和旧 watcher 一起清掉，随后 service.sh 会重新拉起一个 watcher。
        kill_service_loops 0
        kill_watcher 0
        kill_cores
        sleep 1
        kill_cores
        sleep 1
        rm -rf "$DATA/service.lock"
        start_service
        ;;
    start)
        start_service
        ;;
esac
exit 0
