#!/usr/bin/env bash
# The phase 6-8 Perforce exercises, run as plain p4 commands against the local test server, so
# the lessons quote real output. Sourced by run-local-pipeline.sh --p4-exercises (which has
# started p4d and run seed-p4.sh and seed-game.sh). Each step's output is saved in $EVIDENCE.
#
# Uses from the caller: P4PORT (ssl:1666), SECRETS_DIR, WORK, ok, fail, log.

EVIDENCE=/tmp/p4lab-e2e-evidence; rm -rf "$EVIDENCE"; mkdir -p "$EVIDENCE"
PORT="ssl:localhost:${P4PORT##*:}"
FP="$(runuser -u perforce -- env P4SSLDIR=/p4/ssl p4d -Gf | sed -n 's/^Fingerprint: //p')"

# Run p4 as a user, with that user's own ticket and trust files, like a separate workstation.
as() {
  local user="$1"; shift
  P4PORT="$PORT" P4USER="$user" P4TICKETS="$WORK/$user.tickets" P4TRUST="$WORK/$user.trust" p4 "$@"
}
# Same, inside one of that user's workspaces (cwd = its root).
in_ws() {
  local user="$1" ws="$2"; shift 2
  (cd "$WORK/ws/$ws" && P4CLIENT="$ws" as "$user" "$@")
}
save() { tee "$EVIDENCE/$1" >/dev/null; }   # keep a step's output

# ---- Connect like Enter-LabP4.ps1: trust the fingerprint read from the server, then log in ----
for u in p4admin dev1 artist1; do
  as "$u" trust -i "$FP" -f > "$EVIDENCE/trust-$u.txt" 2>&1 || { cat "$EVIDENCE/trust-$u.txt"; fail "p4 trust -i for $u"; }
  secret=p4-admin-password; [[ $u != p4admin ]] && secret="p4-$u-password"
  as "$u" login < "$SECRETS_DIR/$secret" > "$EVIDENCE/login-$u.txt" 2>&1 || { cat "$EVIDENCE/login-$u.txt"; fail "login $u"; }
done
ok "p4 trust -i <fingerprint> -f, then p4 login from stdin, works for p4admin, dev1 and artist1"
as dev1 info > "$EVIDENCE/p6-info.txt" 2>&1
as p4admin configure show > "$EVIDENCE/p6-configure-show.txt" 2>&1
as p4admin depots > "$EVIDENCE/p7-depots.txt" 2>&1
as p4admin streams > "$EVIDENCE/p7-streams.txt" 2>&1
as p4admin protects -u svc-jenkins //game/... > "$EVIDENCE/p7-protects-svc-jenkins.txt" 2>&1
as p4admin protects -u artist1 //game/main/src/... > "$EVIDENCE/p7-protects-artist1-src.txt" 2>&1 || true
as p4admin typemap -o > "$EVIDENCE/p7-typemap.txt" 2>&1
as p4admin groups > "$EVIDENCE/p7-groups.txt" 2>&1
as p4admin users -a > "$EVIDENCE/p7-users.txt" 2>&1
as p4admin license -u > "$EVIDENCE/p7-license.txt" 2>&1 || true
ok "admin views saved (info, configure show, depots, streams, protects, typemap, groups, users, license)"
as p4admin fstat -T headType //game/main/config/game.json //game/main/src/lantern/game.py > "$EVIDENCE/p7-filetypes.txt" 2>&1
grep -q 'text+x' "$EVIDENCE/p7-filetypes.txt" && { cat "$EVIDENCE/p7-filetypes.txt"; fail "imported text files are executable (text+x)"; }
ok "imported code and config are plain text, not text+x"

# ---- Workspaces: the --field form the lessons use, so no editor opens ----------------------
mkdir -p "$WORK/ws"
new_ws() {  # user ws stream
  mkdir -p "$WORK/ws/$2"
  as "$1" --field "Root=$WORK/ws/$2" client -S "$3" -o "$2" | as "$1" client -i > "$EVIDENCE/client-$2.txt" 2>&1 ||
    { cat "$EVIDENCE/client-$2.txt"; fail "create workspace $2"; }
}
new_ws dev1 ws-dev1 //game/main
new_ws artist1 ws-artist1 //game/main
in_ws dev1 ws-dev1 sync -q
in_ws artist1 ws-artist1 sync -q
ok "workspaces created with p4 --field Root=... client -S <stream> -o | p4 client -i, and synced"

