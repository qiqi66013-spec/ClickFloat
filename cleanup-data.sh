#!/system/bin/sh
# SSQ：重装/升级/切换版本后自动清理旧版残留文件。
# 保留订阅、全部规则/应用名单/设置，只清理缓存、日志、临时标记与未知旧文件。
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH
MODDIR=${TGPROXY_MODDIR:-${0%/*}}
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
[ -d "$DATA" ] || exit 0
KEEP=" sub_url.txt sub_list.txt sub_names.txt sub_ua.txt sub_url.prev tun_apps.txt all_apps.txt app_proxy.txt app_direct.txt rule_apps.txt rule_direct.txt rule_proxy.txt rule_reject.txt rule_cn_direct dns_safe ad_block ipv6_enable hotspot net_auto_restart auto_sub_switch auto_update proxy_enabled tolerance power_save_speed new_app_policy mihomo.pid sing-box.pid apply-watch.pid service.lock .update.lock "
for entry in "$DATA"/* "$DATA"/.[!.]* "$DATA"/..?*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    name=${entry##*/}
    case "$KEEP" in
        *" $name "*) continue ;;
    esac
    rm -rf "$entry" 2>/dev/null
done
exit 0
