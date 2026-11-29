#!/usr/bin/env bash
# Tandem Server installer (2.4.2). Ubuntu 22.04 / 24.04 (best; 26.04 too) or Debian 12 / 13, on a fresh rented server.
# Paste this one line on the server:   curl -fsSL https://moha701.github.io/server/install.sh | sudo bash
# Running it again updates Tandem Server and keeps its owner and settings.
set -euo pipefail
BASE="${TANDEM_SERVER_BASE:-https://moha701.github.io/server}"
if [ "$(id -u)" != 0 ]; then echo "Please run it with sudo:  curl -fsSL $BASE/install.sh | sudo bash"; exit 1; fi
export DEBIAN_FRONTEND=noninteractive
say() { printf '\n\033[1;36m== %s\033[0m\n' "$1"; }

say "Tandem Server: installing (a few minutes)"
apt-get update -qq
apt-get install -y -qq ca-certificates curl gnupg >/dev/null

say "Node.js"
need_node=1
if command -v node >/dev/null 2>&1; then v=$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0); [ "$v" -ge 20 ] && need_node=0; fi
if [ "$need_node" = 1 ]; then
  # ((2.4.2) NodeSource first; on a system it does not know yet (a brand-new Ubuntu), the system's own Node.js.)
  if ! { curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null 2>&1 && apt-get install -y -qq nodejs >/dev/null 2>&1; }; then
    echo "Trying the system's own Node.js."; rm -f /etc/apt/sources.list.d/nodesource.list; apt-get update -qq >/dev/null 2>&1 || true; apt-get install -y -qq nodejs >/dev/null 2>&1 || true
  fi
fi
v=$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)
if [ "$v" -lt 20 ]; then echo "Node.js 20 or newer could not be installed. Reinstall the server with Ubuntu 24.04 (in your provider's panel) and run this line again."; exit 1; fi
node --version

say "Java (for Minecraft servers)"
# Minecraft 1.20.5 and newer need Java 21. Ubuntu 22.04 / 24.04 and Debian 13 have it; Debian 12 does not, so there the
# Eclipse Temurin build comes from Adoptium's signed package list (taken away again if that does not work).
temurin() {
  . /etc/os-release
  curl -fsSL https://packages.adoptium.net/artifactory/api/gpg/key/public | gpg --batch --yes --dearmor -o /usr/share/keyrings/adoptium.gpg 2>/dev/null || return 1
  echo "deb [signed-by=/usr/share/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb ${VERSION_CODENAME:-bookworm} main" > /etc/apt/sources.list.d/adoptium.list
  if apt-get update -qq >/dev/null 2>&1 && apt-get install -y -qq temurin-21-jre >/dev/null 2>&1; then return 0; fi
  rm -f /etc/apt/sources.list.d/adoptium.list /usr/share/keyrings/adoptium.gpg; apt-get update -qq >/dev/null 2>&1 || true; return 1
}
# ((2.4.2) Newer systems (Ubuntu 26.04) may carry only a newer Java: 25 runs every Minecraft that 21 runs.)
if apt-get install -y -qq openjdk-21-jre-headless >/dev/null 2>&1; then :
elif apt-get install -y -qq openjdk-25-jre-headless >/dev/null 2>&1; then :
elif temurin; then :
elif apt-get install -y -qq openjdk-17-jre-headless >/dev/null 2>&1; then echo "Only Java 17 could be installed: Minecraft 1.20.4 and older work, newer versions need Ubuntu 24.04."
else echo "Java could not be installed: Minecraft servers will not start (BeamNG servers work). Ubuntu 24.04 is the easiest system for Tandem Server."; fi
java -version 2>&1 | head -1 || true

