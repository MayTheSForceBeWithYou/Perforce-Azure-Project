# Verified facts

Every version, limit, price and service behavior this tutorial relies on, with the source it came from and the date it was checked. Lessons link here instead of repeating these numbers.

**Last verified:** 2026-12-06. Things change: re-check any fact older than a month before you rely on it, and re-run [`scripts/Update-PricingSnapshot.ps1`](../scripts/Update-PricingSnapshot.ps1) before trusting the prices.

Legend: ✅ confirmed from an official source · ⚠️ confirmed, but with a caveat that changes the design · ❓ not confirmed yet (and where it gets confirmed)

---

## Tooling versions

| Item | Value | Source | Status |
|---|---|---|---|
| Terraform CLI | **1.17.3** is current. Pin `required_version = "~> 1.17"`. | [checkpoint-api.hashicorp.com/v1/check/terraform](https://checkpoint-api.hashicorp.com/v1/check/terraform) | ✅ |
| azurerm provider | **5.16.0** (published 2026-12-03). Pin `version = "~> 5.16"`. | [registry.terraform.io/providers/hashicorp/azurerm](https://registry.terraform.io/providers/hashicorp/azurerm/latest) | ⚠️ 5.x, not 4.x. See [azurerm 5.x notes](#azurerm-5x-changes-that-affect-this-lab). |
| random provider | 3.9.1 | [registry.terraform.io/providers/hashicorp/random](https://registry.terraform.io/providers/hashicorp/random/latest) | ✅ |
| azapi provider | 2.14.0 (used only if azurerm lacks a resource) | [registry.terraform.io/providers/azure/azapi](https://registry.terraform.io/providers/azure/azapi/latest) | ✅ |
| tflint | v0.66.0, with tflint-ruleset-azurerm v0.33.0 | [GitHub releases: tflint](https://github.com/terraform-linters/tflint/releases), [tflint-ruleset-azurerm](https://github.com/terraform-linters/tflint-ruleset-azurerm/releases) | ✅ |
| Azure CLI | 2.91.0 or later (the version on the author's workstation) | `az version` | ✅ |

### azurerm 5.x changes that affect this lab

Source: [5.0 upgrade guide at tag v5.16.0](https://github.com/hashicorp/terraform-provider-azurerm/blob/v5.16.0/website/docs/guides/5.0-upgrade-guide.html.markdown) and the resource docs at the same tag.

- **Resource provider registration:** `resource_provider_registrations` now defaults to `none`. The provider block lists only what the lab needs in `resource_providers_to_register`.
- **`features {}`:** `enhanced_validation` moved inside it. The lab sets `key_vault.recover_soft_deleted_key_vaults = true` (persist: a rebuild within 7 days of a full teardown recovers the vault instead of failing on its name), `log_analytics_workspace.permanently_delete_on_destroy = true` and `resource_group.prevent_deletion_if_contains_resources = true` explicitly ([features-block guide](https://github.com/hashicorp/terraform-provider-azurerm/blob/main/website/docs/guides/features-block.html.markdown)).
- **`azurerm_subnet`:** `default_outbound_access_enabled` still **defaults to `true`**, so the lab must set it to `false` explicitly. `service_endpoints` became a `service_endpoint` block.
- **`azurerm_key_vault`:** `rbac_authorization_enabled` is now required (it replaces `enable_rbac_authorization`).
- **`azurerm_storage_container`:** takes `storage_account_id`, not `storage_account_name`.
- **`azurerm_storage_account`:** `allow_nested_items_to_be_public` now defaults to `false`, and TLS 1.0/1.1 aren't accepted.
- **`azurerm_monitor_diagnostic_setting`:** `metric` blocks became `enabled_metric`, and `retention_policy` is gone.
- **Private DNS:** record resources and `azurerm_private_dns_zone_virtual_network_link` take `private_dns_zone_id` instead of zone name plus resource group.
- These resources exist in 5.16.0 with the names the spec uses: `azurerm_consumption_budget_resource_group` (takes `resource_group_id`), `azurerm_dev_test_global_vm_shutdown_schedule`, `azurerm_monitor_data_collection_rule(_association)`, `azurerm_linux_virtual_machine`, `azurerm_windows_virtual_machine`, `azurerm_management_lock`, `azurerm_resource_group_policy_assignment`, `azurerm_storage_management_policy`, `azurerm_role_assignment`.
- The `main` branch already has a 6.0 upgrade guide. Don't follow `main` docs: use the docs for the pinned tag.

### Terraform remote state

| Fact | Source | Status |
|---|---|---|
| The `azurerm` backend authenticates to the state blob with Entra ID when `use_azuread_auth = true` (or `ARM_USE_AZUREAD`). It also needs `storage_account_name`, `container_name` and `key`. | [Terraform azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm) | ✅ |
| The backend supports state locking "with Azure Blob Storage native capabilities". | same | ✅ The page doesn't name the mechanism. The tutorial says "blob lease" only after checking a lease on the live state blob in phase 1. |

---

## P4 Server (formerly Helix Core)

| Fact | Value | Source | Status |
|---|---|---|---|
| Free tier | Free for **up to 5 users and 20 workspaces**, with no end date, no feature limits and no storage limit. | [perforce.com free version](https://www.perforce.com/products/helix-core/free-version-control), [pricing](https://www.perforce.com/resources/vcs/helix-core-pricing) | ✅ |
| Over the limit | The server keeps working but is "limited to no more than 1,000 files across the entire system". | [pricing FAQ](https://www.perforce.com/resources/vcs/helix-core-pricing) | ⚠️ Going over 20 workspaces would break a lab with generated binary assets. The workspace budget in SPEC C9 stays. |
| Unlicensed server limits in 2026.2 | Free users changed to 5; clients (workspaces) stay at 20. | [r26.2 release notes](https://ftp.perforce.com/perforce/r26.2/doc/user/relnotes.txt) | ✅ |
| Do `service`/`operator` users use a license? | **No.** An operator user ("intended for human or automated system administrators") needs no license but is limited to a restricted command set. A service user needs no license but is limited to server-to-server traffic (remote depots, replicas). Standard users use a license. | [Release and license tips (2024.2 admin guide)](https://help.perforce.com/helix-core/server-apps/p4sag/2024.2/Content/P4SAG/install.tips.release.html), supplied by the learner | ⚠️ Source is the 2024.2 guide, not 2026.2. `svc-jenkins` must sync files, so it stays a **standard** user. The checkpoint/backup automation can run as an **operator** user that uses no license, once its command list is confirmed. Cross-check with `p4 license -u` in phase 7. |
| Current release | **P4 Server 2026.2** (build 2026.2/3151160, 2026-11-18). "Helix Core is now P4." Downgrading a 2026.2 server isn't possible. | [r26.2 release notes](https://ftp.perforce.com/perforce/r26.2/doc/user/relnotes.txt) | ✅ |
| Ubuntu support | Ubuntu 26.04, 24.04, 22.04 and 20.04 are listed. The lab uses **24.04 (noble)**. | [Install with Linux packages](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/install.linux.packages.html) | ✅ |
| apt repository | `https://package.perforce.com/apt/ubuntu noble release`. The noble index (2026-12-03) has `p4-server` 2025.1–**2026.2-3151160~noble**, `p4-cli`, `p4-server-control` (p4dctl). The old `helix-p4d` packages remain at 2024.x. | [package.perforce.com noble Release and Packages index](https://package.perforce.com/apt/ubuntu/dists/noble/Release) | ✅ Pin `p4-server=2026.2-3151160~noble`. |
| Package signing key | `https://package.perforce.com/perforce.pubkey`, fingerprint `E581 31C0 AEA7 B082 C6DC 4C93 7123 CB76 0FF1 8869`, signing subkey **valid until 2029-06-11** (renewed 2026-06-08). | `gpg --show-keys` on the downloaded key | ✅ The install page still mentions the old June 2026 expiry. The key itself has been renewed. |
| Configure script | `/opt/perforce/sbin/configure-p4d.sh` (from `p4-server`). Its prompts cover service name, P4ROOT, Unicode (off by default), case sensitivity (on by default), P4PORT and the super user. Run `-h` for flags. | [Configure after install](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/install.linux.packages.configure.html), package Contents index | ⚠️ Flag names aren't documented on the page, so the lab **doesn't use it**: `config/p4/install-p4d.sh` runs p4d from its own systemd unit with documented settings only. |
| Unicode mode | Turning it on is one-way. Perforce: "If you only need to manage text files that contain Unicode characters, do not run your server in Unicode mode." Use the `utf8`/`utf16` file types instead. | [Unicode mode](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/superuser.unicode.html) | ⚠️ **Changes SPEC C17:** the lab runs a **non-Unicode** server. |
| Case sensitivity | P4 Server on Linux is case-sensitive by default. Perforce recommends consistent file and directory naming, enforced with a pre-submit trigger. | [Case sensitivity and platforms](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/case-sensitivity-and-platforms.html) | ⚠️ **Changes SPEC C17:** keep the Linux default (case-sensitive) and enforce naming in the `change-submit` trigger, instead of `-C1`. |
| Protections | Until the first `p4 protect`, **every user is a super user**. The first run creates `write user * * //...` plus a super line for the user who ran it. Lines are: access level, `user` or `group`, name, host, path; a leading `-` on the path excludes. | [Set protections](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/protections.set.html) | ✅ `seed-p4.sh` replaces the default table right after creating the users and groups. |
| Triggers | Table fields: name, type, path, command (command in quotes). `change-submit` gets the pending changelist and can reject it; `change-commit` gets the committed number. Variables include `%changelist%`/`%change%`, `%user%`, `%client%`, `%serverport%`. A script stored in the depot is written `%//depot/path%`. Only a super user can edit the table. | [Trigger table fields](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/scripting.trigger.table.fields.html), [Trigger variables](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/scripting.triggers.variables.html) | ✅ The lab keeps its trigger on the server's disk (`/p4/triggers`), installed by `seed-p4.sh`. |
| File type modifiers | `+l` exclusive open; `+S` head revision only, `+Sn` newest n revisions (1–10, 16, 32 … 512); `+F` full uncompressed copies; `+w` always writable; `+x` executable. Typemap lines are `filetype path`. | [Modifiers (cmdref)](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/file.types.synopsis.modifiers.html), [p4 typemap](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/defining-filetype-with-p4-typemap.html) | ✅ |
| Journals and checkpoints | `p4d -r root -J journal` sets the journal; `p4d -jc` checkpoints; `p4d -jr checkpoint` restores; journaling is on by default on Linux. Rotated journals are named from `journalPrefix`. | [Journals](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/backup.concepts.journals.html) | ⚠️ The page doesn't say where `p4 admin checkpoint` writes the checkpoint itself or its exact name, so `p4-backup.sh` looks for the newest `*.ckp.*` in the checkpoint folder and fails clearly if there is none. ❓ Confirm the names on the first backup. |
| Super user sets a password | A super user can run `p4 passwd username`. `p4 passwd` and `p4 login` read passwords from standard input when it isn't a terminal. **A password a super user sets is expired**: the user's next login fails with "Your password has expired, please change your password". | [Manage passwords](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/superuser.basic.manage_passwords.html); Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ⚠️ `set_password` (config/p4/lib.sh) sets a random temporary password as the super user, then the user changes it to the Key Vault value. |
| A new server at security level 4 refuses every command, `p4 user` included, from a user without a password ("Password must be set before access can be granted"), except setting that password. | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ✅ `seed-p4.sh` creates the super user with `p4 passwd` first, then applies its user spec. |
| Stream specs: `StreamDepth: //game/1` works; a stream spec needs `ParentView` (the server's default is `inherit` for mainline and development streams); the `Options` lines in `config/p4/specs` match the server's defaults. | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06); `p4 stream -o -t mainline` | ✅ |
| `p4 configure show <name>` prints `name=value (configure)` for most configurables but `name:value (configure)` for some (`dm.user.noautocreate:2`). Defaults seen: `filesys.P4ROOT.min=250M`, `monitor=1`, `filesys.utf8bom=1`. | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ✅ `seed-p4.sh` reads both forms back. |
| The `utf8` file type writes a **byte-order mark** on sync by default (`filesys.utf8bom=1`), including through the Jenkins p4 plugin. JSON forbids a BOM and Python's `json` module rejects it. | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ⚠️ The game's `config/loc/*.json` is stored as plain `text`: on a non-Unicode server that keeps UTF-8 bytes unchanged. |
| Changelist numbers are assigned at submit, so they skip (the game import became changelists 3 and 4). Never assume a number. | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ✅ |
| `p4 trust -y -f` accepts a server's fingerprint without prompting. `p4d -Gf` prints `Fingerprint: AA:BB:...`. | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ✅ |
| Standalone binaries: `https://ftp.perforce.com/perforce/r26.2/bin.linux26x86_64/` has `p4`, `p4d`, `SHA256SUMS` and `.asc` signatures made with the same key as the apt repository (fingerprint above). | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ✅ The end-to-end test checks both the SHA-256 and the signature. |
| A user with no protections line can't log in, and P4 doesn't say why: `p4 login` prints "Perforce password (P4PASSWD) invalid or unset." exactly as for a wrong password, and the Jenkins p4 plugin reports "P4: Invalid credentials. Giving up...". A super user's `p4 protects -u <user>` (empty) shows the cause. | Observed in `tests/integration/run-local-pipeline.sh` phase 14 checks (P4 Server 2026.2, 2026-12-06) | ✅ Used in exercise f01. |
| `@N` is "as of changelist N": syncing a stream `@N` for a number that isn't a change in that stream (a future number, another stream's change) succeeds and gets the latest change at or before N. The p4 plugin then reports that change as `P4_CHANGELIST`. | Observed in `tests/integration/run-local-pipeline.sh` phase 14 checks (P4 Server 2026.2, 2026-12-06) | ⚠️ The Jenkinsfile fails when the synced change differs from the requested one (exercise f02). |
| `p4 undo //path/...@=N` opens the files with their content from before change N; submitting it creates a new change. Works for a dev1 change on 2026.2. | Observed in `tests/integration/run-local-pipeline.sh` phase 14 checks (P4 Server 2026.2, 2026-12-06) | ✅ The repair in exercises f03 and f04. |
| p4d reads `P4LOG` from its environment (`p4 configure show` lists `P4LOG=/p4/logs/log` with no source flag), alongside `-r`, `-J` and `-p` from the command line. | Observed in `tests/integration/run-local-pipeline.sh --p4-exercises` (P4 Server 2026.2, 2026-12-06) | ✅ |
| Protections: a plain exclusion line (`write group artists * -//game/.../src/...`) removes **all** access to that path for the group: `p4 files` there says "protected namespace - access denied", nothing syncs, nothing opens. A `=write` exclusion instead removes only the right to submit: artists could still *open* code. | Observed in `tests/integration/run-local-pipeline.sh --p4-exercises` (P4 Server 2026.2, 2026-12-06) | ⚠️ `protect.txt` uses the plain exclusion. |
| `p4 add` records the executable bit as `text+x`. Files copied from a Windows checkout can arrive with it set. | Observed in `tests/integration/run-local-pipeline.sh --p4-exercises` (P4 Server 2026.2, 2026-12-06) | ⚠️ `seed-game.sh` sets file modes (644, 755 for `*.sh`) before adding. |
| `p4 trust -i <fingerprint> -f` installs a given fingerprint; `p4 --field "Name=value" <spec> -o \| p4 <spec> -i` fills spec fields without an editor (clients, changes, streams); `p4 tag -l` creates a label; `p4 populate -S <stream> -r` branches a stream from its parent; `p4 copy -S //game/dev` copies a development stream up; `p4 merge -S //game/dev -r` merges down. Resolve markers are `>>>> ORIGINAL`, `==== THEIRS`, `==== YOURS`, `<<<<`. | Observed in `tests/integration/run-local-pipeline.sh --p4-exercises` (P4 Server 2026.2, 2026-12-06) | ✅ The phase 8 exercises use exactly these. |
| `p4 license -u` on an unlicensed server reports `userSoftLimit 5`, `clientSoftLimit 20`, `fileSoftLimit 1000` and the current counts. | Observed in `tests/integration/run-local-pipeline.sh --p4-exercises` (P4 Server 2026.2, 2026-12-06) | ✅ |
| An **operator** user (`op-backup`, no licence) can run `p4 admin checkpoint`. With `journalPrefix=/p4/checkpoints/p4lab` it writes `p4lab.ckp.N` and `p4lab.ckp.N.md5`, and rotates the journal to `p4lab.jnl.N-1`. `systemctl stop p4d` (SIGTERM) logs "Perforce Server stopped..." and the unit deactivates cleanly. `p4d -jr` rebuilds the database from that checkpoint into an empty P4ROOT, and `p4 verify -q //...` then passes. | Observed in `tests/integration/run-local-pipeline.sh --backup-restore` (P4 Server 2026.2, 2026-12-06): backup, a later submit, an empty server, restore; the later change is gone and the users log in with the same passwords | ✅ `p4-backup.timer` runs as `op-backup`. |
| Still not confirmed | The Ubuntu data-disk path (`/dev/disk/azure/scsi1/lun0`) and whether auto-shutdown deallocates (phase 5 asks you to record both). The `p4d` command reference pages returned 404 on 2026-12-06. | — | ❓ The first real VM. |
| SSL/TLS | `P4SSLDIR` must be owned by the account that runs p4d, mode 0700 (key file 0600). `p4d -Gc` writes `privatekey.txt` and `certificate.txt` there (self-signed, 730 days by default); `p4d -Gf` prints the fingerprint. Clients use `ssl:host:port` and accept the fingerprint with `p4 trust`. TLS is all-or-nothing for a port. | [Securing the key and certificate](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/securing-server-key-and-certificate.html), [Encryption setup](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/superuser.advanced.encrypting.setup.html), [SSL](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/ssl-encrypted.html) (2026.2 docs, read 2026-12-06) | ✅ `p4 trust -y -f` (accept without prompting) isn't on those pages: ❓ confirm with `p4 help trust` on the first install. |
| `security` levels | 3 = strong passwords plus ticket-based login (`p4 login`); 4 = level 3 plus only authenticated service users may connect (intermediaries). **4 is the default from P4 Server 2026.1.** | [Security levels](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/security-levels.html) | ✅ The lab sets 4 explicitly and checks it with `p4 configure show`. |

---

## Jenkins

| Fact | Value | Source | Status |
|---|---|---|---|
| Current LTS | **2.580.3** (build date 2026-11-25 in the update center; 2.580.2 was 2026-10-28) | [LTS changelog](https://www.jenkins.io/changelog-stable/), [stable update center](https://updates.jenkins.io/stable/update-center.actual.json) | ✅ |
| Java | Linux install page says "Java 21 or later" and installs `openjdk-21-jre`. Java 17 ended with 2.541.3. Java 21 support is planned to end September 2027, Java 25 in September 2029. | [Linux install](https://www.jenkins.io/doc/book/installing/linux/), [Java support policy](https://www.jenkins.io/doc/book/platform-information/support-policy-java/) | ✅ The lab uses **Java 21** (Ubuntu 24.04 package). Move to 25 before September 2027. |
| apt repository | `deb [signed-by=/etc/apt/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/`, key `https://pkg.jenkins.io/debian-stable/jenkins.io-2026.key` | [Linux install](https://www.jenkins.io/doc/book/installing/linux/) | ✅ The key file name has a year in it. Re-check it in 2027. |
| Plugin installer | `jenkins-plugin-manager.jar` 2.17.0 with `--war`, `--plugin-download-directory`, `--plugin-file plugins.txt`, and `--latest false` so pinned versions aren't upgraded. JCasC doesn't install plugins. | [plugin-installation-manager-tool](https://github.com/jenkinsci/plugin-installation-manager-tool) | ✅ |

### Plugin versions (stable update center, 2026-12-05)

| Plugin ID | Version | Minimum Jenkins |
|---|---|---|
| `p4` | 1.18.2 | 2.568.3 |
| `configuration-as-code` | 2153.v419360f1db_66 | 2.541.1 |
| `job-dsl` | 3759.v91c1108cc4dd | 2.479.3 |
| `workflow-aggregator` | 608.v67378e9d3db_1 | 2.479.3 |
| `ssh-slaves` | 3.1097.v868116049892 | 2.504.1 |
| `azure-keyvault` | 381.vdfc9241e640e | 2.555.3 (not used: removed from `plugins.txt` 2026-12-06) |
| `audit-trail` | 472.vb_51e5934ec50 | 2.555.3 |
| `credentials` | 1521.v1e4763284417 | 2.555.3 |
| `matrix-auth` | 3.3 | 2.528.3 |
| `timestamper` | 1.31 | 2.555.3 |
| `ws-cleanup` | 0.49 | 2.479.3 |
| `pipeline-utility-steps` | 3.810.va_7672d206740 | 2.504.3 |

### Plugin behavior

| Fact | Source | Status |
|---|---|---|
| `p4sync` takes `credential`, `format`, `populate: autoClean(..., pin: '...')` and `source: streamSource('//depot/stream')`. | [p4-plugin WORKFLOW.md](https://github.com/jenkinsci/p4-plugin/blob/master/docs/WORKFLOW.md) | ✅ The lab uses `checkout perforce(...)` with `manualSpec` instead, because only a manual workspace spec has a line-ending setting (`line: 'UNIX'`). |
| `checkout perforce(...)` returns a map that includes `P4_CHANGELIST`, the changelist actually synced; `populate: autoClean(pin: 'N')` syncs exactly changelist N. | Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ✅ The Jenkinsfile records it in build-info.json; a build pinned to the code-only import fails in its assets step, as it should. |
| Perforce → Jenkins trigger: POST to `JENKINS_URL/p4/change` with form field `payload={"change":N,"p4port":"..."}`, basic auth with a user's API token (no crumb needed). **The payload must not be URL-encoded**: p4 plugin 1.18.2 parses it without decoding, and an encoded payload returns HTTP 500. `p4port` must equal the credential's p4port. | [BUILDTRIGGERPERFORCE.md](https://github.com/jenkinsci/p4-plugin/blob/master/docs/BUILDTRIGGERPERFORCE.md); Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ⚠️ `notify-jenkins.sh` sends it with `--data`, and the token on curl's stdin. |
| JCasC for the Perforce password credential is `p4PasswordImpl` with `p4port` as **host:port without `ssl:`** (`ssl:host` is read as a host name) and `ssl: {trust: "<fingerprint>"}` to turn TLS on. | JCasC schema of the running 2.580.3 controller; Observed in `tests/integration/run-local-pipeline.sh` (P4 Server 2026.2/3151160 on Linux, 2026-12-06) | ✅ |
| Azure Key Vault plugin supports managed identity (system and user assigned). JCasC: `unclassified.azureKeyVault.keyVaultURL` and `credentialID`. Secrets become credentials through a `type` tag (`string`, `username`, `sshUserPrivateKey`, `secretFile`, `certificate`); `username` tag where needed; optional `jenkinsID`. | [azure-keyvault-plugin README](https://github.com/jenkinsci/azure-keyvault-plugin) | ✅ Not used by the lab: `fetch-secrets.sh` reads the secrets with the VM's identity instead, which works without Azure in the local tests. |
| JCasC secrets: `${VAR}`, `${VAR:-default}`, `^${...}` escape; sources include env vars (not recommended), `/run/secrets/`, a properties file, and Azure Key Vault. `${readFile:...}` helper. `CASC_STRICT_SECRET_RESOLUTION=true` fails on unresolved secrets. | [JCasC secrets.adoc](https://github.com/jenkinsci/configuration-as-code-plugin/blob/master/docs/features/secrets.adoc) | ✅ |
| Artifacts: `jenkins.war` 2.580.3 SHA-256 `39f69dbd41d78b050183684f81e2eb581bf032ed1c529e5d8fa8884b5fd062e2` matches `get.jenkins.io/war-stable/2.580.3/jenkins.war.sha256`; plugin manager 2.17.0 SHA-256 `791f4b82363b6ee5686c180cb203237b4452d25154102caa3c960d662714f497` matches its release `.sha256`; apt key `jenkins.io-2026.key` fingerprint `5E38 6EAD B55F 0150 4CAE 8BCF 7198 F4B7 14AB FC68`, expiring December 2028. | downloads checked 2026-12-06 | ✅ Pinned in `config/jenkins/jenkins.env`. |
| `jenkins-plugin-manager --latest false` resolves dependencies to their **oldest** compatible versions; for the 12 lab plugins five of those had published security advisories (workflow-cps SECURITY-4152 sandbox bypass, pipeline-groovy-lib SECURITY-3727/3815/3796, pipeline-build-step SECURITY-3870). | `--view-security-warnings` | ⚠️ `plugins.txt` is a complete lock file (80 plugins) with no warnings. |
| Job DSL's `perforce` SCM needs every constructor field: `browser {}` (empty is accepted), a workspace `charset` (`none` on a non-Unicode server), and `pin` even for `previewOnly`. `WorkspaceSpec.backup` is a boolean. | Observed with `tests/jenkins/run-casc-check.sh` and `tests/integration/run-local-pipeline.sh` (Jenkins 2.580.3, 2026-12-06) | ✅ |
| Polling (which the `/p4/change` trigger uses) reuses the last build's pin: after a build pinned to N it polls `@N,N`, finds nothing, and submits stop starting builds. `filter: [[$class: 'FilterLatestWithPinImpl', latestWithPin: true]]` fixes it. | Observed with `tests/jenkins/run-casc-check.sh` and `tests/integration/run-local-pipeline.sh` (Jenkins 2.580.3, 2026-12-06) (`p4trigger.log`: "Polling with range: 4,4") | ⚠️ Set in the Jenkinsfile. |
| Workspaces per pipeline job: one on the agent (`jenkins-<node>-<job>`), one on the controller for polling (`jenkins-master-<job>`), and temporary ones for reading the Jenkinsfile that are deleted. 3 in use after the end-to-end test. | Observed with `tests/jenkins/run-casc-check.sh` and `tests/integration/run-local-pipeline.sh` (Jenkins 2.580.3, 2026-12-06) | ⚠️ Count 2 per job per agent against the 20-workspace free tier. |
| JCasC reads `${name}` (hyphens allowed) from a file of that name in the folder `$SECRETS`; with a directory as `CASC_JENKINS_CONFIG`, node lists from several YAML files are merged. | Observed with `tests/jenkins/run-casc-check.sh` and `tests/integration/run-local-pipeline.sh` (Jenkins 2.580.3, 2026-12-06) | ✅ |
| ssh-slaves `knownHostsFileKeyVerificationStrategy` reads `~/.ssh/known_hosts` of the account running Jenkins; `[host]:port` entries from `ssh-keyscan -p` work. | Observed with `tests/jenkins/run-casc-check.sh` and `tests/integration/run-local-pipeline.sh` (Jenkins 2.580.3, 2026-12-06) | ✅ |
| sshd refuses key logins to an account locked with `passwd -l` when PAM is off. | Observed with `tests/jenkins/run-casc-check.sh` and `tests/integration/run-local-pipeline.sh` (Jenkins 2.580.3, 2026-12-06) | ⚠️ `setup-agent-linux.sh` sets an unusable password (`usermod -p '*'`) instead. |
| Windows agent over SSH (`install-agent.ps1`, OpenSSH Server, `javaPath`). | — | ❓ Not run: there was no Windows VM. Confirm in phase 9's optional exercise. |

---

## Azure behavior

| Fact | Source | Status |
|---|---|---|
| For API versions released after **2026-03-31**, subnets in new VNets default to `defaultOutboundAccess = false`. Explicit outbound methods: NAT gateway, Standard Load Balancer outbound rules, **Standard public IP on the NIC**, or firewall/NVA with a UDR. | [Default outbound access](https://learn.microsoft.com/en-us/azure/virtual-network/ip-services/default-outbound-access) | ✅ The lab's design (Standard public IP per VM, subnet explicitly private) matches. |
| **Storage firewall IP rules don't apply to same-region traffic.** "IP network rules have no effect on requests originating from the same Azure region as the storage account. Use Virtual network rules to allow same-region requests." So lab VMs reach the persist storage account through **subnet service endpoints + VNet rules**, never through their public IPs. | [azurerm `storage_account_network_rules` docs at v5.16.0](https://github.com/hashicorp/terraform-provider-azurerm/blob/v5.16.0/website/docs/r/storage_account_network_rules.html.markdown) | ✅ Design: the network lives in the persist stack. |
| Deleting a separate `azurerm_storage_account_network_rules` resource "updates the storage account back to the default values it had when the storage account was created" (that is, allow all). | same | ⚠️ Reason the core stack must not own the storage firewall rules. |
| Bastion **Developer** is free but has no native-client (`az network bastion tunnel`) support and no custom ports, and connects one VM at a time in a limited set of regions. Native client and IP-based connect need **Standard or Premium**. | [Bastion SKU comparison](https://learn.microsoft.com/en-us/azure/bastion/bastion-sku-comparison) | ✅ Bastion can't carry P4 traffic on 1666 without Standard ($0.29/h in the snapshot). |
| Just-in-time VM access needs **Defender for Servers Plan 2**. | [JIT overview](https://learn.microsoft.com/en-us/azure/defender-for-cloud/just-in-time-access-overview) | ✅ |
| Recovery Services vault soft delete is **on by default and can't be disabled** in Azure public regions. Retention is 14 days by default (14–180). To delete a vault, stop backups and soft-delete all protected items first. | [Secure by default](https://learn.microsoft.com/en-us/azure/backup/secure-by-default) | ⚠️ The optional Azure Backup exercise leaves soft-deleted items for at least 14 days. Whether that blocks resource group deletion isn't stated on that page or on [Delete a vault](https://learn.microsoft.com/en-us/azure/backup/backup-azure-delete-vault) (read 2026-12-06), so phase 13 puts the vault in its own group, `rg-p4lab-backup-lab`, and never depends on it. |
| A vault **can't be deleted while it holds backup items in the soft-deleted state**; they're permanently deleted 14 days after the delete operation. Soft-delete retention for 14 days involves no cost. The quickstart's sequence: `az backup vault create`, `az backup protection enable-for-vm --policy-name DefaultPolicy` (a daily backup, recovery points kept 30 days), `az backup protection backup-now --retain-until dd-mm-yyyy`, `az backup job list`; teardown `az backup protection disable --delete-backup-data true`, `az backup vault delete`. A new vault is **geo-redundant** by default; `az backup vault backup-properties set --backup-storage-redundancy LocallyRedundant` changes it. | [Delete a vault](https://learn.microsoft.com/en-us/azure/backup/backup-azure-delete-vault), [Secure by default](https://learn.microsoft.com/en-us/azure/backup/secure-by-default), [Back up a VM with the CLI](https://learn.microsoft.com/en-us/azure/backup/quick-backup-vm-cli) (read 2026-12-06); flags checked with `az … --help`, CLI 2.91.0 | ✅ Phase 13, 8.7. Whether the redundancy can still be changed after the first backup isn't stated: the lesson sets it first. How a protected instance for part of a month is billed isn't on the price list: ❓ |
| **Incremental snapshots** of managed disks are billed for the used size only; the first one is a full copy of the disk. `az snapshot create --source <disk id> --incremental true`. | [Incremental snapshots](https://learn.microsoft.com/en-us/azure/virtual-machines/disks-incremental-snapshots) (read 2026-12-06) | ✅ Phase 13, 8.5. |
| Key Vault soft delete is on by default and can't be turned off once on. Retention is 7–90 days (default 90), set at creation. A soft-deleted vault's **name can't be reused** until it's purged or expires. Purge needs the Key Vault Purge Operator role or subscription Owner, and is blocked if purge protection is on. | [Key Vault soft delete](https://learn.microsoft.com/en-us/azure/key-vault/general/soft-delete-overview) | ✅ The lab sets retention to 7 days and purge protection off (flagged as a lab-only trade-off). |
| Deleted Log Analytics workspaces are kept for **14 days**. Permanent delete: `az monitor log-analytics workspace delete --force`. | [Delete a workspace](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/delete-workspace) | ✅ |
| **Quota can be 0 for Basv2.** On the author's pay-as-you-go subscription (checked 2026-12-05, eastus2) the regional total was 10 vCPUs and `standardBSFamily` (Standard_B2s) was 10, but `standardBasv2Family`, `standardBsv2Family` and `standardBpsv2Family` were **0**. A 0 limit means Basv2 VMs fail to deploy until you request an increase. Your subscription may differ: `scripts/Test-Preflight.ps1` reads the quota for the size you pick. | `az vm list-usage --location eastus2` | ✅ Decided: the lab uses **Standard_B2s** (2 vCPU / 4 GiB, $0.0416/h Linux, $0.0496/h Windows in the snapshot). The CLI quota request for Basv2 failed with `QuotaNotAvailableForResource`. |
| Standard_B2s is restricted only in availability zone 3 for the author's subscription; non-zonal VMs are unaffected. | `az vm list-skus --location eastus2 --size Standard_B2s` | ✅ |
| Requesting Basv2 quota from the CLI (`az quota create`, extension `quota`, provider `Microsoft.Quota`) fails with `QuotaNotAvailableForResource` for `standardBasv2Family` on the author's subscription. Request the increase in the portal (Quotas) or with a support request. | `az quota create --resource-name standardBasv2Family ...` (2026-12-05) | ⚠️ |
| **Standard_B2s** 2 vCPU / 4 GiB / 20% base CPU / 8 GiB temp disk; **B2ms** 2 vCPU / 8 GiB / 30% (the next step up if the Windows agent needs more memory). | [Bv1 series](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/bv1-series) | ✅ |
| Images: Ubuntu `Canonical:ubuntu-24_04-lts:server:latest` is Gen2 x64 (24.04.202612030 on 2026-12-05); Windows `MicrosoftWindowsServer:WindowsServer:2025-datacenter-azure-edition-smalldisk:latest`. | `az vm image show`, `az vm image list` (eastus2) | ✅ |
| Standard_B2s supports Gen1 and Gen2 images, trusted launch (no `TrustedLaunchDisabled` capability), premium IO, 4 data disks, and **encryption at host** (`EncryptionAtHostSupported=True`). The `Microsoft.Compute/EncryptionAtHost` feature was **NotRegistered** on the author's subscription, so `encryption_at_host` defaults to `false` and becomes a phase 5 exercise. | `az vm list-skus --size Standard_B2s`, `az feature show` | ✅ |
| cloud-init addresses the P4 data disk as `/dev/disk/azure/scsi1/lun0`. Newer Azure images may name data disks under `/dev/disk/azure/data/by-lun/` instead. | — | ❓ Confirm on the first real P4 VM in phase 5 (`ls -l /dev/disk/azure/`) and fix `cloud-init/p4.yaml` if needed. |
| Basv2: **B2ats_v2** 2 vCPU / 1 GiB / 20% base CPU; **B2als_v2** 2 vCPU / 4 GiB / 30%; **B2as_v2** 2 vCPU / 8 GiB / 40%. | [Basv2 series](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/general-purpose/basv2-series) | ✅ |
| Budgets are evaluated **every 24 hours**, cost data arrives 8–24 hours late, and emails go out within about an hour of evaluation. Budgets **don't stop** resources. Resource group scope is supported, including action groups. | [Create budgets](https://learn.microsoft.com/en-us/azure/cost-management-billing/costs/tutorial-acm-create-budgets) | ✅ |
| Log Analytics Analytics logs include **31 days** of retention at no extra cost. Some tables (AzureActivity, Heartbeat, Usage, Operation) have no ingestion charge. | [Log Analytics cost](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/cost-logs) | ✅ The Retail Prices API lists a $0 ingestion tier for the first 5 GB. The cost page doesn't describe that allowance or its scope, so the cost model doesn't count on it. |
| Key Vault's REST API sets a secret with `PUT {vaultBaseUrl}/secrets/{name}?api-version=7.4` and a JSON body (`value`, `contentType`, `tags`), using an Entra token for `https://vault.azure.net`. The response echoes the value. | [Set Secret (REST)](https://learn.microsoft.com/en-us/rest/api/keyvault/secrets/set-secret/set-secret) | ✅ `Set-LabKeyVaultSecret` uses it so values never appear on a command line or on disk, and discards the response. |
| The Retail Prices API rate-limits bursts: on 2026-12-06 the 19-query snapshot run got HTTP 429 ("Too many requests"). `Invoke-RestMethod -MaximumRetryCount` retries 4xx/5xx responses. | Observed; [Invoke-RestMethod](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/invoke-restmethod) | ⚠️ `Update-PricingSnapshot.ps1` retries up to 6 times, 10 seconds apart. |
| Resource Graph: on 2026-12-06, `resourcecontainers \| where … \| union (resources \| where …)` returned unrelated rows (the subscription and a non-lab resource group), although each half alone returned nothing. | Observed with `az graph query` | ⚠️ `Test-NoBillableResources.ps1` runs the two queries separately. |
| How quickly Resource Graph stops listing a deleted resource. | — | ❓ Measure on the first full teardown (phase 18). `Test-NoBillableResources.ps1` re-queries for up to 3 minutes. |
| After your IP changes, can Terraform still refresh the persist stack while the storage firewall blocks the new address? azurerm 5.x reads containers and the management policy through Azure Resource Manager, which the storage firewall doesn't filter. | — | ❓ Confirm in the phase 4 IP-change exercise (`Update-AccessIp.ps1`). |
| VM power states: **Stopped** (PowerOff, or shutdown from inside the guest OS) is still **billed for compute**; **Stopped (deallocated)** isn't, but "Some Azure resources, such as Disks and Networking continue to incur charges." | [States and billing](https://learn.microsoft.com/en-us/azure/virtual-machines/states-billing) (2026-12-06) | ✅ The cost model warns that `sudo shutdown` doesn't stop compute billing. |
| A static public IP is charged "irrespective of the associated resource": attached or not, from the second hour after creation until the IP resource is deleted. | [IP address pricing FAQ](https://azure.microsoft.com/en-us/pricing/details/ip-addresses/) (2026-12-06) | ✅ Public IPs live in the core stack and are deleted every session. |
| Does VM auto-shutdown **deallocate**? Is there a scheduled auto-start? | [Auto-shutdown](https://learn.microsoft.com/en-us/azure/virtual-machines/auto-shutdown-vm) doesn't say. | ❓ Check the power state after a scheduled shutdown in phase 5 and record it here. Teardown stays the primary cost guard either way. |

---

## AZ-104

| Fact | Source | Status |
|---|---|---|
| Skills measured **as of April 17, 2026**. No upcoming change announced on 2026-12-05. | [AZ-104 study guide](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/az-104) | ✅ |
| Weights: identities and governance 20–25%; storage 15–20%; compute 20–25%; virtual networking 15–20%; monitor and maintain 10–15%. | same | ✅ |
| Passing score 700; 100 minutes. | study guide; [certification page](https://learn.microsoft.com/en-us/credentials/certifications/azure-administrator/) | ✅ |

The full objective list and where the lab covers each one is in [az104-coverage.md](az104-coverage.md).

---

## Prices (summary)

Full data, with the filter used for each query: [pricing-snapshot.json](pricing-snapshot.json). Retail pay-as-you-go, **eastus2, USD, retrieved 2026-12-05T19:11Z**. Prices vary by region and agreement. The per-phase and per-session cost model is built from this snapshot in `reference/cost-model.md`.

| Meter | Unit | Price (USD) |
|---|---|---|
| **Linux Standard_B2s (lab default)** | hour | 0.0416 |
| **Windows Standard_B2s (optional agent, license included)** | hour | 0.0496 |
| Linux Standard_B2als_v2 (Basv2, if you have quota) | hour | 0.0376 |
| Linux Standard_B2ats_v2 | hour | 0.0094 |
| Windows Standard_B2as_v2 (Basv2, license included) | hour | 0.0844 |
| Standard SSD E4 (32 GiB) disk | month | 2.40 |
| Standard SSD E10 (128 GiB) disk | month | 9.60 |
| Standard SSD disk operations | 10K | 0.002 |
| Standard SSD snapshot (LRS) | GB-month | 0.12 |
| Standard static public IPv4 | hour | 0.005 |
| Blob Hot LRS data stored (first 50 TB) | GB-month | 0.0184 |
| Blob Hot LRS write operations | 10K | 0.05 |
| Key Vault Standard operations (the "Key Vault" product has no hourly or monthly meter for Standard; the $4.85/hour "Standard Instance" under the same filter is Azure Dedicated HSM) | 10K | 0.03 |
| Private DNS zone (first 25) | zone-month | 0.50 |
| Log Analytics ingestion (above the API's 5 GB $0 tier) | GB | 2.76 |
| Log Analytics retention beyond included | GB-month | 0.12 |
| Internet egress (first 100 GB $0, then) | GB | 0.08 |
| Bastion Basic / Standard / Premium | hour | 0.19 / 0.29 / 0.45 |
| VPN Gateway Basic / VpnGw1 | hour | 0.036 / 0.19 |
| Defender for Servers Plan 2 | server-hour | 0.02 |
| Azure Backup, Azure VM protected instance | month | 10.00 (plus backup storage) |

Open pricing questions:

- **"Disk Mount" meter:** The API lists a monthly "E4 LRS Disk Mount" meter ($0.26) beside the disk itself. Its meaning isn't documented in anything checked. ❓ Look it up on the [managed disks pricing page](https://azure.microsoft.com/pricing/details/managed-disks/) before the cost model counts it.
- **NAT Gateway:** The API returned no NAT Gateway meters for any filter tried. See the [NAT Gateway pricing page](https://azure.microsoft.com/pricing/details/azure-nat-gateway/) for the outbound-option comparison.
- **VNet peering in the same region:** Only inter-region (global) peering meters came back ($0.035/GB each way). Get the same-region rate from the [Virtual Network pricing page](https://azure.microsoft.com/pricing/details/virtual-network/) before the optional peering exercise.
