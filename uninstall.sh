#!/system/bin/sh
# 只清理本模块启动的进程与数据目录
DATA=/data/adb/tgproxy
PIDFILE="$DATA/sing-box.pid"
if [ -f "$PIDFILE" ]; then
    pid=$(cat "$PIDFILE" 2>/dev/null)
    case "$pid" in
        ''|*[!0-9]*) ;;
        *)
            cmdline=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
            case "$cmdline" in
                *tgproxy/bin/sing-box*) kill "$pid" 2>/dev/null ;;
            esac
            ;;
    esac
fi
rm -rf "$DATA"
