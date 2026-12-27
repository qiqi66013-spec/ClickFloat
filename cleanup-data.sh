#!/system/bin/sh
# SSQ：彻底清理旧模块残留，只保留订阅、代理应用与规则设置，其余全部清除
# install 模式（customize/download_and_install/重装）：只保留订阅+代理应用+规则设置，其余数据全部清空
# --update 模式（热更新/页面补清理）：额外保留热修账本与运行 pid/锁，清空其余旧数据并重启服务（订阅、代理应用、规则设置都保留）
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH
MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
MODE=install
[ "${1:-}" = "--update" ] && MODE=update
CH=normal
if grep -q '^name=.*eBPF' "$MODDIR/module.prop" 2>/dev/null; then CH=ebpf; fi

# 写入最新版卸载脚本（保留订阅与代理应用设置，其他全部删除）
if [ -d "$MODDIR" ]; then
cat > "$MODDIR/uninstall.sh" <<'UNINSTALL_EOF'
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
UNINSTALL_EOF
chmod 755 "$MODDIR/uninstall.sh" 2>/dev/null
fi

# 1) 模块目录按当前版本白名单彻底清理
if [ -d "$MODDIR" ]; then
    COMMON=" module.prop CHANGELOG.md README.md README.txt LICENSE THIRD-PARTY-NOTICES.md build.gradle module.yaml ad-domains.txt apply-watch.sh build-config.sh cleanup-data.sh customize.sh legacy-clean.sh legacy-default.sha256 service-ctl.sh service.sh uninstall.sh webui.sh .cleanup_rev .gitignore "
    if [ "$CH" = "ebpf" ]; then
        VALID="$COMMON bin/sing-box cn-domains.txt cn-domains.json webroot/config.mmrl.json webroot/icon.png webroot/index.html "
    else
        VALID="$COMMON bin/mihomo cn-domains.txt config.template.yaml webroot/config.mmrl.json webroot/icon.png webroot/index.html "
    fi
    find "$MODDIR" -type f 2>/dev/null | while IFS= read -r f; do
        rel=${f#"$MODDIR"/}
        case "$rel" in disable|remove|update|skip_mount|sepolicy.rule) continue ;; esac
        case "$VALID" in *" $rel "*) continue ;; esac
        rm -f "$f" 2>/dev/null
    done
    find "$MODDIR" -type l 2>/dev/null | while IFS= read -r l; do
        rel=${l#"$MODDIR"/}
        case "$VALID" in *" $rel "*) ;; *) rm -f "$l" 2>/dev/null ;; esac
    done
    find "$MODDIR" -mindepth 1 -type d 2>/dev/null | sort -r | while IFS= read -r d; do
        case "${d##*/}" in bin|webroot) continue ;; esac
        rmdir "$d" 2>/dev/null
    done
fi

# 清理旧版本内置订阅（按历史默认 hash 匹配；不写残留标记文件）
if [ -f "$MODDIR/legacy-clean.sh" ]; then
    TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/legacy-clean.sh" >/dev/null 2>&1
fi

# 2) 数据目录彻底清理：只保留订阅和代理应用设置
if [ -d "$DATA" ]; then
    SETTINGS=" sub_url.txt sub_list.txt sub_names.txt sub_ua.txt tun_apps.txt app_proxy.txt app_direct.txt rule_apps.txt rule_direct.txt rule_proxy.txt rule_reject.txt rule_cn_direct dns_safe "
    if [ "$MODE" = "update" ]; then
        KEEP="$SETTINGS mihomo.pid sing-box.pid apply-watch.pid service.lock .event_watch.pid .update.lock .hotfix.lock hotfix_state hotfix_result hotfix_last "
    else
        KEEP="$SETTINGS "
    fi
    for entry in "$DATA"/* "$DATA"/.[!.]* "$DATA"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        name=${entry##*/}
        case "$KEEP" in *" $name "*) continue ;; esac
        rm -rf "$entry" 2>/dev/null
    done
    rm -f "$DATA/all_apps.txt" "$DATA/sub_url.prev" "$DATA/switch_result.txt" 2>/dev/null
fi
[ -d "$DATA" ] || mkdir -p "$DATA" 2>/dev/null
[ -d "$MODDIR" ] && printf '31' > "$MODDIR/.cleanup_rev" 2>/dev/null
exit 0
