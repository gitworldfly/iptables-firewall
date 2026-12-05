#!/bin/bash

CONFIG_DIR="/etc/iptables-firewall/config"
HOST_LIST_FILE="${CONFIG_DIR}/hostname.list"
HOST_IPS_FILE="${CONFIG_DIR}/hostname.ips"

# 填入通过主域名查到的 DNS服务器权威服务器 IP（多个 IP 用空格分隔，主备自动切换）
# 该组 IP 可同时直接解析此主域名下的二级域名（example.com）和三级域名（ddns.example.com）
AUTH_DNS="1.12.0.30 49.7.107.155 1.12.0.29 1.14.119.55"

if [[ ! -e "$HOST_LIST_FILE" ]]; then
  echo "No hostname.list file found under ${CONFIG_DIR}/"
  exit 1
fi

# 先清除 \r 并剥离所有 # 注释（含行尾注释），再逐词提取有效域名
HOSTNAME_LIST=$(tr -d '\r' < "$HOST_LIST_FILE" | sed 's/#.*//' | grep -oE '[^[:space:]]+')

# 若未配置任何有效域名，清空 hostname.ips 后正常退出
if [[ -z "$HOSTNAME_LIST" ]]; then
  : > "$HOST_IPS_FILE"
  exit 0
fi

# 使用绝对路径的唯一临时文件，避免并发撞车，并在任何退出路径自动清理
TMP_FILE=$(mktemp "${CONFIG_DIR}/hostname.ips.tmp.XXXXXX") || exit 1
trap 'rm -f "$TMP_FILE"' EXIT

for HOSTNAME in $HOSTNAME_LIST; do
  echo -ne "Host: $HOSTNAME, "
  IPS=""

  # 1. 优先直连 权威 IP 查询（无视公共递归 DNS 缓存）
  for DNS_SERVER in $AUTH_DNS; do
    IPS=$(LC_ALL=C host -W 3 -t A "$HOSTNAME" "$DNS_SERVER" 2>/dev/null | awk '/has address/ {print $4}' | grep -oE '^([0-9]{1,3}\.){3}[0-9]{1,3}$')
    [[ -n "$IPS" ]] && break
  done

  # 2. 若权威 IP 无返回，回退到系统默认 DNS
  if [[ -z "$IPS" ]]; then
    IPS=$(LC_ALL=C host -W 5 -t A "$HOSTNAME" 2>/dev/null | awk '/has address/ {print $4}' | grep -oE '^([0-9]{1,3}\.){3}[0-9]{1,3}$')
  fi

  if [[ -n "$IPS" ]]; then
    echo "Adding:"
    while IFS= read -r IP; do
      echo "  $IP"
      echo "$IP # $HOSTNAME" >> "$TMP_FILE"
    done <<< "$IPS"
  else
    # 单个域名解析失败时，仅沿用该域名上次缓存的 IP，不影响其他宽带
    OLD_IPS=$(awk -v h="$HOSTNAME" '$2 == "#" && $3 == h {print $1}' "$HOST_IPS_FILE" 2>/dev/null)
    if [[ -n "$OLD_IPS" ]]; then
      echo "Resolve failed (keeping previous IP)"
      while IFS= read -r OLD_IP; do
        echo "$OLD_IP # $HOSTNAME" >> "$TMP_FILE"
      done <<< "$OLD_IPS"
    else
      echo "Resolve failed (skipped)"
    fi
  fi
done

if [[ -s "$TMP_FILE" ]]; then
  sort -u "$TMP_FILE" -o "$TMP_FILE"
  chmod 644 "$TMP_FILE"
  mv -f "$TMP_FILE" "$HOST_IPS_FILE"
else
  echo "[WARN] DNS 解析未返回有效 IP，已保留旧的 hostname.ips"
fi
  
