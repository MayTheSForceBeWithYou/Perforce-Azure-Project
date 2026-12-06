#!/usr/bin/env bash
# Backup and restore, as the lab uses them between sessions, against the local test server.
# Sourced by run-local-pipeline.sh --backup-restore (p4d runs under its systemd unit, and
# seed-p4.sh and seed-game.sh have run). Evidence goes to /tmp/p4lab-e2e-evidence.
#
# Uses from the caller: P4PORT, SECRETS_DIR, WORK, ok, fail, log.

EVIDENCE=/tmp/p4lab-e2e-evidence; rm -rf "$EVIDENCE"; mkdir -p "$EVIDENCE"
BACKUP=/opt/p4lab/config/p4/backup/p4-backup.sh
RESTORE=/opt/p4lab/config/p4/backup/p4-restore.sh
SU() { P4PORT="ssl:localhost:${P4PORT##*:}" P4USER=p4admin P4TICKETS=/p4/.p4tickets P4TRUST=/p4/.p4trust p4 "$@"; }
latest() { SU changes -m1 //game/... | awk '{print $2}'; }

# ---- The operator user takes checkpoints (p4lab.env: P4_BACKUP_USER=op-backup) ---------------
"$BACKUP" --as op-backup --output /p4/manual > "$EVIDENCE/br-op-backup.txt" 2>&1 &&
  ok "op-backup (an operator user, no licence) can run p4 admin checkpoint" ||
  { cat "$EVIDENCE/br-op-backup.txt"; fail "op-backup can't take checkpoints"; }

# ---- A backup, to a file ---------------------------------------------------------------------
tgz="$("$BACKUP" --output /p4/manual 2> "$EVIDENCE/br-backup.log" | tail -n1)"
[[ -f "$tgz" ]] || { cat "$EVIDENCE/br-backup.log"; fail "p4-backup.sh --output produced no file"; }
tar -tzf "$tgz" | grep -E 'ckp|p4lab-initialized' > "$EVIDENCE/br-tar-contents.txt"
ls -l /p4/checkpoints > "$EVIDENCE/br-checkpoints-dir.txt"
grep -q 'p4lab-initialized' "$EVIDENCE/br-tar-contents.txt" || fail "the backup doesn't carry the data marker"
ok "p4-backup.sh --output wrote $(basename "$tgz") ($(stat -c %s "$tgz") bytes; checkpoint $(grep -o 'p4lab\.ckp\.[0-9]*' "$EVIDENCE/br-tar-contents.txt" | head -n1))"
at_backup="$(latest)"

# ---- A change after the backup: the restore will lose it (that's the recovery point) ---------
SU --field "Root=$WORK/brws" client -S //game/main -o br-ws | SU client -i > /dev/null
mkdir -p "$WORK/brws"
(cd "$WORK/brws" && P4CLIENT=br-ws SU sync -q //game/main/docs/... && P4CLIENT=br-ws SU edit docs/design.md > /dev/null &&
  echo "after the backup" >> docs/design.md && P4CLIENT=br-ws SU submit -d "A change after the backup" > /dev/null) || fail "post-backup submit"
SU client -d br-ws > /dev/null
[[ "$(latest)" -gt "$at_backup" ]] || fail "the post-backup change wasn't submitted"

# ---- Next session: a new VM means an empty server ----------------------------------------------
systemctl stop p4d
mv /p4/root "/p4/root.previous-session"; rm -f /p4/journals/journal
install -d -o perforce -g perforce -m 750 /p4/root
systemctl start p4d
for _ in $(seq 1 30); do (exec 3<>/dev/tcp/127.0.0.1/"${P4PORT##*:}") 2>/dev/null && break; sleep 1; done
[[ ! -e /p4/root/.p4lab-initialized ]] || fail "the new server already has the marker"

# ---- Restore, exactly as Invoke-Configure.ps1 does it (but from the file) --------------------
"$RESTORE" --from-file "$tgz" --yes --if-new-server > "$EVIDENCE/br-restore.txt" 2>&1 || { cat "$EVIDENCE/br-restore.txt"; fail "p4-restore.sh"; }
[[ "$(latest)" == "$at_backup" ]] && ok "restore brought back history up to change $at_backup; the later change is gone, as designed" ||
  fail "after restore the latest change is $(latest), expected $at_backup"
[[ -e /p4/root/.p4lab-initialized ]] && ok "the restored server carries the lab-data marker" || fail "no marker after restore"
grep -q 'Restore of' "$EVIDENCE/br-restore.txt" && ok "p4 verify passed after the restore" || fail "verify step"
P4PORT="ssl:localhost:${P4PORT##*:}" P4USER=dev1 P4TICKETS="$WORK/br-dev1.t" P4TRUST=/p4/.p4trust p4 login < "$SECRETS_DIR/p4-dev1-password" > "$EVIDENCE/br-dev1-login.txt" 2>&1 &&
  ok "dev1 logs in to the restored server with the same Key Vault password" || { cat "$EVIDENCE/br-dev1-login.txt"; fail "dev1 login after restore"; }

# ---- And everything after it is a no-op ---------------------------------------------------------
"$RESTORE" latest --from-file "$tgz" --yes --if-new-server > "$EVIDENCE/br-restore-again.txt" 2>&1
grep -q 'already holds lab data' "$EVIDENCE/br-restore-again.txt" && ok "--if-new-server leaves a server with data alone" || { cat "$EVIDENCE/br-restore-again.txt"; fail "second restore wasn't a no-op"; }
/opt/p4lab/config/p4/seed-p4.sh > "$EVIDENCE/br-seed-p4.txt" 2>&1 || { tail "$EVIDENCE/br-seed-p4.txt"; fail "seed-p4.sh after restore"; }
/opt/p4lab/config/p4/seed-game.sh "$REPO/game" > "$EVIDENCE/br-seed-game.txt" 2>&1 || { tail "$EVIDENCE/br-seed-game.txt"; fail "seed-game.sh after restore"; }
grep -q 'nothing to import' "$EVIDENCE/br-seed-game.txt" && [[ "$(latest)" == "$at_backup" ]] &&
  ok "seed-p4.sh and seed-game.sh after a restore change nothing (no second import)" || fail "seeding after restore changed history"
log "Evidence in $EVIDENCE"
