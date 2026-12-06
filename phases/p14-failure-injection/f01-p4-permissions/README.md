# f01 · P4 permissions: Jenkins can't sync

[← Phase 14 exercises](../README.md)

**Scenario.** Someone tidied the P4 protections table by hand last night. This morning every build fails in its first stage, and Jenkins blames the password.

**You practice:** reading the protections table, using the P4 server log, and not trusting the first error message.

## Break it

```powershell
./phases/p14-failure-injection/f01-p4-permissions/inject.ps1
```

It removes the `build` group's lines from the protections table, then starts a build.

## What you'll see

The build fails in the **Sync** stage. Its console ends with:

```text
hudson.AbortException: P4: Invalid credentials. Giving up...
Caused: java.io.IOException
Finished: FAILURE
```

🔮 **Predict** before you go further: the password in Key Vault hasn't changed. What else could make P4 refuse a login?

## Where to look, in order

1. **The Jenkins console** (above): which stage failed, and what the plugin says.
2. **Log in as the account yourself.** Pipe the password from Key Vault straight into `p4 login`, so it's never shown: `az keyvault secret show --vault-name <<YOU SUPPLY: your vault name>> --name p4-svc-jenkins-password --query value -o tsv | p4 -u svc-jenkins login`. You'll get `Perforce password (P4PASSWD) invalid or unset.` even though the password is right.
3. **The server's view, as a super user**: what may `svc-jenkins` do?
4. **The P4 server log** (`/p4/logs/log` on the P4 VM): what did the server record for `svc-jenkins`?

## Evidence to collect

```text
p4 -u p4admin protects -u svc-jenkins //game/...      (who may do what)
p4 -u p4admin protect -o                              (the whole table)
p4 -u p4admin groups svc-jenkins                      (which groups it's in)
ssh <P4 VM> sudo grep svc-jenkins /p4/logs/log | tail
```

Compare `p4 protect -o` with the file the lab applies, [`config/p4/specs/protect.txt`](../../../config/p4/specs/protect.txt).

## Root cause

<details>
<summary>Open once you have a theory</summary>

The table no longer has a line for the `build` group, so `svc-jenkins` has **no access at all**. A user without any protections line can't log in. P4 deliberately gives the same "password invalid or unset" message for a wrong password and for no access, so an attacker can't tell which. The Jenkins plugin turns that into "Invalid credentials".

`p4 protects -u svc-jenkins //game/...` (as a super user) prints nothing: that's the proof.

</details>

## Repair

```powershell
./phases/p14-failure-injection/f01-p4-permissions/repair.ps1
```

It applies `config/p4/specs/protect.txt` again (`p4 protect -i < protect.txt`) and starts a build. The repository, not the live table, is the source of truth: any hand edit is lost at the next `seed-p4.sh` anyway.

## Verify

- The new build succeeds.
- `p4 -u p4admin protects -u svc-jenkins //game/...` shows `read group build * //game/...`.

## Explain

- Protections are evaluated top to bottom; the **last matching line wins**, and a user matched by no line has no access. That's why the table ends with the super user's line: a later line can't lock `p4admin` out.
- "Invalid credentials" was a *symptom*. The server log and a super user's `p4 protects` showed the *cause*. In production, start from the server side when an account that used to work suddenly can't log in.

## Prevent

- Change protections only by editing `protect.txt` and re-running `seed-p4.sh`, in a reviewed changelist or pull request.
- Phase 12's monitoring can alert on repeated failed logins by `svc-jenkins`.
