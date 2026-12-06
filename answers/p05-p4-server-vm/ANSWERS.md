# Phase 5 answers

1. **After deallocating every VM.** Compute stops. The OS disks, the data disk and the public IPs keep billing (disks per provisioned GiB, Standard static IPs by the hour whether attached or not). Key Vault charges per operation, so an idle vault costs nothing. That's why a session ends with `Remove-Lab.ps1`, which deletes them, rather than a deallocate.

2. **A separate data disk.** It keeps P4's data independent of the OS: an OS disk can be reimaged or the VM resized or replaced without touching `/p4`; snapshots and restores (phase 13) work on the data alone; and the layout matches production practice (database, journal and archives on dedicated storage). In this lab the data survives sessions through backups to Blob storage, not through the disk.

3. **Can the P4 identity read the Jenkins admin password?** Yes: Key Vault Secrets User at vault scope reads every secret in the vault. It shouldn't need to. Least privilege would use role assignments on individual secrets (a secret is a valid scope for Key Vault RBAC) or separate vaults per role. The lab accepts one vault with vault-scoped roles for simplicity; phase 15 revisits it.

4. **After rotating `p4-svc-jenkins-password`.** The P4 server still has the old password set for `svc-jenkins`, and Jenkins still holds the old value it read at startup, until you apply the new one: `config/p4/admin/rotate-p4-password.sh svc-jenkins` on the P4 VM, then restart Jenkins so `fetch-secrets.sh` reads the new version. Until then nothing breaks, because both sides still agree on the old value.

5. **Replacing a VM without losing its roles.** Use a **user-assigned** managed identity: create it as its own resource (in Terraform), assign the roles to it, and attach it to the VM. A replacement VM attaches the same identity and inherits its roles immediately, without waiting for new role assignments to propagate.
