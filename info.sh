
#!/usr/bin/env bash

# ==========================================================
#                 AXION VPS SCANNER
# ==========================================================
# Version : 2.0
# Purpose : Complete VPS & Hosting Panel Detection
# Includes: Web Panels + Minecraft Panels
# OS      : Ubuntu / Debian / AlmaLinux / Rocky / CentOS
# ==========================================================

set -o pipefail
export LC_ALL=C

VERSION="2.0"
DATE=$(date +%Y%m%d-%H%M%S)
REPORT="vps-report-${DATE}.txt"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Report output
exec > >(tee "$REPORT") 2>&1

# ==========================================================
# BASIC FUNCTIONS
# ==========================================================

line() {
    echo "----------------------------------------------------------"
}

section() {
    echo
    line
    echo -e "${CYAN} $1 ${NC}"
    line
}

item() {
    printf "%-29s : %s\n" "$1" "${2:-Unknown}"
}

installed() {
    command -v "$1" >/dev/null 2>&1
}

get_public_ip() {
    local result=""
    if installed curl; then
        for url in \
            "https://api.ipify.org" \
            "https://ifconfig.me/ip" \
            "https://icanhazip.com"
        do
            result=$(curl -4 -fsS --max-time 5 "$url" 2>/dev/null || true)
            result=$(echo "$result" | tr -d '[:space:]')
            if [[ "$result" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
                echo "$result"
                return
            fi
        done
    fi
    echo "Unavailable"
}

get_ipv6() {
    if installed curl; then
        curl -6 -fsS --max-time 5 https://api64.ipify.org 2>/dev/null || echo "Unavailable"
    else
        echo "curl not installed"
    fi
}

service_exists() {
    systemctl list-unit-files --type=service --no-legend 2>/dev/null |
        awk '{print $1}' | grep -Fxq "$1.service"
}

service_status() {
    if service_exists "$1"; then
        systemctl is-active "$1" 2>/dev/null || echo "Installed / inactive"
    else
        echo "Not detected"
    fi
}

check_path() {
    [[ -e "$1" ]]
}

# ==========================================================
# BANNER
# ==========================================================

echo -e "${BLUE}"
echo "     _    __  __ ___ ___  _   _ "
echo "    / \  |  \/  |_ _/ _ \| \ | |"
echo "   / _ \ | |\/| || | | | |  \| |"
echo "  / ___ \| |  | || | |_| | |\  |"
echo " /_/   \_\_|  |_|___\___/|_| \_|"
echo
echo "       VPS INFORMATION SYSTEM"
echo "       WEB + MINECRAFT PANELS"
echo "       VERSION $VERSION"
echo -e "${NC}"

if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}Run as root: sudo bash setup.sh${NC}"
    exit 1
fi

# ==========================================================
# 1. SERVER INFORMATION
# ==========================================================

section "1. SERVER INFORMATION"

if [[ -f /etc/os-release ]]; then
    . /etc/os-release
fi

item "Hostname" "$(hostname)"
item "Operating System" "${PRETTY_NAME:-Unknown}"
item "OS ID" "${ID:-Unknown}"
item "OS Version" "${VERSION_ID:-Unknown}"
item "Kernel" "$(uname -r)"
item "Architecture" "$(uname -m)"
item "Current Date" "$(date)"
item "Uptime" "$(uptime -p 2>/dev/null || uptime)"
item "Timezone" "$(timedatectl show -p Timezone --value 2>/dev/null)"

# ==========================================================
# 2. NETWORK INFORMATION
# ==========================================================

section "2. IP & NETWORK INFORMATION"

item "Public IPv4" "$(get_public_ip)"
item "Public IPv6" "$(get_ipv6)"
item "Private IP" "$(hostname -I 2>/dev/null)"
item "Gateway" "$(ip route show default 2>/dev/null | awk 'NR==1 {print $3}')"
item "DNS Servers" "$(awk '/^nameserver/ {print $2}' /etc/resolv.conf | paste -sd ', ' -)"
item "Interfaces" "$(ip -brief address 2>/dev/null | tr '\n' '; ')"

# ==========================================================
# 3. VIRTUALIZATION
# ==========================================================

section "3. VIRTUALIZATION INFORMATION"

item "Virtualization" "$(systemd-detect-virt 2>/dev/null || echo Unknown)"
item "Vendor" "$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)"
item "Product" "$(cat /sys/class/dmi/id/product_name 2>/dev/null)"
item "Machine ID" "Hidden"

# ==========================================================
# 4. CPU
# ==========================================================

section "4. CPU INFORMATION"

item "CPU Model" "$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | xargs)"
item "CPU Cores" "$(nproc)"
item "CPU Threads" "$(grep -c '^processor' /proc/cpuinfo)"
item "Load Average" "$(cat /proc/loadavg)"
item "CPU Usage" "$(top -bn1 2>/dev/null | grep -m1 'Cpu(s)' || echo Unknown)"

# ==========================================================
# 5. RAM
# ==========================================================

section "5. MEMORY INFORMATION"

free -h

echo
item "Total RAM" "$(free -h | awk '/Mem:/ {print $2}')"
item "Used RAM" "$(free -h | awk '/Mem:/ {print $3}')"
item "Available RAM" "$(free -h | awk '/Mem:/ {print $7}')"
item "Total Swap" "$(free -h | awk '/Swap:/ {print $2}')"
item "Used Swap" "$(free -h | awk '/Swap:/ {print $3}')"

# ==========================================================
# 6. STORAGE
# ==========================================================

section "6. STORAGE INFORMATION"

df -hT -x tmpfs -x devtmpfs

echo
item "Block Devices" "$(lsblk -dn -o NAME,SIZE,TYPE 2>/dev/null | tr '\n' '; ')"
item "Root Filesystem" "$(findmnt -no SOURCE,FSTYPE / 2>/dev/null)"

# ==========================================================
# 7. WEB SERVER
# ==========================================================

section "7. WEB SERVER DETECTION"

for cmd in nginx apache2 httpd caddy lsws openlitespeed; do
    if installed "$cmd"; then
        item "$cmd" "$(command -v "$cmd")"
    fi
done

for service in nginx apache2 httpd caddy lsws; do
    status=$(service_status "$service")
    if [[ "$status" != "Not detected" ]]; then
        item "$service service" "$status"
    fi
done

# ==========================================================
# 8. WEB HOSTING CONTROL PANELS
# ==========================================================

section "8. WEB HOSTING PANEL DETECTION"

WEB_FOUND=0

check_panel() {
    local name="$1"
    local path="$2"

    if check_path "$path"; then
        item "$name" "DETECTED ($path)"
        WEB_FOUND=1
    fi
}

check_panel "aaPanel" "/www/server/panel"
check_panel "CyberPanel" "/usr/local/CyberCP"
check_panel "HestiaCP" "/usr/local/hestia"
check_panel "CloudPanel" "/home/clp"
check_panel "Plesk" "/usr/local/psa"
check_panel "cPanel / WHM" "/usr/local/cpanel"
check_panel "DirectAdmin" "/usr/local/directadmin"
check_panel "Webmin" "/etc/webmin"
check_panel "Virtualmin" "/etc/webmin"
check_panel "ISPConfig" "/usr/local/ispconfig"
check_panel "FASTPANEL" "/usr/local/fastpanel2"
check_panel "VestaCP" "/usr/local/vesta"
check_panel "Froxlor" "/var/lib/froxlor"

if [[ $WEB_FOUND -eq 0 ]]; then
    echo "No recognized web hosting panel detected."
fi

# ==========================================================
# 9. MINECRAFT PANEL DETECTION
# ==========================================================

section "9. MINECRAFT PANEL DETECTION"

MC_FOUND=0

check_mc_panel() {
    local name="$1"
    local path="$2"

    if check_path "$path"; then
        item "$name" "DETECTED ($path)"
        MC_FOUND=1
    fi
}

check_mc_panel "Pterodactyl" "/var/www/pterodactyl"
check_mc_panel "Pelican" "/var/www/pelican"
check_mc_panel "PufferPanel" "/etc/pufferpanel"
check_mc_panel "Crafty Controller" "/opt/crafty"
check_mc_panel "AMP" "/opt/cubecoders/amp"
check_mc_panel "MineOS" "/var/games/minecraft"
check_mc_panel "Multicraft" "/home/minecraft/multicraft"
check_mc_panel "McMyAdmin" "/opt/mcmyadmin"

echo
echo "Minecraft panel service detection:"

for service in \
    wings \
    pufferpanel \
    crafty \
    minecraft \
    ampinstmgr \
    multicraft \
    mcmyadmin
do
    status=$(service_status "$service")
    if [[ "$status" != "Not detected" ]]; then
        item "$service" "$status"
        MC_FOUND=1
    fi
done

echo
echo "Minecraft process detection:"

if pgrep -af 'java.*(minecraft|paper|spigot|fabric|forge|velocity|waterfall)' 2>/dev/null; then
    MC_FOUND=1
else
    echo "No recognizable Minecraft Java server process found."
fi

echo
echo "Minecraft Docker containers:"

if installed docker; then
    containers=$(docker ps -a --format '{{.Names}} | {{.Image}}' 2>/dev/null |
        grep -Ei 'pterodactyl|pelican|pufferpanel|crafty|minecraft|itzg|amp' || true)

    if [[ -n "$containers" ]]; then
        echo "$containers"
        MC_FOUND=1
    else
        echo "No matching Docker containers."
    fi
else
    echo "Docker is not installed."
fi

if [[ $MC_FOUND -eq 0 ]]; then
    echo "No Minecraft panel installation confirmed."
fi

# ==========================================================
# 10. MINECRAFT PANEL COMPATIBILITY
# ==========================================================

section "10. MINECRAFT PANEL SUPPORT GUIDE"

cat <<'EOF'

PTERODACTYL
  Type       : Game server management panel
  Components : Panel + Wings + Docker
  OS         : Supported Linux distributions

PELICAN
  Type       : Game server management panel
  Components : Panel + Wings + Docker
  OS         : Supported Linux distributions

PUFFERPANEL
  Type       : Game server management panel
  Components : Web interface + daemon
  OS         : Supported Linux distributions

CRAFTY CONTROLLER
  Type       : Minecraft server management
  Components : Python + Web interface
  OS         : Supported Linux distributions

AMP
  Type       : Multi-game server management
  Components : AMP Instance Manager
  OS         : Supported Linux distributions

MINEOS
  Type       : Minecraft server management
  Components : Node.js + Web interface
  OS         : Depends on supported release

MULTICRAFT
  Type       : Minecraft server management
  Components : Panel + daemon
  OS         : Supported Linux distributions

MCMyAdmin
  Type       : Minecraft server management
  Components : Web interface + server daemon
  OS         : Check current project support

IMPORTANT:
  This is a compatibility guide, not an installation check.
  Check each project's current OS requirements before installing.
EOF

# ==========================================================
# 11. PROGRAMMING LANGUAGES
# ==========================================================

section "11. PROGRAMMING LANGUAGES"

for cmd in php python3 python node npm yarn bun ruby perl go java; do
    if installed "$cmd"; then
        item "$cmd" "$("$cmd" --version 2>&1 | head -1)"
    fi
done

# ==========================================================
# 12. DATABASES
# ==========================================================

section "12. DATABASE DETECTION"

for cmd in mysql mariadb psql redis-cli mongosh; do
    if installed "$cmd"; then
        item "$cmd" "$(command -v "$cmd")"
    fi
done

for service in mysql mariadb postgresql redis-server mongod; do
    status=$(service_status "$service")
    if [[ "$status" != "Not detected" ]]; then
        item "$service" "$status"
    fi
done

# ==========================================================
# 13. DOCKER
# ==========================================================

section "13. DOCKER & CONTAINER INFORMATION"

if installed docker; then
    docker --version
    echo
    docker ps -a 2>/dev/null || true
    echo
    item "Running Containers" "$(docker ps -q 2>/dev/null | wc -l)"
    item "Total Containers" "$(docker ps -aq 2>/dev/null | wc -l)"
else
    echo "Docker not installed."
fi

if installed podman; then
    podman --version
fi

# ==========================================================
# 14. FIREWALL
# ==========================================================

section "14. FIREWALL INFORMATION"

if installed ufw; then
    echo "UFW:"
    ufw status 2>/dev/null
fi

if installed firewall-cmd; then
    echo
    echo "Firewalld:"
    firewall-cmd --state 2>/dev/null
fi

if installed nft; then
    echo
    echo "NFTables:"
    nft list ruleset 2>/dev/null | head -30
fi

if installed iptables; then
    echo
    echo "IPTables:"
    iptables -S 2>/dev/null | head -20
fi

# ==========================================================
# 15. LISTENING PORTS
# ==========================================================

section "15. LISTENING PORTS"

if installed ss; then
    ss -tulpn 2>/dev/null
else
    echo "ss command unavailable."
fi

# ==========================================================
# 16. COMMON PANEL PORTS
# ==========================================================

section "16. COMMON HOSTING PANEL PORTS"

cat <<'EOF'
WEB HOSTING:

aaPanel           7800
CyberPanel        8090
HestiaCP          8083
CloudPanel        8443
Plesk             8443
cPanel            2083
WHM               2087
DirectAdmin       2222
Webmin            10000
ISPConfig         8080
FASTPANEL         8888
Cockpit           9090
Portainer         9443

MINECRAFT:

Pterodactyl       80 / 443
Pelican           80 / 443
Wings API         8080 (commonly configured)
PufferPanel       8080 (commonly configured)
Crafty Controller 8443 (commonly configured)
AMP               8080 (commonly configured)
Multicraft        8080 (commonly configured)

MINECRAFT GAME PORTS:

Java              25565 TCP
Bedrock           19132 UDP

NOTE:
Ports are common defaults only. Actual configuration
may use different ports. A listening port does not
prove that a panel is installed.
EOF

# ==========================================================
# 17. SECURITY
# ==========================================================

section "17. SECURITY INFORMATION"

item "SSH Service" "$(service_status sshd)"
if [[ "$(service_status sshd)" == "Not detected" ]]; then
    item "SSH Service Alternative" "$(service_status ssh)"
fi

item "SSH Listening Port" "$(
    ss -tlnp 2>/dev/null |
    grep -E 'sshd|ssh' |
    awk '{print $4}' | paste -sd ', ' -
)"

