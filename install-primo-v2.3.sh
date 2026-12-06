#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
# Primo installer V2.3
trap 'echo "Installation failed at line $LINENO. Fix the error and rerun." >&2' ERR
: "${PREFIX:?Run inside native Termux}"
[[ "$PREFIX" == /data/data/com.termux/files/usr ]] || { echo 'Run inside native Termux, not Ubuntu'; exit 1; }
[[ $(uname -m) == aarch64 ]] || { echo 'ARM64 required'; exit 1; }
WALLET='RCPbxgUUSer9jRmDn7ap51jMCy7vbKXvfP'
MAX_THREADS=$(nproc)
while true; do
  read -rp 'Worker name: ' WORKER
  [[ $WORKER =~ ^[A-Za-z0-9_-]{1,64}$ ]] && break
  echo 'Use 1-64 letters, digits, hyphens or underscores.'
done
while true; do
  read -rp "CPU threads (1-$MAX_THREADS) [default: $MAX_THREADS]: " THREADS
  THREADS=${THREADS:-$MAX_THREADS}
  if [[ $THREADS =~ ^[1-9][0-9]{0,2}$ ]] && (( THREADS <= MAX_THREADS )); then break; fi
  echo 'Invalid CPU thread count.'
done
DIR="$HOME/PRIMO-MINER"
mkdir -p "$DIR" "$HOME/.termux/boot"
chmod 700 "$DIR"
if command -v minerctl >/dev/null && [[ -f "$DIR/managed-v1" ]]; then minerctl stop; fi
export DEBIAN_FRONTEND=noninteractive
apt update
apt -o Dpkg::Options::=--force-confold full-upgrade -y
apt install -y curl screen procps nano util-linux
if ! curl --version >/dev/null 2>&1; then
  echo "Repairing OpenSSL and curl..."
  apt install --reinstall -y openssl openssl-tool libcurl curl
fi
curl --version >/dev/null
if ! command -v primo-arm-miner >/dev/null; then
  curl --fail --silent --show-error --location https://primolab.dev/install.sh -o "$DIR/vendor-install.sh"
  sh "$DIR/vendor-install.sh"
fi
command -v primo-arm-miner >/dev/null
primo-arm-miner --version
[[ ! -f "$DIR/config.json" ]] || cp "$DIR/config.json" "$DIR/config.json.bak"
cat > "$DIR/config.json" <<CFG
{"algo":"verus","url":"stratum+tcp://sg.vipor.net:5040","user":"$WALLET.$WORKER","pass":"x","threads":$THREADS}
CFG
cat > "$DIR/auto-miner.sh" <<'RUN'
#!/data/data/com.termux/files/usr/bin/bash
cd "$HOME/PRIMO-MINER" || exit 1
exec 9>runner.lock
flock -n 9 || exit 0
child=''
trap 'if [[ -n "$child" ]]; then kill "$child" 2>/dev/null || :; wait "$child" 2>/dev/null || :; fi; exit 0' HUP INT TERM
while true; do
  echo "$(date) Starting Primo"
  primo-arm-miner -c config.json &
  child=$!
  wait "$child"
  child=''
  echo "$(date) Miner exited; retry in 10 seconds"
  sleep 10
