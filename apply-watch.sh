#!/system/bin/sh
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH
MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
PIDFILE="$DATA/apply-watch.pid"
if [ -f "$PIDFILE" ]; then
    old=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then
        exit 0
    fi
fi
echo "$$" > "$PIDFILE" 2>/dev/null
WATCH_STAMP=$(stat -c %Y "$MODDIR/apply-watch.sh" 2>/dev/null)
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
    sleep 1
done
rm -f "$PIDFILE"