item "SELinux" "$(getenforce 2>/dev/null || echo Not available)"
item "Fail2ban" "$(service_status fail2ban)"

# ==========================================================
# 18. PACKAGE MANAGER
# ==========================================================

section "18. PACKAGE MANAGER"

for cmd in apt apt-get dnf yum zypper pacman apk; do
    if installed "$cmd"; then
        item "$cmd" "$(command -v "$cmd")"
    fi
done

# ==========================================================
# 19. VPS PANEL COMPATIBILITY SUMMARY
# ==========================================================

section "19. VPS COMPATIBILITY SUMMARY"

RAM_GB=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
ROOT_FREE=$(df -BG / 2>/dev/null | awk 'NR==2 {gsub("G","",$4); print $4}')
ROOT_FREE=${ROOT_FREE:-0}
OS_ID=${ID:-unknown}

item "Available RAM (approx)" "${RAM_GB} GB"
item "Root Free Disk" "${ROOT_FREE} GB"
item "Architecture" "$(uname -m)"
item "Detected OS" "$OS_ID"

echo
echo "Potential hosting panel choices:"

case "$OS_ID" in
    ubuntu|debian)
        echo "  - aaPanel"
        echo "  - HestiaCP"
        echo "  - CloudPanel"
        echo "  - Pterodactyl"
        echo "  - Pelican"
        echo "  - PufferPanel"
        echo "  - Crafty Controller"
        echo "  - AMP"
        ;;
    almalinux|rocky|rhel|centos)
        echo "  - DirectAdmin (supported releases)"
        echo "  - cPanel/WHM (supported releases)"
        echo "  - Pterodactyl (verify dependencies)"
        echo "  - Pelican (verify dependencies)"
        echo "  - PufferPanel"
        echo "  - Crafty Controller"
        echo "  - AMP"
        ;;
    *)
        echo "  - Verify panel compatibility for this distribution."
        ;;
