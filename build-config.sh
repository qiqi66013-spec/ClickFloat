#!/system/bin/sh
# SSQ eBPF test: build sing-box JSON from the current subscription/provider.
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
SUBURL_FILE="$DATA/sub_url.txt"
SUB_UA_FILE="$DATA/sub_ua.txt"
APPS_FILE="$DATA/tun_apps.txt"
ALL_APPS_FILE="$DATA/all_apps.txt"
CFG="$DATA/config.json"

mkdir -p "$DATA" || exit 1

# 电话/短信/IMS 相关包判断（不区分大小写，覆盖各品牌包名）
phone_pkg_match() {
    case "$(printf '%s' "$1" | tr 'A-Z' 'a-z')" in
        *dialer*|*.phone|*phone.*|com.android.phone|*telecom*|*telephony*|*incallui*|*callservice*|*calllog*|*mms*|*simapp*|*simtoolkit*|*volte*|*vonr*|*contacts*|*ims*|com.android.stk|*ovoicemanager*|*aicall*|*newcall*|*phonenoareainquire*) return 0 ;;
    esac
    return 1
}
# 扫描已安装包 + 固定兜底名单，生成电话/短信/IMS 的 exclude 列表
collect_phone_exclude() { # $1=txt: "    - pkg"；$1=json: "pkg","pkg"
    _mode="$1"
    {
        if command -v pm >/dev/null 2>&1; then
            pm list packages 2>/dev/null | sed 's/^package://'
        fi
        printf '%s\n' \
            com.android.phone com.android.contacts com.android.server.telecom com.android.incallui \
            com.android.mms com.android.mms.service com.android.providers.telephony com.android.calllogbackup \
            com.android.simappdialog com.android.dialer com.google.android.dialer com.android.stk \
            com.android.ims com.android.ims.rcsservice org.codeaurora.ims com.mediatek.ims com.mediatek.telephony \
            com.oplus.ims com.oplus.ovoicemanager com.oplus.ovoicemanager.wakeup com.oplus.aicall com.oplus.phonenoareainquire \
            com.os.callservice com.newcall com.samsung.android.dialer com.samsung.android.ims com.huawei.ims com.miui.ims
    } | tr -d '\r' | awk 'NF' | sort -u | {
        _first=1
        while IFS= read -r _p; do
            phone_pkg_match "$_p" || continue
            case "$_p" in *[!A-Za-z0-9._]*) continue ;; esac
            if [ "$_mode" = "json" ]; then
                [ "$_first" = "1" ] || printf ','
                printf '"%s"' "$_p"
                _first=0
            else
                printf '    - %s\n' "$_p"
            fi
        done
        [ "$_mode" = "json" ] && printf '\n'
    }
}
[ -s "$SUBURL_FILE" ] || { echo "no subscription url" >&2; exit 1; }

URL=$(cat "$SUBURL_FILE" 2>/dev/null | tr -d '\r')
case "$URL" in http://*|https://*) ;; *) echo "invalid subscription url" >&2; exit 1 ;; esac
if printf '%s' "$URL" | grep -q "[[:space:]'\"]"; then echo "invalid subscription url" >&2; exit 1; fi
if printf '%s' "$URL" | grep -q '\\'; then echo "invalid subscription url" >&2; exit 1; fi

SUB_UA=""
[ -f "$SUB_UA_FILE" ] && SUB_UA=$(cat "$SUB_UA_FILE" 2>/dev/null | tr -d '\r\n')
[ -n "$SUB_UA" ] || SUB_UA="ClashMetaForAndroid/2.11.38"
HOTSPOT="0"
[ -f "$DATA/hotspot" ] && HOTSPOT=$(cat "$DATA/hotspot" 2>/dev/null)

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}
JURL=$(json_escape "$URL")
JUA=$(json_escape "$SUB_UA")

# 电话/短信/IMS 相关应用永远不进入 eBPF 名单，避免影响通话
PHONE_DENY=" com.android.contacts com.android.phone com.android.server.telecom com.android.incallui com.android.mms com.android.mms.service com.android.providers.telephony com.android.calllogbackup com.android.simappdialog com.android.dialer com.google.android.dialer com.mediatek.ims com.mediatek.telephony com.mediatek.MtkTelephonyServiceResOverlay com.oplus.ovoicemanager com.oplus.ovoicemanager.wakeup com.oplus.aicall com.os.callservice com.newcall "
PHONE_DENY="${PHONE_DENY# }"

