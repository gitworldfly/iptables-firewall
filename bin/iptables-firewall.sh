#!/bin/bash
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
# iptables-firewall by Sean Evans
# https://github.com/sre3219/iptables-firewall
pushd /etc/iptables-firewall/

if [[ $(which iptables > /dev/null; echo $?) -ne 0 ]] || [[ $(which iptables-save > /dev/null; echo $?) -ne 0 ]]; then
  echo "iptables and iptables-save required. Try re-installing."
  echo "Exiting ..."
  exit 1
else
  IPTABLES=$(which iptables)
  IPTABLES_SAVE=$(which iptables-save)
fi

WHITELIST=$(sed 's/#.*//' config/whitelist.conf 2>/dev/null | grep -oE "([0-9]{1,3}\.){3}[0-9]{1,3}")
HOSTLIST_IPS=$(sed 's/#.*//' config/hostname.ips 2>/dev/null | grep -oE "([0-9]{1,3}\.){3}[0-9]{1,3}")
TCP_ALLOWED=$(sed 's/#.*//' config/tcp-ports.conf 2>/dev/null | grep -oE "[0-9]{1,5}")
UDP_ALLOWED=$(sed 's/#.*//' config/udp-ports.conf 2>/dev/null | grep -oE "[0-9]{1,5}")
ICMP_ALLOWED=$(sed 's/#.*//' config/icmp.conf 2>/dev/null | grep -oE "allow_icmp=[0-1]" | grep -oE "[0-1]" | tail -n 1)

if [[ -z "$WHITELIST" && -z "$HOSTLIST_IPS" ]]; then
  echo "[ERROR] 白名单与域名解析结果均为空，中止更新以防锁死 SSH！"
  popd > /dev/null
  exit 1
fi

$IPTABLES -P INPUT ACCEPT
echo "INPUT chain default policy set to ACCEPT ..."
$IPTABLES -F
echo "Flushed all tables ... "
$IPTABLES -X
echo "Deleted all user-defined chains ..."
$IPTABLES -Z
echo "Counters cleared ..."


echo "Adding localhost ..."
$IPTABLES -A INPUT -i lo -j ACCEPT
$IPTABLES -A INPUT -s 127.0.0.1 -j ACCEPT

# Add IPs and hostname IPs to ACCEPT chain


# Add ports for TCP and UDP connections
for TPORT in $TCP_ALLOWED; do
  echo "Adding TCP $TPORT ..."
  $IPTABLES -A INPUT -p tcp --dport $TPORT -j ACCEPT
done

for UPORT in $UDP_ALLOWED; do
  echo "Adding UDP $UPORT ..."
  $IPTABLES -A INPUT -p udp --dport $UPORT -j ACCEPT
done

# Allow established TCP connections
$IPTABLES -A INPUT -m state --state RELATED,ESTABLISHED -j ACCEPT

# Default drop
$IPTABLES -A INPUT -p udp -j DROP
$IPTABLES -A INPUT -p tcp --syn -j DROP
echo "INPUT chain default policy set to DROP ...."

if [[ "${ICMP_ALLOWED:-0}" -eq 0 ]]; then
  $IPTABLES -A INPUT -p icmp --icmp-type echo-request -j DROP
fi
for IP in $WHITELIST; do
  echo "Adding $IP ..."
  $IPTABLES -I INPUT -s $IP -j ACCEPT
done

for IP in $HOSTLIST_IPS; do
  echo "Adding $IP ..."
  $IPTABLES -I INPUT -s $IP -j ACCEPT
done

$IPTABLES -P INPUT DROP

# Save the rules so they are persistent on reboot.
mkdir -p /etc/iptables
$IPTABLES_SAVE > /etc/iptables/rules.v4 2>/dev/null
popd


  
