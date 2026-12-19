#!/system/bin/sh
# 管理本模块的 service 循环和 mihomo 实例，避免多个旧实例抢端口/TUN。
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
BIN="$MODDIR/bin/mihomo"

# 记录自己和所有祖先进程，清理时不能杀到调用者
ancestors=""
p=$$
i=0
while [ "$i" -lt 12 ] && [ "$p" != "1" ]; do
    ppid=$(grep '^PPid:' "/proc/$p/status" 2>/dev/null | tr -dc '0-9')
    [ -n "$ppid" ] || break
    ancestors="$ancestors $ppid"
    p=$ppid
    i=$((i + 1))
done

skip_pid() {
    [ "$1" = "$$" ] && return 0
    case " $ancestors " in
        *" $1 "*) return 0 ;;
    esac
    return 1
}

kill_service_loops() {
    for pd in /proc/[0-9]*; do
        pid=${pd#/proc/}
        [ -d "$pd" ] || continue
        skip_pid "$pid" && continue
        cmd=$(tr '\0' ' ' < "$pd/cmdline" 2>/dev/null)
        [ -n "$cmd" ] || continue
        cwd=$(readlink "$pd/cwd" 2>/dev/null)
        killit=0
        case "$cmd" in
            *"$MODDIR/service.sh"*) killit=1 ;;
            *"/tgproxy/service.sh"*) killit=1 ;;
            *service.sh*)
                case "$cwd" in
                    "$MODDIR"|"$MODDIR/"*) killit=1 ;;
                esac
                ;;
        esac
        [ "$killit" = 1 ] && kill "$pid" 2>/dev/null
    done
}

kill_mihomo() {
    for pd in /proc/[0-9]*; do
        pid=${pd#/proc/}
        [ -d "$pd" ] || continue
        cmd=$(tr '\0' ' ' < "$pd/cmdline" 2>/dev/null)
        case "$cmd" in
            *"$BIN"*) kill "$pid" 2>/dev/null ;;
            *"/tgproxy/bin/mihomo"*) kill "$pid" 2>/dev/null ;;
        esac
    done
}

start_service() {
    [ -x "$MODDIR/service.sh" ] || return 1
    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/service.sh" </dev/null >/dev/null 2>&1 &
        return 0
    fi
    if command -v nohup >/dev/null 2>&1; then
        nohup sh "$MODDIR/service.sh" </dev/null >/dev/null 2>&1 &
        return 0
    fi
    if [ -x /data/adb/ksu/bin/busybox ]; then
        /data/adb/ksu/bin/busybox setsid sh "$MODDIR/service.sh" </dev/null >/dev/null 2>&1 &
        return 0
    fi
    sh "$MODDIR/service.sh" </dev/null >/dev/null 2>&1 &
    return 0
}

case "${1:-}" in
    cleanup)
        kill_service_loops
        sleep 1
        kill_mihomo
        ;;
    restart)
        kill_service_loops
        kill_mihomo
        sleep 0.3
        kill_mihomo
        sleep 0.2
        rm -rf "$DATA/service.lock"
        start_service
        ;;
    start)
        start_service
        ;;
esac
exit 0
