# Phase 14 answers

1. **Test with a read-only command first.** A repair changes the system, and a change made on a wrong theory adds a second fault on top of the first: now two things are broken, and the evidence of the first is gone or confused. A read-only test (`p4 protects -u svc-jenkins`, `az role assignment list`, `az network watcher test-ip-flow`) costs nothing, can be repeated, and either confirms the theory or sends you back to the evidence with nothing disturbed.

2. **Re-apply Terraform rather than fixing in the portal.** The portal fix restores access today, but the code and the deployment now disagree about *how* they agree: the portal assignment has a different ID, may have a different scope or role if you misclick, and nothing records that it was made. Re-applying makes the deployment match the reviewed code exactly, shows in the plan precisely what had drifted, and leaves the next `terraform apply` with nothing to "fix". It also tests that the code can still rebuild the lab, which phase 17 depends on.

3. **Code or platform?** The stage that failed and the changelist it built. If Sync, the agent connection, the upload or the credentials failed, it's the platform: nothing in the code ran yet, or the code finished and the publishing failed. If compile or test failed, compare: build the previous good changelist again. If the previous changelist still builds, the new change broke it (the code, f03, f04). If it fails the same way too, something under the code changed (the platform). `build-info.json` and `p4 describe <change>` tell you what changed between the two.

4. **"The build is broken."** Which job and build number (or a link to it); the first error message, copied, not paraphrased; and what changed just before: a submit, a deployment, a rotation, a role change. With those three you can usually name the layer before you open a single log.

5. **A check that would have caught it** (any one, with reasoning, is right). Examples:
   - f01: a scheduled check that logs in as `svc-jenkins` and runs `p4 -u svc-jenkins files -m1 //game/main/...`, alerting if it fails; or a test in the repository that `protect.txt` still grants the `build` group read on `//game/...`.
   - f05: a scheduled `terraform plan -detailed-exitcode` on core, alerting on exit code 2 (drift), so a deleted role assignment is noticed within hours, not at the next upload.
   - f06: `Test-Exposure.ps1` and a P4 port check from your address after every `Update-AccessIp.ps1`; or an alert on NSG write operations in the activity log.
   - f07: a health check that each VM can read one of its secrets (phase 15's probes are exactly that), run daily, so the role's removal is noticed before Jenkins next restarts.
   - f08: an alert on `DeleteBlob` operations in `StorageBlobLogs` from any identity other than the cleanup policy.
