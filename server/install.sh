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
# (3.0.0 fix, 4 Dec 2026) Minecraft 26.1 and newer need Java 25 (1.20.5 to 1.21.x need 21, and 25 runs those too). The
# first 3.0.0 installer put Java 21 first, so the newest Minecraft stopped at once on his server: "UnsupportedClassVersionError
# ... class file version 69.0 ... only recognizes class file versions up to 65.0". Now Java 25 comes first. Ubuntu 22.04 /
# 24.04 have it in their updates; elsewhere (Debian 12 / 13) the Eclipse Temurin build comes from Adoptium's signed package
# list (taken away again if that does not work). Running the install again on a server with Java 21 adds 25, and the
# system's own choice (the newest) makes "java" Java 25.
temurin() {
  . /etc/os-release
  curl -fsSL https://packages.adoptium.net/artifactory/api/gpg/key/public | gpg --batch --yes --dearmor -o /usr/share/keyrings/adoptium.gpg 2>/dev/null || return 1
  echo "deb [signed-by=/usr/share/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb ${VERSION_CODENAME:-bookworm} main" > /etc/apt/sources.list.d/adoptium.list
  if apt-get update -qq >/dev/null 2>&1 && apt-get install -y -qq "temurin-$1-jre" >/dev/null 2>&1; then return 0; fi
  rm -f /etc/apt/sources.list.d/adoptium.list /usr/share/keyrings/adoptium.gpg; apt-get update -qq >/dev/null 2>&1 || true; return 1
}
if apt-get install -y -qq openjdk-25-jre-headless >/dev/null 2>&1; then :
elif temurin 25; then :
elif apt-get install -y -qq openjdk-21-jre-headless >/dev/null 2>&1; then echo "Only Java 21 could be installed: Minecraft up to 1.21 works, Minecraft 26 and newer need Ubuntu 24.04."
elif temurin 21; then echo "Only Java 21 could be installed: Minecraft up to 1.21 works, Minecraft 26 and newer need Ubuntu 24.04."
elif apt-get install -y -qq openjdk-17-jre-headless >/dev/null 2>&1; then echo "Only Java 17 could be installed: Minecraft 1.20.4 and older work, newer versions need Ubuntu 24.04."
else echo "Java could not be installed: Minecraft servers will not start (BeamNG servers work). Ubuntu 24.04 is the easiest system for Tandem Server."; fi
# (Where an older Java was already there, make sure "java" is the newest one now: the owner may have picked one by hand.)
newest=$(ls -d /usr/lib/jvm/*25*/bin/java 2>/dev/null | head -1 || true)
if [ -n "$newest" ] && command -v update-alternatives >/dev/null 2>&1; then update-alternatives --set java "$newest" >/dev/null 2>&1 || true; fi
java -version 2>&1 | head -1 || true

say "Tandem Server"
id tandem >/dev/null 2>&1 || useradd --system --home-dir /var/lib/tandem-server --shell /usr/sbin/nologin tandem
mkdir -p /opt/tandem-server /var/lib/tandem-server
chown tandem:tandem /var/lib/tandem-server && chmod 700 /var/lib/tandem-server
# ((3.1) `tandem-server update` on a server that takes only signed updates: the program comes from the developer's GitHub
#  release, checked against the sums whose signature the running program checked (TANDEM_SIGNED_SUMS).)
TANDEM_SIGNED_SUMS="${TANDEM_SIGNED_SUMS:-}"; TANDEM_SIGNED_BASE="${TANDEM_SIGNED_BASE:-}"
if [ -n "$TANDEM_SIGNED_SUMS" ] && [ -f "$TANDEM_SIGNED_SUMS" ] && [ -n "$TANDEM_SIGNED_BASE" ]; then
  curl -fsSL "$TANDEM_SIGNED_BASE/tandem-server.cjs" -o /opt/tandem-server/tandem-server.cjs.new
  want=$(awk '$1=="file" && $2=="tandem-server.cjs"{print $3}' "$TANDEM_SIGNED_SUMS")
else
  curl -fsSL "$BASE/tandem-server.cjs" -o /opt/tandem-server/tandem-server.cjs.new
  curl -fsSL "$BASE/SHA256SUMS" -o /opt/tandem-server/SHA256SUMS
  want=$(awk '/tandem-server.cjs/{print $1}' /opt/tandem-server/SHA256SUMS)
