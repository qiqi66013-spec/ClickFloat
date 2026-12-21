#!/system/bin/sh
# 只清理本模块启动的进程与数据目录
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH
MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=/data/adb/tgproxy
# 先统一停掉 service 循环、watcher 以及 mihomo / sing-box 两种内核
if [ -f "$MODDIR/service-ctl.sh" ]; then
    TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/service-ctl.sh" cleanup >/dev/null 2>&1
fi
# 兜底：按 PID 文件清理两种内核
for bin in mihomo sing-box; do
    PIDFILE="$DATA/$bin.pid"
    [ -f "$PIDFILE" ] || continue
    pid=$(cat "$PIDFILE" 2>/dev/null)
    case "$pid" in
        ''|*[!0-9]*) continue ;;
    esac
    cmdline=$(timeout 1 dd if="/proc/$pid/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
    case "$cmdline" in
        *tgproxy/bin/mihomo*|*tgproxy/bin/sing-box*) kill "$pid" 2>/dev/null ;;
    esac
done
rm -rf "$DATA"
