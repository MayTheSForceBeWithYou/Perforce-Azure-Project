# cloud-init

First-boot configuration for each VM: disks, packages, users. No secrets (Azure keeps `customData` readable through the VM model); secrets come from Key Vault at runtime through the VM's managed identity. Added in build steps 3, 5 and 7.