say "Tandem Server"
id tandem >/dev/null 2>&1 || useradd --system --home-dir /var/lib/tandem-server --shell /usr/sbin/nologin tandem
mkdir -p /opt/tandem-server /var/lib/tandem-server
chown tandem:tandem /var/lib/tandem-server && chmod 700 /var/lib/tandem-server
curl -fsSL "$BASE/tandem-server.cjs" -o /opt/tandem-server/tandem-server.cjs.new
curl -fsSL "$BASE/SHA256SUMS" -o /opt/tandem-server/SHA256SUMS
want=$(awk '/tandem-server.cjs/{print $1}' /opt/tandem-server/SHA256SUMS)
got=$(sha256sum /opt/tandem-server/tandem-server.cjs.new | awk '{print $1}')
if [ -z "$want" ] || [ "$want" != "$got" ]; then echo "The download arrived damaged. Run the command again."; rm -f /opt/tandem-server/tandem-server.cjs.new; exit 1; fi
mv /opt/tandem-server/tandem-server.cjs.new /opt/tandem-server/tandem-server.cjs
# (Installing again replaces a version installed from Tandem: this one is the newest.)
rm -f /var/lib/tandem-server/app/tandem-server.cjs

cat > /usr/local/bin/tandem-server <<'WRAP'
#!/bin/sh
# tandem-server code | reset-owner | status | log | update
case "$1" in
  status) exec systemctl status tandem-server --no-pager ;;
  log) exec journalctl -u tandem-server -n 80 --no-pager ;;
  update) curl -fsSL "${TANDEM_SERVER_BASE:-https://moha701.github.io/server}/install.sh" | bash; exit $? ;;
  reset-owner) systemctl stop tandem-server; sudo -u tandem node /opt/tandem-server/tandem-server.cjs reset-owner --data /var/lib/tandem-server; systemctl start tandem-server; exit 0 ;;
  *) exec sudo -u tandem node /opt/tandem-server/tandem-server.cjs "${1:-code}" --data /var/lib/tandem-server ;;
esac
WRAP
chmod 755 /usr/local/bin/tandem-server

cat > /etc/systemd/system/tandem-server.service <<'UNIT'
[Unit]
Description=Tandem Server
After=network-online.target
Wants=network-online.target

[Service]
User=tandem
Group=tandem
# A newer program the owner installed from Tandem (Update button) is in the server's own folder; else the installed one.
ExecStart=/bin/sh -c 'f=/var/lib/tandem-server/app/tandem-server.cjs; [ -f "$f" ] || f=/opt/tandem-server/tandem-server.cjs; exec node "$f" run --data /var/lib/tandem-server'
Restart=always
RestartSec=5
# The program runs as its own user with no special rights and can write only its own folder.
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
PrivateDevices=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
ProtectClock=true
ProtectHostname=true
RestrictSUIDSGID=true
RestrictNamespaces=true
LockPersonality=true
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK
CapabilityBoundingSet=
AmbientCapabilities=
SystemCallArchitectures=native
UMask=0077
ReadWritePaths=/var/lib/tandem-server
LimitNOFILE=8192

[Install]
WantedBy=multi-user.target
UNIT

say "Ports"
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  ufw allow 30814/tcp >/dev/null; ufw allow 30814/udp >/dev/null; ufw allow 30815/tcp >/dev/null; echo "Opened 30814 (TCP and UDP) and 30815 (TCP) in the firewall."
else echo "No firewall is on: ports 30814 and 30815 are open."; fi

systemctl daemon-reload
systemctl enable tandem-server >/dev/null 2>&1
systemctl restart tandem-server

say "Starting"
code=""
for i in $(seq 1 30); do
  if [ -s /var/lib/tandem-server/claim-code.txt ]; then code=$(cat /var/lib/tandem-server/claim-code.txt); break; fi
  if [ -s /var/lib/tandem-server/state.json ] && grep -q '"owner"' /var/lib/tandem-server/state.json; then break; fi
  sleep 1
done
ip=$(curl -fsS4 --max-time 5 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')
echo
if [ -n "$code" ]; then
  printf '\033[1;32mTandem Server is running.\033[0m\n\nIn Tandem, open  My servers > Add a server  and type:\n\n'
  printf '   Address:  \033[1m%s\033[0m\n   Code:     \033[1m%s\033[0m\n\n' "$ip" "$code"
  echo "(See the code again any time with:  sudo tandem-server code)"
else
  printf '\033[1;32mTandem Server is updated and running.\033[0m Its owner and settings were kept.\n'
fi
