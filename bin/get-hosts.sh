#!/bin/bash

CONFIG_DIR="/etc/iptables-firewall/config"
HOST_LIST_FILE="${CONFIG_DIR}/hostname.list"
HOST_IPS_FILE="${CONFIG_DIR}/hostname.ips"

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
  IPS=$(LC_ALL=C host -W 5 -t A "$HOSTNAME" 2>/dev/null | awk '/has address/ {print $4}' | grep -oE '^([0-9]{1,3}\.){3}[0-9]{1,3}$')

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

done
