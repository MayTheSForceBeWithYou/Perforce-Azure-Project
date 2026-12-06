# Phase 6 answers

1. **A complete P4 backup.** A checkpoint (the database at one moment), the journal since that checkpoint (to replay later changes), and the depot **archive files** (the file contents). The checkpoint without the archives restores metadata pointing at missing files; `p4 verify` would show them all as missing.

2. **Holding `p4-server`.** So the server's version changes only when you decide to: an `apt upgrade` run for security patches would otherwise upgrade P4 too. A P4 Server upgrade needs a checkpoint first, may upgrade the database format, and can't be downgraded.

3. **Unicode mode turned on by mistake.** It can't be switched off. The way back is to rebuild: restore from a checkpoint taken before the switch, or create a new server and migrate the content. That's why the lab decides before any data exists, and why the install script never turns it on.

4. **Encrypted, but is it your server?** No. Encryption protects the connection from eavesdroppers, but an attacker in the middle could present their own certificate and decrypt everything. The **trusted fingerprint** proves the server's identity. That's why `Enter-LabP4.ps1` gets the fingerprint over SSH (authenticated by the VM's host key) instead of accepting whatever port 1666 presents.

5. **The temporary password.** In P4 2026.2 a password a super user sets is **expired**: the user's next `p4 login` fails with "Your password has expired, please change your password". Setting a random temporary password and then having the user change it to the Key Vault value leaves a valid, unexpired password, with every value passed on standard input. The end-to-end test found this behaviour.