esac

echo
echo "Resource assessment (rough guidance):"

if (( RAM_GB < 2 )); then
    echo "  LOW RAM: Many panels and Minecraft servers may struggle."
elif (( RAM_GB < 4 )); then
    echo "  BASIC: Lightweight panels and small servers may work."
elif (( RAM_GB < 8 )); then
    echo "  MODERATE: More hosting and Minecraft options available."
else
    echo "  HIGHER CAPACITY: More room for multiple services."
fi

if (( ROOT_FREE < 10 )); then
    echo "  WARNING: Less than 10 GB root disk space is free."
fi

echo
echo "Compatibility is not guaranteed. Verify the exact OS,"
echo "version, CPU architecture, RAM and storage requirements."
echo "Do not install multiple hosting panels on one VPS."

# ==========================================================
# 20. FINAL REPORT
# ==========================================================

section "20. SCAN COMPLETED"

item "Scanner Version" "$VERSION"
item "Scan Date" "$(date)"
item "Report File" "$REPORT"
item "Web Panels Detected" "$WEB_FOUND"
item "Minecraft Panels / Indicators" "$MC_FOUND"

echo
echo -e "${GREEN}"
echo "  VPS SCAN SUCCESSFULLY COMPLETED"
echo "  REPORT: $REPORT"
echo -e "${NC}"

line

echo "No server configuration was changed."
echo "No panel or package was installed."
echo "Public IP lookup requires an internet connection."
echo "Some detections are indicators and require verification."