fi
got=$(sha256sum /opt/tandem-server/tandem-server.cjs.new | awk '{print $1}')
if [ -z "$want" ] || [ "$want" != "$got" ]; then echo "The download arrived damaged. Run the command again."; rm -f /opt/tandem-server/tandem-server.cjs.new; exit 1; fi
mv /opt/tandem-server/tandem-server.cjs.new /opt/tandem-server/tandem-server.cjs
# (Installing again replaces a version installed from Tandem: this one is the newest.)
rm -f /var/lib/tandem-server/app/tandem-server.cjs

cat > /usr/local/bin/tandem-server <<'WRAP'
#!/bin/sh
# tandem-server code | reset-owner | status | log | update
# ((3.1, found by the lab on Debian 12/13: a fresh Debian has no sudo, and "sudo -u tandem" stopped this command.
#  runuser is in util-linux, on every Debian and Ubuntu.))
as_tandem() { if command -v runuser >/dev/null 2>&1; then runuser -u tandem -- "$@"; else sudo -u tandem "$@"; fi; }
case "$1" in
  status) exec systemctl status tandem-server --no-pager ;;
  log) exec journalctl -u tandem-server -n 80 --no-pager ;;
  update)
    # ((3.1) The running program checks the developer's signature first (signed-installer); only a server that never saw a
    #  signed update still takes the website's installer.)
    prog=/opt/tandem-server/tandem-server.cjs; [ -f /var/lib/tandem-server/app/tandem-server.cjs ] && prog=/var/lib/tandem-server/app/tandem-server.cjs
    tmp=$(mktemp -d); chown tandem "$tmp"
    as_tandem node "$prog" signed-installer --out "$tmp" --data /var/lib/tandem-server; code=$?
    if [ "$code" = 0 ]; then TANDEM_SIGNED_SUMS="$tmp/server-sums.txt" TANDEM_SIGNED_BASE="https://github.com/moha701/beamng-friends-launcher/releases/latest/download" bash "$tmp/install.sh"; code=$?; rm -rf "$tmp"; exit $code; fi
    rm -rf "$tmp"
    if [ "$code" = 3 ]; then curl -fsSL "${TANDEM_SERVER_BASE:-https://moha701.github.io/server}/install.sh" | bash; exit $?; fi
    echo "This server takes only updates signed by Tandem's developer, and no signed one could be checked just now. Nothing was changed. Try again later."; exit 1 ;;
  reset-owner) systemctl stop tandem-server; as_tandem node /opt/tandem-server/tandem-server.cjs reset-owner --data /var/lib/tandem-server; systemctl start tandem-server; exit 0 ;;
  *) if command -v runuser >/dev/null 2>&1; then exec runuser -u tandem -- node /opt/tandem-server/tandem-server.cjs "${1:-code}" --data /var/lib/tandem-server; fi
     exec sudo -u tandem node /opt/tandem-server/tandem-server.cjs "${1:-code}" --data /var/lib/tandem-server ;;
esac
WRAP
chmod 755 /usr/local/bin/tandem-server

# (3.0.0 fix, 4 Dec 2026) The service may run 32-bit x86 programs too: Valve's SteamCMD (it downloads Valheim, 7 Days to
# Die, Palworld, Project Zomboid...) and Assetto Corsa's acServer are 32-bit. With only "native" (the first 3.0.0 unit)
# the system killed them at their first system call ("Bad system call"), so no game from Steam could be downloaded.
# Every other limit stays. Other machines (ARM) keep "native" only: those programs do not exist for them.
case "$(uname -m)" in x86_64|amd64) ARCHS="native x86" ;; *) ARCHS="native" ;; esac
cat > /etc/systemd/system/tandem-server.service <<UNIT
[Unit]
Description=Tandem Server
After=network-online.target
Wants=network-online.target

[Service]
User=tandem
Group=tandem
# A newer program the owner installed from Tandem (Update button) is in the server's own folder; else the installed one.
ExecStart=/bin/sh -c 'f=/var/lib/tandem-server/app/tandem-server.cjs; [ -f "\$f" ] || f=/opt/tandem-server/tandem-server.cjs; exec node "\$f" run --data /var/lib/tandem-server'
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
SystemCallArchitectures=$ARCHS
UMask=0077
ReadWritePaths=/var/lib/tandem-server
# (3.1) ARK: Survival Evolved's server wants up to 100000 open files (ark.wiki.gg, "Dedicated server setup").
LimitNOFILE=100000

[Install]
WantedBy=multi-user.target
UNIT

