#!/system/bin/sh
# SSQ：重装/升级/切换版本后自动清理旧版数据，仅保留订阅相关文件。
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH
MODDIR=${TGPROXY_MODDIR:-${0%/*}}
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
[ -d "$DATA" ] || exit 0
# 保留：订阅链接/列表/名称/UA；以及运行中服务需要用来收尾的瞬时文件。
KEEP=" sub_url.txt sub_list.txt sub_names.txt sub_ua.txt mihomo.pid sing-box.pid apply-watch.pid service.lock .update.lock "
for entry in "$DATA"/* "$DATA"/.[!.]* "$DATA"/..?*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    name=${entry##*/}
    case "$KEEP" in
        *" $name "*) continue ;;
    esac
    rm -rf "$entry" 2>/dev/null
done
exit 0