# Build include_package JSON and eBPF inbound only when apps are selected.
APPS_JSON=""
if [ -s "$APPS_FILE" ]; then
  APPS_JSON="["
  first=1
  while IFS= read -r pkg; do
    pkg=$(printf '%s' "$pkg" | tr -d '\r')
    [ -n "$pkg" ] || continue
    case "$pkg" in *[!A-Za-z0-9._]*) continue ;; esac
    case " $PHONE_DENY " in *" $pkg "*) continue ;; esac
    phone_pkg_match "$pkg" && continue
    if [ "$first" = 1 ]; then APPS_JSON="$APPS_JSON\"$pkg\""; first=0; else APPS_JSON="$APPS_JSON,\"$pkg\""; fi
  done < "$APPS_FILE"
  APPS_JSON="$APPS_JSON]"
fi

PHONE_EX_JSON=$(collect_phone_exclude json 2>/dev/null)
if [ -n "$APPS_JSON" ] && [ "$APPS_JSON" != "[]" ]; then
  if [ -n "$PHONE_EX_JSON" ]; then
    EBPF_INBOUND=$(printf '    {\n      "type": "ebpf",\n      "tag": "ebpf-in",\n      "network": ["tcp", "udp"],\n      "local": {\n        "enabled": true,\n        "data_plane": "cgroup",\n        "dns_mode": "respect_policy",\n        "bypass_private_address": true,\n        "include_package": %s,\n        "exclude_package": [%s]\n      }\n    }' "$APPS_JSON" "$PHONE_EX_JSON")
  else
    EBPF_INBOUND=$(printf '    {\n      "type": "ebpf",\n      "tag": "ebpf-in",\n      "network": ["tcp", "udp"],\n      "local": {\n        "enabled": true,\n        "data_plane": "cgroup",\n        "dns_mode": "respect_policy",\n        "bypass_private_address": true,\n        "include_package": %s\n      }\n    }' "$APPS_JSON")
  fi
else
  EBPF_INBOUND=""
fi