say "Tuning the machine for games"
# (3.0.0, Part F "at install, the machine itself is tuned once") Each part is skipped quietly where it cannot be done
# (a container, an old kernel): the install never stops for it. Running the install again keeps the same settings.
tune_machine() {
  etc="${TANDEM_ETC:-/etc}"
  # Memory compression: part of memory used as compressed swap (zram), so a full memory slows down instead of crashing.
  if [ ! -e "$etc/default/zramswap" ] && apt-get install -y -qq zram-tools >/dev/null 2>&1; then
    printf 'ALGO=zstd\nPERCENT=25\nPRIORITY=100\n' > "$etc/default/zramswap"; systemctl restart zramswap >/dev/null 2>&1 || true
    echo "Memory compression is on (a quarter of the memory, zstd)."
  fi
  # A safety cushion on the disk: a swap file of 2 GB when there is no swap file yet and the disk has room (over 15 GB free).
  swap="${TANDEM_SWAPFILE:-/swapfile-tandem}"
  free_gb=$(df -P -BG / 2>/dev/null | awk 'NR==2{gsub("G","",$4); print $4+0}')
  if [ ! -e "$swap" ] && [ "${free_gb:-0}" -gt 15 ] && ! awk '$2 == "file" { found = 1 } END { exit !found }' /proc/swaps 2>/dev/null; then
    if { fallocate -l 2G "$swap" 2>/dev/null || dd if=/dev/zero of="$swap" bs=1M count=2048 status=none 2>/dev/null; } && chmod 600 "$swap" && mkswap "$swap" >/dev/null 2>&1 && swapon -p 10 "$swap" 2>/dev/null; then
      grep -q "^$swap " "$etc/fstab" 2>/dev/null || echo "$swap none swap sw,pri=10 0 0" >> "$etc/fstab"
      echo "A 2 GB safety cushion on the disk is on (used only when memory and its compression are full)."
    else rm -f "$swap"; fi
  fi
  # Memory and network settings for game servers: swap only when needed, bigger buffers for games' UDP, and BBR (smoother
  # sending over long distances) where the kernel has it.
  {
    echo "# Tandem Server: settings for game servers (written by the installer)"
    echo "vm.swappiness = 10"
    echo "net.core.rmem_max = 8388608"; echo "net.core.wmem_max = 8388608"
    echo "net.core.rmem_default = 1048576"; echo "net.core.wmem_default = 1048576"
    echo "net.core.netdev_max_backlog = 5000"
    if modprobe tcp_bbr >/dev/null 2>&1 || grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then echo "net.core.default_qdisc = fq"; echo "net.ipv4.tcp_congestion_control = bbr"; fi
  } > "$etc/sysctl.d/90-tandem-server.conf"
  sysctl -q -p "$etc/sysctl.d/90-tandem-server.conf" >/dev/null 2>&1 || true
  # The clock, kept right by the internet's time servers (sign-ins, backups and schedules need the right time).
  timedatectl set-ntp true >/dev/null 2>&1 || true
  echo "Memory, network and clock are set for games."
}
tune_machine || true

# (3.0.0, milestone 6) Games from Steam (Valheim and the next ones) are downloaded by Valve's SteamCMD, which needs the
# 32-bit C library; Valheim's server also asks for libatomic and libpulse. Small packages; a failure here only means
# those games cannot be downloaded (said by the server when one is chosen).
# ((3.0.0 fix, 4 Dec 2026) One package at a time, so one that a system does not have never stops the others; the 32-bit C
# library (libc6-i386, /lib/ld-linux.so.2) is named on its own: without it SteamCMD stops with code 127 at once, as on
# his first server, which was installed before these lines existed.)
lib32=0
for pkg in libc6-i386 lib32gcc-s1 lib32stdc++6 libatomic1 libpulse0; do apt-get install -y -qq "$pkg" >/dev/null 2>&1 || true; done
[ -e /lib/ld-linux.so.2 ] || apt-get install -y -qq lib32gcc1 >/dev/null 2>&1 || true
[ -e /lib/ld-linux.so.2 ] && lib32=1
# ((3.0.1) tModLoader (modded Terraria) runs on .NET, which stops at once without the ICU library ("Couldn't find a valid
# ICU package installed on the system"). The system's own ICU, whatever its number is on this system.)
icu=$(apt-cache search --names-only '^libicu[0-9]+$' 2>/dev/null | awk '{print $1}' | sort -V | tail -1 || true)
[ -n "$icu" ] && apt-get install -y -qq "$icu" >/dev/null 2>&1 || true
# ((3.1) Don't Starve Together's server reads libcurl-gnutls (the package's name changed in Ubuntu 24.04: one of the two is there).)
for pkg in libcurl3t64-gnutls libcurl3-gnutls; do apt-get install -y -qq "$pkg" >/dev/null 2>&1 || true; done
# ((3.1) Core Keeper's server needs a virtual screen on Linux (its own _launch.sh would install these as root; Tandem never runs it).)
for pkg in xvfb libxi6; do apt-get install -y -qq "$pkg" >/dev/null 2>&1 || true; done
# ((3.1) Factorio's server comes as a .tar.xz from factorio.com: tar needs xz to unpack it.)
apt-get install -y -qq xz-utils >/dev/null 2>&1 || true
# ((3.1, G0) Games whose server is only for Windows (Enshrouded) run under Wine: the system's own 64-bit Wine.)
apt-get install -y -qq --no-install-recommends wine64 >/dev/null 2>&1 || echo "Wine could not be installed: servers of Windows-only games (Enshrouded) will not start."
if [ "$lib32" = 1 ]; then echo "The 32-bit library for games from Steam is there."; else echo "The 32-bit library for Steam games could not be installed: games from Steam (Valheim, 7 Days to Die, Palworld, Project Zomboid) cannot be downloaded on this server."; fi