done
RUN
cat > "$PREFIX/bin/minerctl" <<'CTL'
#!/data/data/com.termux/files/usr/bin/bash
set -u
DIR="$HOME/PRIMO-MINER"
case "${1:-status}" in
 start)
  exec 8>"$DIR/control.lock"
  flock 8
  screen -wipe >/dev/null 2>&1 || :
  if screen -ls | grep -Eq '[[:digit:]]+\.primo[[:space:]].*\((Detached|Attached)\)'; then echo 'Already running'; exit 0; fi
  if pgrep -x primo-arm-miner >/dev/null; then echo 'Primo already running outside Screen'; exit 1; fi
  termux-wake-lock
  if [[ -f "$DIR/mining.log" ]] && (( $(wc -c < "$DIR/mining.log") > 10485760 )); then mv -f "$DIR/mining.log" "$DIR/mining.log.1"; fi
  touch "$DIR/mining.log"
  screen -dmS primo -L -Logfile "$DIR/mining.log" "$DIR/auto-miner.sh" 8>&-
  sleep 2
  screen -S primo -X logfile flush 1 2>/dev/null || :
  screen -ls
  screen -ls | grep -Eq '[[:digit:]]+\.primo[[:space:]].*\((Detached|Attached)\)' || { echo "Screen failed to start" >&2; exit 1; }
  ;;
 stop)
  screen -S primo -X quit 2>/dev/null || :
  for i in $(seq 1 10); do
    pgrep -x primo-arm-miner >/dev/null || break
    sleep 1
  done
  if pgrep -x primo-arm-miner >/dev/null; then echo 'Miner still running; inspect status'; exit 1; fi
  termux-wake-unlock
  echo 'Stopped'
  ;;
 restart) "$0" stop && "$0" start ;;
 status)
  screen -wipe >/dev/null 2>&1 || :
  screen -ls || :
  if pgrep -ax primo-arm-miner; then echo 'Miner process running'; else echo 'Miner process OFFLINE (or restarting)'; fi
  if [[ -f "$DIR/mining.log" ]]; then
    echo '=== Latest recorded share ==='
    grep -aiE 'accepted|rejected' "$DIR/mining.log" | tail -n 3 || :
    echo '=== Latest recorded hashrate ==='
    grep -aiE 'hashrate|[kMGT]H/s' "$DIR/mining.log" | tail -n 3 || :
    echo '=== Log last modified ==='
    stat -c '%y' "$DIR/mining.log"
  fi
  ;;
 show)
  screen -wipe >/dev/null 2>&1 || :
  if [[ -t 0 && -t 1 ]] && screen -ls 2>/dev/null | grep -Eq '[[:digit:]]+\.primo[[:space:]].*\((Detached|Attached)\)'; then
    screen -D -r primo && exit 0
  fi
  echo 'Screen unavailable; showing live mining log. Ctrl+C exits viewer only.'
  exec "$0" log
  ;;
 log)
  touch "$DIR/mining.log"
  exec tail -n 40 -F "$DIR/mining.log"
  ;;
 edit) nano "$DIR/config.json" ;;
 *) echo 'Usage: minerctl start|stop|restart|status|show|log|edit'; exit 1 ;;
esac
CTL
cat > "$HOME/.termux/boot/start-primo.sh" <<'BOOT'
#!/data/data/com.termux/files/usr/bin/bash
export PATH=/data/data/com.termux/files/usr/bin:$PATH
sleep 30
minerctl start >> "$HOME/PRIMO-MINER/boot.log" 2>&1
# Android may block foreground launches; mining is independent of display.
for i in $(seq 1 60); do
  if screen -ls 2>/dev/null | grep -Eq '[[:digit:]]+\.primo[[:space:]].*\((Detached|Attached)\)'; then
    am start -n com.termux/.app.TermuxActivity >> "$HOME/PRIMO-MINER/boot.log" 2>&1 || :
    break
  fi
  sleep 2
done
BOOT
# Replace the older standalone display hook if present.
if [[ -f "$HOME/.termux/boot/99-auto-display.sh" ]]; then
  mv "$HOME/.termux/boot/99-auto-display.sh" "$DIR/99-auto-display.sh.bak"
fi
cat > "$DIR/auto-display.sh" <<'DISPLAY'
if [[ $- == *i* && -z ${STY:-} && -t 0 && -t 1 ]]; then
  if screen -ls 2>/dev/null | grep -Eq '[[:digit:]]+\.primo[[:space:]].*\((Detached|Attached)\)'; then
    screen -D -r primo || :
  fi
fi
DISPLAY
# Termux commonly launches Bash as a login shell. Install hooks in both paths.
for rc in "$HOME/.bashrc" "$HOME/.bash_profile"; do
  if [[ "$rc" == "$HOME/.bash_profile" && ! -e "$rc" ]]; then
    printf '%s\n' '[[ ! -f ~/.profile ]] || source ~/.profile' > "$rc"
  fi
  if ! grep -Eq '# PRIMO V2\.[123] DISPLAY' "$rc" 2>/dev/null; then
    cat >> "$rc" <<'HOOK'

# PRIMO V2.3 DISPLAY
if [[ -z ${PRIMO_DISPLAY_CHECKED:-} ]]; then
  PRIMO_DISPLAY_CHECKED=1
  source "$HOME/PRIMO-MINER/auto-display.sh"
fi
HOOK
  fi
done
chmod +x "$DIR/auto-miner.sh" "$PREFIX/bin/minerctl" "$HOME/.termux/boot/start-primo.sh"
touch "$DIR/managed-v1"
# Install simple aliases as executable wrappers.
for action in start stop restart status show log edit; do
 printf '#!/data/data/com.termux/files/usr/bin/bash\nexec minerctl %s "$@"\n' "$action" > "$PREFIX/bin/$action-miner"
 chmod +x "$PREFIX/bin/$action-miner"
done
echo "Configured $WORKER ($THREADS threads)"
minerctl start
echo 'Use minerctl show or minerctl log to verify accepted shares.'
echo 'Detach Screen with Ctrl+A then D; exit log viewer with Ctrl+C.'