# ---- p7: the submit trigger rejects junk ------------------------------------------------------
echo junk > "$WORK/ws/ws-dev1/build.log"
in_ws dev1 ws-dev1 add build.log > /dev/null
in_ws dev1 ws-dev1 submit -d "Add the build log" > "$EVIDENCE/p7-trigger-reject.txt" 2>&1 && fail "the trigger accepted build.log"
grep -q "litter" "$EVIDENCE/p7-trigger-reject.txt" && ok "p7: check-submit rejects build.log" || { cat "$EVIDENCE/p7-trigger-reject.txt"; fail "p7 trigger output"; }
in_ws dev1 ws-dev1 revert build.log > /dev/null; rm -f "$WORK/ws/ws-dev1/build.log"
pending="$(in_ws dev1 ws-dev1 changes -s pending -c ws-dev1 | awk '{print $2}')"
for c in $pending; do in_ws dev1 ws-dev1 change -d "$c" > /dev/null 2>&1 || true; done

# ---- p7: artists have no access to src/ (a plain exclusion line) ---------------------------
as artist1 files //game/main/src/lantern/game.py > "$EVIDENCE/p7-artist-files-src.txt" 2>&1 || true
in_ws artist1 ws-artist1 edit //game/main/src/lantern/game.py > "$EVIDENCE/p7-artist-edit-src.txt" 2>&1 || true
[[ ! -e "$WORK/ws/ws-artist1/src" ]] && grep -q "access denied" "$EVIDENCE/p7-artist-files-src.txt" && grep -q "access denied" "$EVIDENCE/p7-artist-edit-src.txt" &&
  ok "p7: artist1 can't see, sync or open anything under src/" ||
  { cat "$EVIDENCE/p7-artist-files-src.txt" "$EVIDENCE/p7-artist-edit-src.txt"; ls "$WORK/ws/ws-artist1"; fail "artist1 has access to src/"; }

# ---- e01: exclusive lock on a binary --------------------------------------------------------
in_ws artist1 ws-artist1 edit assets/levels/tower.level > "$EVIDENCE/e01-artist-edit.txt" 2>&1
in_ws dev1 ws-dev1 edit assets/levels/tower.level > "$EVIDENCE/e01-dev-edit.txt" 2>&1 || true
grep -qi "exclusive" "$EVIDENCE/e01-dev-edit.txt" && ok "e01: dev1 can't open tower.level while artist1 has it (exclusive)" ||
  { cat "$EVIDENCE/e01-dev-edit.txt"; fail "e01 exclusive lock"; }
as dev1 opened -a //game/main/assets/... > "$EVIDENCE/e01-opened-a.txt" 2>&1
in_ws artist1 ws-artist1 submit -d "Rebake tower lighting" > "$EVIDENCE/e01-artist-submit.txt" 2>&1 || { cat "$EVIDENCE/e01-artist-submit.txt"; fail "e01 artist submit"; }
in_ws dev1 ws-dev1 sync -q
in_ws dev1 ws-dev1 edit assets/levels/tower.level > "$EVIDENCE/e01-dev-edit-after.txt" 2>&1 || { cat "$EVIDENCE/e01-dev-edit-after.txt"; fail "e01 dev edit after submit"; }
in_ws dev1 ws-dev1 revert assets/levels/tower.level > /dev/null
in_ws dev1 ws-dev1 filelog -m2 //game/main/assets/levels/tower.level > "$EVIDENCE/e01-filelog.txt" 2>&1
ok "e01: after artist1 submits, dev1 syncs and can open it"