say "Ports"
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  ufw allow 30814/tcp >/dev/null; ufw allow 30814/udp >/dev/null; ufw allow 30815/tcp >/dev/null; echo "Opened 30814 (TCP and UDP) and 30815 (TCP) in the firewall."
  # (3.0.0, H8) Minecraft's own port, used only when the owner turns on "Open to Minecraft directly" (nothing listens on it otherwise).
  ufw allow 25565/tcp >/dev/null; echo "Opened 25565 (TCP) for Minecraft, used only when you open the server to Minecraft directly."
  # (3.0.0, H8) Geyser's port for Bedrock players (phones, tablets, consoles), used only when the owner lets them in.
  # (3.1) Bedrock 26.60 (27 Oct 2026) connects only over NetherNet: Geyser's signalling needs TCP on the same port as the
  # game's UDP (geysermc.org/blog/preparing-for-nethernet, read 9 Dec 2026; seen in the lab: "Built-in signaling started on http://0.0.0.0:<port>").
  ufw allow 19132/udp >/dev/null; ufw allow 19132/tcp >/dev/null; echo "Opened 19132 (UDP and TCP) for Minecraft Bedrock players, used only when you let them in."
  # (3.0.0, Part I) The live web map of a Paper server (squaremap's own web server), used only when the owner turns it on.
  ufw allow 8080/tcp >/dev/null; echo "Opened 8080 (TCP) for the live web map, used only when you turn it on."
  # (3.0.0, milestone 6) Valheim's own two ports (Join IP), used only by a Valheim server.
  ufw allow 2456:2457/udp >/dev/null; echo "Opened 2456-2457 (UDP) for Valheim, used only by a Valheim server."
  ufw allow 7777/tcp >/dev/null; echo "Opened 7777 (TCP) for Terraria, used only by a Terraria server."
  ufw allow 26900/tcp >/dev/null; ufw allow 26900:26902/udp >/dev/null; echo "Opened 26900 (TCP) and 26900-26902 (UDP) for 7 Days to Die, used only by a 7 Days to Die server."
  ufw allow 8211/udp >/dev/null; echo "Opened 8211 (UDP) for Palworld, used only by a Palworld server."
  ufw allow 7777/udp >/dev/null; ufw allow 8888/tcp >/dev/null; echo "Opened 7777 (UDP) and 8888 (TCP) for Satisfactory (with 7777 TCP above), used only by a Satisfactory server."
  ufw allow 16261:16262/udp >/dev/null; echo "Opened 16261-16262 (UDP) for Project Zomboid, used only by a Project Zomboid server."
  ufw allow 10999:11000/udp >/dev/null; echo "Opened 10999-11000 (UDP) for Don't Starve Together, used only by a Don't Starve Together server."
  ufw allow 7778 >/dev/null; echo "Opened 7778 (TCP and UDP) for Core Keeper's direct connect, used only when you turn it on."
  ufw allow 27015/udp >/dev/null; echo "Opened 27015 (UDP) for Garry's Mod, used only by a Garry's Mod server."
  ufw allow 34197/udp >/dev/null; echo "Opened 34197 (UDP) for Factorio, used only by a Factorio server."
  ufw allow 27016/udp >/dev/null; echo "Opened 27016 (UDP) for Unturned (with 27015 above), used only by an Unturned server."
  ufw allow 15636:15637/udp >/dev/null; echo "Opened 15636-15637 (UDP) for Enshrouded, used only by an Enshrouded server."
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
  if command -v sudo >/dev/null 2>&1; then echo "(See the code again any time with:  sudo tandem-server code)"; else echo "(See the code again any time with:  tandem-server code)"; fi
else
  printf '\033[1;32mTandem Server is updated and running.\033[0m Its owner and settings were kept.\n'
fi