# 自定义规则 / 国内域名直连
CN_DIRECT=$(cat "$DATA/rule_cn_direct" 2>/dev/null)
case "$CN_DIRECT" in 0) CN_DIRECT=0 ;; *) CN_DIRECT=1 ;; esac
CN_FILE="$DATA/cn-domains.txt"
[ -s "$CN_FILE" ] || CN_FILE="$MODDIR/cn-domains.txt"
CN_JSON="$DATA/cn-domains.json"
[ -s "$CN_JSON" ] || cp "$MODDIR/cn-domains.json" "$CN_JSON" 2>/dev/null
RULE_FRAG="$DATA/.route.rules.$$"
: > "$RULE_FRAG"
printf '%s\n' '{"action": "route", "ip_is_private": true, "outbound": "direct"}' >> "$RULE_FRAG"
rule_emit_json() {
    rf="$1"; act="$2"; rej="$3"
    [ -s "$rf" ] || return 0
    while IFS= read -r rline; do
        rline=$(printf '%s' "$rline" | tr -d '\r')
        [ -n "$rline" ] || continue
        case "$rline" in
            */*)
                if [ "$rej" = "1" ]; then
                    printf '{"ip_cidr":["%s"],"action":"reject"}\n' "$rline" >> "$RULE_FRAG"
                else
                    printf '{"ip_cidr":["%s"],"outbound":"%s"}\n' "$rline" "$act" >> "$RULE_FRAG"
                fi
                ;;
            *)
                if [ "$rej" = "1" ]; then
                    printf '{"domain_suffix":["%s"],"action":"reject"}\n' "$rline" >> "$RULE_FRAG"
                else
                    printf '{"domain_suffix":["%s"],"outbound":"%s"}\n' "$rline" "$act" >> "$RULE_FRAG"
                fi
                ;;
        esac
    done < "$rf"
}
rule_emit_app_json() {
    rf="$1"; act="$2"
    [ -s "$rf" ] || return 0
    while IFS= read -r pkg; do
        pkg=$(printf '%s' "$pkg" | tr -d '\r')
        [ -n "$pkg" ] || continue
        printf '{"package_name":["%s"],"outbound":"%s"}\n' "$pkg" "$act" >> "$RULE_FRAG"
    done < "$rf"
}
rule_emit_app_json "$DATA/app_direct.txt" 'direct'
rule_emit_app_json "$DATA/app_proxy.txt" '🚀 节点选择'

if [ "$(cat "$DATA/ad_block" 2>/dev/null)" = "1" ] && [ -s "$MODDIR/ad-domains.txt" ]; then
    while IFS= read -r d; do
        d=$(printf '%s' "$d" | tr -d '\r')
        [ -n "$d" ] || continue
        printf '{"domain_suffix":["%s"],"action":"reject"}\n' "$d" >> "$RULE_FRAG"
    done < "$MODDIR/ad-domains.txt"
fi

rule_emit_json "$DATA/rule_reject.txt" '' 1
rule_emit_json "$DATA/rule_direct.txt" 'direct' 0
rule_emit_json "$DATA/rule_proxy.txt" '🚀 节点选择' 0
if [ "$CN_DIRECT" = "1" ]; then
    printf '{"rule_set":["cn-domains"],"outbound":"direct"}\n' >> "$RULE_FRAG"
fi
ROUTE_RULES=$(awk 'BEGIN { first=1 } { if (!first) printf ","; printf "%s", $0; first=0 }' "$RULE_FRAG")
rm -f "$RULE_FRAG"

DNS_SAFE=$(cat "$DATA/dns_safe" 2>/dev/null)
case "$DNS_SAFE" in 0) DNS_FINAL="dns" ;; *) DNS_FINAL="dns-remote" ;; esac
IPV6_ON=$(cat "$DATA/ipv6_enable" 2>/dev/null | tr -d '\r\n')
# 缺失时默认开启（与 5.9.5 一致），避免开关文件丢失后 IPv6 被悄悄关掉
case "$IPV6_ON" in 0) DNS_STRATEGY="ipv4_only" ;; *) DNS_STRATEGY="prefer_ipv4" ;; esac
TOL=$(cat "$DATA/tolerance" 2>/dev/null)
case "$TOL" in 50|100|200) ;; *) TOL=50 ;; esac
TEST_INTERVAL="5m"
if [ "$(cat "$DATA/power_save_speed" 2>/dev/null)" = "1" ]; then
    ps=0
    dumpsys battery 2>/dev/null | grep -Eq '^[[:space:]]*(AC|USB|Wireless) powered: true' && ps=1
    [ "$(settings get global low_power 2>/dev/null)" = "1" ] && ps=1
    [ "$ps" = "1" ] && TEST_INTERVAL="30m"
fi

TMP="$CFG.tmp"
{
  printf '{\n'
  printf '  "log": {"level": "info", "timestamp": true},\n'
  printf '  "dns": {\n'
  printf '    "servers": [\n'
  printf '      {"type": "udp", "tag": "dns", "server": "223.5.5.5"},\n'
  printf '      {"type": "udp", "tag": "dns-remote", "server": "1.1.1.1", "detour": "🚀 节点选择"}\n'
  printf '    ],\n'
  printf '    "final": "%s",\n' "$DNS_FINAL"
  printf '    "strategy": "%s"\n' "$DNS_STRATEGY"
  printf '  },\n'
  printf '  "inbounds": [\n'
  MIXED_LISTEN="127.0.0.1"
  [ "$HOTSPOT" = "1" ] && MIXED_LISTEN="0.0.0.0"
  printf '    {"type": "mixed", "tag": "mixed-in", "listen": "%s", "listen_port": 7890}' "$MIXED_LISTEN"
  if [ -n "$EBPF_INBOUND" ]; then
    printf ',\n%s\n' "$EBPF_INBOUND"
  else
    printf '\n'
  fi
  printf '  ],\n'
  printf '  "providers": [\n'
  printf '    {\n'
  printf '      "type": "remote",\n'
  printf '      "tag": "sub",\n'
  printf '      "url": "%s",\n' "$JURL"
  printf '      "path": "%s/sub.yaml",\n' "$DATA"
  printf '      "user_agent": "%s",\n' "$JUA"
  printf '      "update_interval": "6h"\n'
  printf '    }\n'
  printf '  ],\n'
  printf '  "outbounds": [\n'
  printf '    {"type": "selector", "tag": "🚀 节点选择", "outbounds": ["♻️ 自动选择"], "providers": ["sub"], "use_all_providers": true},\n'
  printf '    {"type": "urltest", "tag": "♻️ 自动选择", "providers": ["sub"], "use_all_providers": true, "url": "https://www.gstatic.com/generate_204", "interval": "%s", "tolerance": %s},\n' "$TEST_INTERVAL" "$TOL"
  printf '    {"type": "direct", "tag": "direct"}\n'
  printf '  ],\n'
  printf '  "route": {\n'
  printf '    "rules": [%s],\n' "$ROUTE_RULES"
  printf '    "rule_set": [{"type": "local", "tag": "cn-domains", "format": "source", "path": "%s"}],\n' "$CN_JSON"
  
  printf '    "final": "🚀 节点选择",\n'
  printf '    "auto_detect_interface": true,\n'
  printf '    "default_domain_resolver": "dns"\n'
  printf '  },\n'
  printf '  "experimental": {\n'
  printf '    "clash_api": {"external_controller": "127.0.0.1:9095", "default_mode": "rule"}\n'
  printf '  }\n'
  printf '}\n'
} > "$TMP" || { rm -f "$TMP"; echo "build config failed" >&2; exit 1; }

if ! mv -f "$TMP" "$CFG"; then rm -f "$TMP"; echo "write config failed" >&2; exit 1; fi