# ---- e02: shelve and unshelve ------------------------------------------------------------------
in_ws dev1 ws-dev1 edit docs/design.md > /dev/null
printf '\nA note for review.\n' >> "$WORK/ws/ws-dev1/docs/design.md"
in_ws dev1 ws-dev1 --field "Description=Design note, for review" change -o | in_ws dev1 ws-dev1 change -i > "$EVIDENCE/e02-change.txt" 2>&1
shelf="$(sed -n 's/^Change \([0-9]*\) created.*/\1/p' "$EVIDENCE/e02-change.txt")"
[[ -n "$shelf" ]] || { cat "$EVIDENCE/e02-change.txt"; fail "e02 change -i"; }
in_ws dev1 ws-dev1 shelve -c "$shelf" > "$EVIDENCE/e02-shelve.txt" 2>&1 || { cat "$EVIDENCE/e02-shelve.txt"; fail "e02 shelve"; }
in_ws dev1 ws-dev1 revert -c "$shelf" //... > /dev/null
as artist1 describe -S -du "$shelf" > "$EVIDENCE/e02-describe-S.txt" 2>&1
in_ws artist1 ws-artist1 unshelve -s "$shelf" > "$EVIDENCE/e02-unshelve.txt" 2>&1 || { cat "$EVIDENCE/e02-unshelve.txt"; fail "e02 unshelve"; }
grep -q 'A note for review' "$WORK/ws/ws-artist1/docs/design.md" && ok "e02: dev1 shelves change $shelf; artist1 unshelves it into their workspace" || fail "e02 content"
in_ws artist1 ws-artist1 revert //... > /dev/null
in_ws dev1 ws-dev1 shelve -d -c "$shelf" > "$EVIDENCE/e02-shelve-delete.txt" 2>&1 && in_ws dev1 ws-dev1 change -d "$shelf" > /dev/null 2>&1
ok "e02: shelf deleted, pending change removed"

# ---- e03: populate dev, change it, copy up to main -----------------------------------------
as p4admin populate -S //game/dev -r -d "Populate //game/dev from //game/main" > "$EVIDENCE/e03-populate.txt" 2>&1 ||
  { cat "$EVIDENCE/e03-populate.txt"; fail "e03 populate"; }
