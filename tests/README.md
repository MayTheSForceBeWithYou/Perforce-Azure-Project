# Tests

Three levels, from quick to thorough. None needs an Azure subscription.

| Level | What | Run it |
|---|---|---|
| Offline (Windows, seconds) | Pester tests for the scripts, Terraform (mocked `terraform test`), the configuration files and the sample game; the game's own `unittest` suite | `Invoke-Pester ./tests` |
| Jenkins configuration (any Linux or WSL with Java 21, a few minutes) | Boots the pinned Jenkins with the real JCasC and checks security, the job, credentials, agents, plugin security warnings and the Jenkinsfile | [`jenkins/run-casc-check.sh`](jenkins/run-casc-check.sh) |
| End to end (a disposable Linux or WSL, as root, about 5 minutes) | A real P4 Server seeded by the lab's scripts, an SSH build agent and Jenkins: pinned builds, a reproducible package, a submit that starts a build through the P4 trigger, and the phase 14 faults f01–f04 (inject, fail as described, repair) | [`integration/run-local-pipeline.sh`](integration/run-local-pipeline.sh) |

Two P4-only modes of the end-to-end test (no Jenkins, about a minute each):

- `--p4-exercises`: every P4 command in the phase 6–8 lessons and exercises ([`integration/p4-exercises.sh`](integration/p4-exercises.sh)).
- `--backup-restore`: a backup as the operator user, a submit after it, an empty server, the restore `Invoke-Configure.ps1` runs at the start of a session, logins with the same passwords, and a second restore and re-seed that change nothing ([`integration/p4-backup-restore.sh`](integration/p4-backup-restore.sh)).

The end-to-end test changes the machine it runs on (users, `/p4`, `/etc/perforce`, `/opt/p4lab`) and removes those changes afterwards. Use a throwaway WSL distro or VM. Run `run-casc-check.sh` first: it downloads and verifies Jenkins and the plugins that the end-to-end test reuses.
