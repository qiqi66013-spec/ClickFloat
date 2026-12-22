#!/system/bin/sh
# 根据 sub_url.txt 生成 /data/adb/tgproxy/config.yaml
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
TEMPLATE="$MODDIR/config.template.yaml"
SUBURL_FILE="$DATA/sub_url.txt"
SUB_UA_FILE="$DATA/sub_ua.txt"
APPS_FILE="$DATA/tun_apps.txt"
ALL_APPS_FILE="$DATA/all_apps.txt"
CFG="$DATA/config.yaml"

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

if [ ! -s "$SUBURL_FILE" ]; then
    echo "no subscription url" >&2
    exit 1
fi

URL=$(cat "$SUBURL_FILE" 2>/dev/null)
URL=$(printf '%s' "$URL" | tr -d '\r')

case "$URL" in
    http://*|https://*) ;;
    *) echo "invalid subscription url" >&2; exit 1 ;;
esac
if printf '%s' "$URL" | grep -q "[[:space:]'\"]"; then
    echo "invalid subscription url" >&2
    exit 1
fi
if printf '%s' "$URL" | grep -q '\\'; then
    echo "invalid subscription url" >&2
    exit 1
fi

ESC=$(printf '%s' "$URL" | sed 's/[\\&|]/\\&/g') || exit 1

SUB_UA=""
if [ -f "$SUB_UA_FILE" ]; then
    SUB_UA=$(cat "$SUB_UA_FILE" 2>/dev/null)
else
    SUB_UA="ClashMetaForAndroid/2.11.38"
fi
SUB_UA=$(printf '%s' "$SUB_UA" | tr -d '\r\n')
[ -n "$SUB_UA" ] || SUB_UA="ClashMetaForAndroid/2.11.38"
ESC_UA=$(printf '%s' "$SUB_UA" | sed 's/[\\&|]/\\&/g') || exit 1

ALLOW_LAN="false"
BIND_ADDRESS="127.0.0.1"
HOTSPOT="0"
if [ -f "$DATA/hotspot" ]; then
    HOTSPOT=$(cat "$DATA/hotspot" 2>/dev/null)
fi
if [ "$HOTSPOT" = "1" ]; then
    ALLOW_LAN="true"
    BIND_ADDRESS="'*'"
fi
DNS_SAFE=$(cat "$DATA/dns_safe" 2>/dev/null)
case "$DNS_SAFE" in 0) DNS_NAMESERVERS="[223.5.5.5, 119.29.29.29, 223.6.6.6]" ;; *) DNS_NAMESERVERS="['https://1.1.1.1/dns-query#DNS', 'https://8.8.8.8/dns-query#DNS', 223.5.5.5]" ;; esac
IPV6_ON=$(cat "$DATA/ipv6_enable" 2>/dev/null | tr -d '\r\n')
# 缺失时默认开启（与 5.9.5 一致），避免开关文件丢失后 IPv6 被悄悄关掉
case "$IPV6_ON" in 0) IPV6_VAL="false" ;; *) IPV6_VAL="true" ;; esac
TOL=$(cat "$DATA/tolerance" 2>/dev/null)
case "$TOL" in 50|100|200) ;; *) TOL=50 ;; esac
TEST_INTERVAL=300
if [ "$(cat "$DATA/power_save_speed" 2>/dev/null)" = "1" ]; then
    ps=0
    dumpsys battery 2>/dev/null | grep -Eq '^[[:space:]]*(AC|USB|Wireless) powered: true' && ps=1
    [ "$(settings get global low_power 2>/dev/null)" = "1" ] && ps=1
    [ "$ps" = "1" ] && TEST_INTERVAL=1800
fi
TMP="$CFG.tmp"
if ! sed "s|__SUB_URL__|$ESC|g; s|__ALLOW_LAN__|$ALLOW_LAN|g; s|__BIND_ADDRESS__|$BIND_ADDRESS|g; s|__SUB_UA__|$ESC_UA|g; s|__DNS_NAMESERVERS__|$DNS_NAMESERVERS|g; s|__IPV6__|$IPV6_VAL|g; s|__TOLERANCE__|$TOL|g; s|__TEST_INTERVAL__|$TEST_INTERVAL|g" "$TEMPLATE" > "$TMP"; then
    rm -f "$TMP"
    echo "build config failed" >&2
    exit 1
fi

