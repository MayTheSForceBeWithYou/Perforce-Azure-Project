#!/usr/bin/env bash
# Installs P4 Server on the P4 VM and starts it as a systemd service. Idempotent: run it
# again after any change and it only fixes what differs.
#
#   sudo P4LAB_ENV=./p4lab.env ./install-p4d.sh      (Invoke-Configure.ps1 does this for you)
#
# Steps
#   1. Prerequisites: Ubuntu 24.04, the data disk mounted at /p4
#   2. Perforce apt repository, with the signing key's fingerprint checked first
#   3. Pinned p4-server package plus the p4 client
#   4. Directories on /p4 owned by the perforce account
#   5. TLS: private key and self-signed certificate (p4d -Gc), fingerprint printed
#   6. systemd unit p4d.service, enabled and started
#   7. the daily backup timer (backup/p4-backup.timer)
#
# Unicode mode stays OFF and the server stays case-sensitive (the Linux default):
# reference/verified-facts.md explains why. Both must be decided before any data exists.
# The server's users, depots and rules are applied afterwards by seed-p4.sh.
. "$(dirname "$0")/lib.sh"

require_root
HERE="$(cd "$(dirname "$0")" && pwd)"

# The env file ships next to this script; install it where the service expects it.
install -d -m 755 /etc/perforce
if [[ "$ENV_FILE" != /etc/perforce/p4lab.env ]]; then
  install -m 644 "$ENV_FILE" /etc/perforce/p4lab.env
  ENV_FILE=/etc/perforce/p4lab.env
fi
load_env
require_vars P4_SERVER_PACKAGE_VERSION P4_REPO_KEY_FINGERPRINT P4ROOT P4JOURNAL P4LOG P4SSLDIR P4PORT P4_CHECKPOINT_DIR P4_TRIGGER_DIR

# 1. Prerequisites ---------------------------------------------------------------------------
. /etc/os-release
[[ "${VERSION_CODENAME:-}" == noble ]] || die "expected Ubuntu 24.04 (noble), found ${PRETTY_NAME:-unknown}"
mountpoint -q /p4 || die "/p4 isn't mounted. cloud-init mounts the data disk there: check 'cloud-init status --long' and 'ls -l /dev/disk/azure/'."
for cmd in curl gpg jq; do command -v "$cmd" >/dev/null || die "$cmd missing (cloud-init installs it): cloud-init status --long"; done

# 2. Repository ------------------------------------------------------------------------------
KEYRING=/usr/share/keyrings/perforce.gpg
if [[ ! -s "$KEYRING" ]]; then
  log "Downloading the Perforce package signing key"
  tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
  curl -fsSL https://package.perforce.com/perforce.pubkey -o "$tmp"
  fpr="$(gpg --show-keys --with-colons "$tmp" | awk -F: '$1=="fpr"{print $10; exit}')"
  [[ "$fpr" == "$P4_REPO_KEY_FINGERPRINT" ]] || die "signing key fingerprint is $fpr, expected $P4_REPO_KEY_FINGERPRINT. Don't install: check reference/verified-facts.md."
  gpg --dearmor < "$tmp" > "$KEYRING"
fi
echo "deb [signed-by=$KEYRING] https://package.perforce.com/apt/ubuntu noble release" > /etc/apt/sources.list.d/perforce.list

# 3. Packages --------------------------------------------------------------------------------
installed="$(dpkg-query -W -f='${Version}' p4-server 2>/dev/null || true)"
if [[ "$installed" != "$P4_SERVER_PACKAGE_VERSION" ]] || ! command -v p4 >/dev/null; then
  log "Installing p4-server=$P4_SERVER_PACKAGE_VERSION and the p4 client"
  apt-get update -q
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q "p4-server=$P4_SERVER_PACKAGE_VERSION" p4-cli
  apt-mark hold p4-server >/dev/null   # upgrades are a deliberate step, never an apt upgrade side effect
fi
P4D_BIN="$(command -v p4d || true)"
[[ -z "$P4D_BIN" && -x /opt/perforce/sbin/p4d ]] && P4D_BIN=/opt/perforce/sbin/p4d
[[ -x "$P4D_BIN" ]] || die "p4d not found after installing p4-server (dpkg -L p4-server | grep bin/)"
# env -u P4ROOT: with P4ROOT set but not created yet, -V prints a misleading root error.
log "p4d: $(env -u P4ROOT "$P4D_BIN" -V | grep '^Rev\.' || true)"

# 4. Account and directories -----------------------------------------------------------------
id perforce >/dev/null 2>&1 || useradd --system --home-dir /p4 --shell /usr/sbin/nologin perforce
for d in "$P4ROOT" "$(dirname "$P4JOURNAL")" "$(dirname "$P4LOG")" "$P4_CHECKPOINT_DIR" "$P4_TRIGGER_DIR"; do
  install -d -o perforce -g perforce -m 750 "$d"
done
install -d -o perforce -g perforce -m 700 "$P4SSLDIR"   # the admin guide requires owner-only access

# 5. TLS ---------------------------------------------------------------------------------------
if [[ ! -s "$P4SSLDIR/certificate.txt" ]]; then
  log "Generating the server's TLS key and self-signed certificate"
  sudo -u perforce env P4SSLDIR="$P4SSLDIR" "$P4D_BIN" -Gc
fi
chmod 600 "$P4SSLDIR"/privatekey.txt
log "TLS $(sudo -u perforce env P4SSLDIR="$P4SSLDIR" "$P4D_BIN" -Gf | grep -i fingerprint)"

# 6. Service -----------------------------------------------------------------------------------
sed "s|@P4D@|$P4D_BIN|" "$HERE/p4d.service" > /etc/systemd/system/p4d.service.new
if ! cmp -s /etc/systemd/system/p4d.service.new /etc/systemd/system/p4d.service; then
  mv /etc/systemd/system/p4d.service.new /etc/systemd/system/p4d.service
  systemctl daemon-reload
  systemctl is-active --quiet p4d && systemctl restart p4d
else
  rm /etc/systemd/system/p4d.service.new
fi
systemctl enable --now p4d
wait_for_p4d

# 7. Backup timer ------------------------------------------------------------------------------
sed "s|/opt/p4lab/config/p4|$HERE|" "$HERE/backup/p4-backup.service" > /etc/systemd/system/p4-backup.service
install -m 644 "$HERE/backup/p4-backup.timer" /etc/systemd/system/p4-backup.timer
systemctl daemon-reload
systemctl enable --now p4-backup.timer >/dev/null
log "P4 Server is running on $P4PORT. Next: seed-p4.sh"
