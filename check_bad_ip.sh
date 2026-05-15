#!/bin/bash
#===============================================
# 异常登录IP检测 & 上报 & iptables封禁脚本
# cron 每小时执行一次
#===============================================

# ============ 配置 ============
API_URL="Your remote web"
API_KEY="sT0u"
LOCAL_IP_FILE="/home/opc/ip.txt"
LOCAL_CIDR_FILE="/home/opc/blocked_cidr.txt"
IPTABLES_BACKUP="/home/ips.txt"
HOSTNAME=$(hostname)
LOG_FILE="/tmp/bad_ip_check.log"
BLOCK_PORTS="22,50022"
# ==============================

touch "$LOCAL_IP_FILE"
touch "$LOCAL_CIDR_FILE"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOG_FILE"
}
ip_to_firewall() {
    /usr/sbin/iptables -I BAD_IPS -s $1 -p tcp -m multiport --dport 22,50022 -j DROP 
}

# 将IP转换为/16网段
ip_to_cidr16() {
    local ip="$1"
    local a b
    a=$(echo "$ip" | cut -d. -f1)
    b=$(echo "$ip" | cut -d. -f2)
    echo "${a}.${b}.0.0/16" >>$LOCAL_CIDR_FILE
    echo ip_to_firewall "${a}.${b}.0.0/16"
    ip_to_firewall "${a}.${b}.0.0/16"
}

log "===== 开始检查 ====="

# 1. 从 lastb 提取所有失败登录IP，去重，出现5次以上的IP会被处理
ALL_IPS=$(lastb | awk '$3 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ {print $3}' | sort | uniq -c | sort -nr | awk '$1 >= 5 {print $2}')

echo $ALL_IPS

if [ -z "$ALL_IPS" ]; then
    log "没有发现失败登录记录"
    exit 0
fi

# 2. 找出新IP
NEW_IPS=""
NEW_COUNT=0

for ip in $ALL_IPS; do
    if ! grep -qx "$ip" "$LOCAL_IP_FILE"; then
        NEW_IPS="${NEW_IPS}${ip},"
        echo "$ip" >> "$LOCAL_IP_FILE"
        NEW_COUNT=$((NEW_COUNT + 1))
        log "发现新IP: $ip"
    fi
done

# 3. 没有新IP则退出
if [ $NEW_COUNT -eq 0 ]; then
    log "没有新IP，跳过上报"
    exit 0
fi

# 去掉末尾逗号
NEW_IPS=${NEW_IPS%,}
log "共发现 ${NEW_COUNT} 个新IP: $NEW_IPS"

# ============================================
# 4. iptables 封禁（/16 网段）
# ============================================
IPTABLES_CHANGED=0

# 收集本次新IP对应的/16网段，去重
NEW_CIDRS=$(
    for ip in $(echo "$NEW_IPS" | tr ',' ' '); do
        ip_to_cidr16 "$ip"
    done | sort -u
)

echo $NEW_CIDRS
if [ -z "$NEW_CIDRS" ]; then
	log "===== 检查完成 ====="
	exit 0
fi

log "===== 检查完成 ====="