# 自定义规则 / 国内域名直连
CN_DIRECT=$(cat "$DATA/rule_cn_direct" 2>/dev/null)
case "$CN_DIRECT" in 0) CN_DIRECT=0 ;; *) CN_DIRECT=1 ;; esac
RULE_FRAG="$DATA/.rules.$$"
: > "$RULE_FRAG"
rule_emit() {
    rf="$1"; act="$2"
    [ -s "$rf" ] || return 0
    while IFS= read -r rline; do
        rline=$(printf '%s' "$rline" | tr -d '\r')
        [ -n "$rline" ] || continue
        case "$rline" in
            */*)
                if printf '%s' "$rline" | grep -q ':'; then
                    printf "  - 'IP-CIDR6,%s,%s,no-resolve'\n" "$rline" "$act" >> "$RULE_FRAG"
                else
                    printf "  - 'IP-CIDR,%s,%s,no-resolve'\n" "$rline" "$act" >> "$RULE_FRAG"
                fi
                ;;
            *)
                printf "  - 'DOMAIN-SUFFIX,%s,%s'\n" "$rline" "$act" >> "$RULE_FRAG"
                ;;
        esac
    done < "$rf"
}
rule_emit_app() {
    rf="$1"; act="$2"
    [ -s "$rf" ] || return 0
    while IFS= read -r pkg; do
        pkg=$(printf '%s' "$pkg" | tr -d '\r')
        [ -n "$pkg" ] || continue
        printf "  - 'PROCESS-NAME,%s,%s'\n" "$pkg" "$act" >> "$RULE_FRAG"
    done < "$rf"
}
rule_emit_app "$DATA/app_direct.txt" 'DIRECT'
rule_emit_app "$DATA/app_proxy.txt" '🚀 节点选择'

if [ "$(cat "$DATA/ad_block" 2>/dev/null)" = "1" ] && [ -s "$MODDIR/ad-domains.txt" ]; then
    while IFS= read -r d; do
        d=$(printf '%s' "$d" | tr -d '\r')
        [ -n "$d" ] || continue
        printf "  - 'DOMAIN-SUFFIX,%s,REJECT'\n" "$d" >> "$RULE_FRAG"
    done < "$MODDIR/ad-domains.txt"
fi

rule_emit "$DATA/rule_reject.txt" 'REJECT'
rule_emit "$DATA/rule_direct.txt" 'DIRECT'
rule_emit "$DATA/rule_proxy.txt" '🚀 节点选择'
if [ "$CN_DIRECT" = "1" ]; then
    printf "  - 'RULE-SET,cn-domains,DIRECT'\n" >> "$RULE_FRAG"
fi
TMP_RULE="$CFG.rules.$$"
if [ -s "$RULE_FRAG" ]; then
    awk -v f="$RULE_FRAG" '
        $0 == "  __CUSTOM_RULES__" { while ((getline line < f) > 0) print line; next }
        { print }
    ' "$TMP" > "$TMP_RULE" || { rm -f "$TMP" "$TMP_RULE" "$RULE_FRAG"; echo "rule build failed" >&2; exit 1; }
else
    grep -v '^  __CUSTOM_RULES__$' "$TMP" > "$TMP_RULE" || { rm -f "$TMP" "$TMP_RULE" "$RULE_FRAG"; echo "rule build failed" >&2; exit 1; }
fi
rm -f "$RULE_FRAG"
if ! mv -f "$TMP_RULE" "$TMP"; then rm -f "$TMP_RULE"; echo "write config failed" >&2; exit 1; fi

if [ "$HOTSPOT" = "1" ]; then
    {
        printf '\nlan-allowed-ips:\n'
        printf '  - 127.0.0.0/8\n'
        printf '  - 10.0.0.0/8\n'
        printf '  - 172.16.0.0/12\n'
        printf '  - 192.168.0.0/16\n'
        printf '  - "::1/128"\n'
    } >> "$TMP"
fi

# 勾选了应用就追加 root TUN 段，只路由这些应用的流量
# 电话/短信/IMS 相关应用永远不进入 TUN 名单，避免影响通话
    PHONE_DENY=" com.android.contacts com.android.phone com.android.server.telecom com.android.incallui com.android.mms com.android.mms.service com.android.providers.telephony com.android.calllogbackup com.android.simappdialog com.android.dialer com.google.android.dialer com.mediatek.ims com.mediatek.telephony com.mediatek.MtkTelephonyServiceResOverlay com.oplus.ovoicemanager com.oplus.ovoicemanager.wakeup com.oplus.aicall com.os.callservice com.newcall "
PHONE_EX_BLOCK=$(collect_phone_exclude txt 2>/dev/null)
if [ -s "$APPS_FILE" ]; then
    LIST_TMP="$DATA/.tun_packages.$$"
    : > "$LIST_TMP"
    while IFS= read -r pkg; do
        pkg=$(printf '%s' "$pkg" | tr -d '\r')
        [ -n "$pkg" ] || continue
        case "$pkg" in
            *[!A-Za-z0-9._]*) continue ;;
        esac
        case "$PHONE_DENY" in *" $pkg "*) continue ;; esac
        phone_pkg_match "$pkg" && continue
        printf '    - %s\n' "$pkg" >> "$LIST_TMP"
    done < "$APPS_FILE"
    if [ -s "$LIST_TMP" ]; then
        {
            printf '\ntun:\n'
            printf '  enable: true\n'
            printf '  stack: gvisor\n'
            printf '  auto-route: true\n'
            printf '  auto-detect-interface: true\n'
            printf '  dns-hijack:\n'
            printf '    - any:53\n'
            printf '    - tcp://any:53\n'
            printf '  strict-route: true\n'
            printf '  include-android-user:\n'
            printf '    - 0\n'
            printf '  include-package:\n'
            cat "$LIST_TMP"
            if [ -n "$PHONE_EX_BLOCK" ]; then
                printf '  exclude-package:\n'
                printf '%s\n' "$PHONE_EX_BLOCK"
            fi
            printf '  exclude-uid:\n'
            printf '    - 1001\n'
        } >> "$TMP"
    fi
    rm -f "$LIST_TMP"
fi

if ! mv -f "$TMP" "$CFG"; then
    rm -f "$TMP"
    echo "write config failed" >&2
    exit 1
fi