new_ws dev1 ws-dev1-dev //game/dev
in_ws dev1 ws-dev1-dev sync -q
in_ws dev1 ws-dev1-dev edit config/game.json > /dev/null
sed -i 's/"max_steps": 400/"max_steps": 350/' "$WORK/ws/ws-dev1-dev/config/game.json"
in_ws dev1 ws-dev1-dev submit -d "Tighter step budget" > "$EVIDENCE/e03-dev-submit.txt" 2>&1 || { cat "$EVIDENCE/e03-dev-submit.txt"; fail "e03 dev submit"; }
in_ws dev1 ws-dev1 copy -S //game/dev > "$EVIDENCE/e03-copy-up.txt" 2>&1 || { cat "$EVIDENCE/e03-copy-up.txt"; fail "e03 copy up"; }
in_ws dev1 ws-dev1 submit -d "Copy up from //game/dev: tighter step budget" > "$EVIDENCE/e03-copy-submit.txt" 2>&1 || { cat "$EVIDENCE/e03-copy-submit.txt"; fail "e03 copy submit"; }
grep -q '"max_steps": 350' <(as dev1 print -q //game/main/config/game.json) && ok "e03: populate dev, submit there, copy up to main with p4 copy -S //game/dev" || fail "e03 content"
as dev1 filelog -m3 //game/main/config/game.json > "$EVIDENCE/e03-filelog.txt" 2>&1

# ---- e04: a conflict, merged down and resolved -------------------------------------------------
in_ws dev1 ws-dev1 sync -q
in_ws dev1 ws-dev1 edit config/game.json > /dev/null
sed -i 's/"max_steps": 350/"max_steps": 300/' "$WORK/ws/ws-dev1/config/game.json"
in_ws dev1 ws-dev1 submit -d "Hotfix on main: max_steps 300" > /dev/null 2>&1 || fail "e04 main submit"
in_ws dev1 ws-dev1-dev sync -q
in_ws dev1 ws-dev1-dev edit config/game.json > /dev/null
sed -i 's/"max_steps": 350/"max_steps": 500/' "$WORK/ws/ws-dev1-dev/config/game.json"
in_ws dev1 ws-dev1-dev submit -d "Dev: max_steps 500" > /dev/null 2>&1 || fail "e04 dev submit"
in_ws dev1 ws-dev1-dev merge -S //game/dev -r > "$EVIDENCE/e04-merge-down.txt" 2>&1 || { cat "$EVIDENCE/e04-merge-down.txt"; fail "e04 merge"; }
in_ws dev1 ws-dev1-dev resolve -am > "$EVIDENCE/e04-resolve-am.txt" 2>&1 || true
grep -qi "conflict\|skipped" "$EVIDENCE/e04-resolve-am.txt" && ok "e04: merging main down into dev conflicts; resolve -am skips it" || { cat "$EVIDENCE/e04-resolve-am.txt"; fail "e04 conflict expected"; }
in_ws dev1 ws-dev1-dev resolve -n > "$EVIDENCE/e04-resolve-n.txt" 2>&1 || true
in_ws dev1 ws-dev1-dev resolve -af > "$EVIDENCE/e04-resolve-af.txt" 2>&1 || true
grep -n '>>>>\|<<<<\|====' "$WORK/ws/ws-dev1-dev/config/game.json" > "$EVIDENCE/e04-markers.txt" || true
# Repair by hand: keep main's 300 (a learner edits the file); write a clean file.
python3 - "$WORK/ws/ws-dev1-dev/config/game.json" <<'PY'
import re, sys
p = sys.argv[1]; t = open(p).read()
t = re.sub(r'>>>> ORIGINAL.*?==== THEIRS[^\n]*\n(.*?)==== YOURS.*?<<<<\n', r'\1', t, flags=re.S)
open(p, 'w').write(t)
PY
grep -q '"max_steps": 300' "$WORK/ws/ws-dev1-dev/config/game.json" && python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$WORK/ws/ws-dev1-dev/config/game.json" ||
  { cat "$WORK/ws/ws-dev1-dev/config/game.json"; fail "e04 hand-edited file"; }
in_ws dev1 ws-dev1-dev submit -d "Merge down from //game/main: keep main's max_steps 300" > "$EVIDENCE/e04-submit.txt" 2>&1 || { cat "$EVIDENCE/e04-submit.txt"; fail "e04 submit"; }
ok "e04: resolved by editing the conflict markers (resolve -af), then submitted"

# ---- e05: a release stream and a label ---------------------------------------------------------
as p4admin --field "Parent=//game/main" --field "Type=release" --field "Name=rel-1.0" stream -o //game/rel-1.0 |
  as p4admin stream -i > "$EVIDENCE/e05-stream.txt" 2>&1 || { cat "$EVIDENCE/e05-stream.txt"; fail "e05 stream"; }
as p4admin populate -S //game/rel-1.0 -r -d "Branch rel-1.0 from //game/main" > "$EVIDENCE/e05-populate.txt" 2>&1 || { cat "$EVIDENCE/e05-populate.txt"; fail "e05 populate"; }
relcl="$(as p4admin changes -m1 //game/rel-1.0/... | awk '{print $2}')"
as p4admin tag -l rel-1.0-rc1 "//game/rel-1.0/...@$relcl" > "$EVIDENCE/e05-tag.txt" 2>&1 || { cat "$EVIDENCE/e05-tag.txt"; fail "e05 tag"; }
as p4admin label -o rel-1.0-rc1 | sed 's/^Options:.*/Options:\tlocked noautoreload/' | as p4admin label -i > "$EVIDENCE/e05-lock.txt" 2>&1 || { cat "$EVIDENCE/e05-lock.txt"; fail "e05 lock label"; }
as p4admin files @rel-1.0-rc1 | wc -l > "$EVIDENCE/e05-files-count.txt"
as p4admin labels > "$EVIDENCE/e05-labels.txt" 2>&1
[[ "$(cat "$EVIDENCE/e05-files-count.txt")" -gt 10 ]] && ok "e05: release stream //game/rel-1.0, label rel-1.0-rc1 ($(cat "$EVIDENCE/e05-files-count.txt") files), locked" || fail "e05 label empty"

as p4admin clients > "$EVIDENCE/workspaces-after.txt"
log "Evidence in $EVIDENCE"
