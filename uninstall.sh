#!/system/bin/sh
# 卸载：彻底停止本模块进程，只保留订阅、代理应用与规则设置，其余数据/残留全部删除
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH
MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
if [ -f "$MODDIR/service-ctl.sh" ]; then
    TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/service-ctl.sh" stop-all >/dev/null 2>&1
fi
for bin in mihomo sing-box; do
    PIDFILE="$DATA/$bin.pid"
    [ -f "$PIDFILE" ] || continue
    pid=$(cat "$PIDFILE" 2>/dev/null)
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    cmdline=$(timeout 1 dd if="/proc/$pid/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
    case "$cmdline" in *tgproxy/bin/mihomo*|*tgproxy/bin/sing-box*) kill -9 "$pid" 2>/dev/null ;; esac
done
if [ -x /data/adb/ksu/bin/busybox ]; then
    /data/adb/ksu/bin/busybox pgrep -f "$MODDIR/webui.sh" 2>/dev/null | while IFS= read -r pid; do [ -n "$pid" ] && kill -9 "$pid" 2>/dev/null; done
    /data/adb/ksu/bin/busybox pgrep -f "/tgproxy/webui.sh" 2>/dev/null | while IFS= read -r pid; do [ -n "$pid" ] && kill -9 "$pid" 2>/dev/null; done
fi
if [ -d "$DATA" ]; then
    KEEP=" sub_url.txt sub_list.txt sub_names.txt sub_ua.txt tun_apps.txt app_proxy.txt app_direct.txt rule_apps.txt rule_direct.txt rule_proxy.txt rule_reject.txt rule_cn_direct dns_safe "
    for entry in "$DATA"/* "$DATA"/.[!.]* "$DATA"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        name=${entry##*/}
        case "$KEEP" in *" $name "*) continue ;; esac
        rm -rf "$entry" 2>/dev/null
    done
fi
rm -rf "${TGPROXY_MODULES_UPDATE:-/data/adb/modules_update}/tgproxy" 2>/dev/null
rm -rf "$MODDIR/webroot"/*.bak "$MODDIR/webroot"/index.html.p*bak "$MODDIR"/*.bak "$MODDIR"/*.tmp "$MODDIR"/.hf_new.* 2>/dev/null
exit 0
