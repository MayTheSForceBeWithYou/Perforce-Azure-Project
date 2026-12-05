# Configuration as code

Everything installed on the VMs after they boot: P4 Server (`p4/`), Jenkins (`jenkins/`) and the optional Windows agent (`windows-agent/`). Scripts are idempotent and fail with a clear message when a prerequisite is missing. Added in build steps 5 and 7.
