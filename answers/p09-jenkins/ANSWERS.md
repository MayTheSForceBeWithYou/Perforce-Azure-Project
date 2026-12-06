# Phase 9 answers

1. **A change in the UI.** It's lost at the next Jenkins start, when JCasC runs Job DSL again and the job is recreated from `config/jenkins/jobs/lantern-keeper.groovy`. Make the change in that file, commit it, and apply it with `./scripts/Invoke-Configure.ps1 -Role jenkins`. A session teardown would lose a UI change anyway, because the controller VM is rebuilt from the repository.

2. **No builds on the controller.** A build runs code from the repository, and anyone who can submit to `//game/main` can change that code, including the Jenkinsfile. On the controller, that code would run as the account that owns Jenkins' home: it could read the credentials store, the secrets in `/run/jenkins-secrets` and the configuration. On an agent, it can reach only what the agent has.

3. **A shell as `jenkins` on the agent.** On the agent: the files of the workspace it builds in, and whatever the agent VM's managed identity can reach (write to the `artifacts` and `build-metadata` containers). No Key Vault secret: the agent's identity has no Key Vault role, and the SSH private key stays on the controller. On the controller, the same account could read `/run/jenkins-secrets`: the Jenkins admin password, the `svc-jenkins` P4 password and the agent SSH key, plus the controller identity's access to Key Vault.

4. **`from=` as well as the NSG.** Defence in depth. The NSG is one rule in another stack: a mistake in it (phase 14 [f06](../../phases/p14-failure-injection/f06-network-access/README.md) changes a rule) would expose SSH. The `from=` option makes the key itself refuse to work from anywhere but the VNet, whatever the network allows. It also limits what a stolen copy of the private key can do.

5. **Rotating `p4-svc-jenkins-password`.** Two more steps, which `Rotate-LabSecrets.ps1` prints: set the new password on the P4 server (`rotate-p4-password.sh svc-jenkins` on the P4 VM), then restart Jenkins so `fetch-secrets.sh` reads the new value into the credential. Until both happen, the credential's password and the server's differ, and syncs fail with "P4: Invalid credentials".
