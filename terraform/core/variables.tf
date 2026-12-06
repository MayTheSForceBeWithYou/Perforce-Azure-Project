variable "location" {
  description = "Azure region. Must match the persist stack."
  type        = string
  default     = "eastus2"
  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "Use the region's short name, for example eastus2."
  }
}

variable "environment" {
  description = "Short environment name. Must match the persist stack."
  type        = string
  default     = "lab"
  validation {
    condition     = can(regex("^[a-z0-9]{2,6}$", var.environment))
    error_message = "environment must be 2-6 lowercase letters or digits."
  }
}

variable "alert_email" {
  description = "Budget and monitoring alerts go here. Set it in local.auto.tfvars."
  type        = string
  validation {
    condition     = can(regex("^[^@ ]+@[^@ ]+[.][^@ ]+$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}

variable "workstation_ip" {
  description = "Your public IPv4 address, allowed through the Key Vault firewall. Set it in local.auto.tfvars."
  type        = string
  validation {
    condition     = can(regex("^([0-9]{1,3}[.]){3}[0-9]{1,3}$", var.workstation_ip)) && can(cidrhost("${var.workstation_ip}/32", 0))
    error_message = "workstation_ip must be a single IPv4 address such as 203.0.113.10 (no /32)."
  }
}

variable "ssh_public_key" {
  description = "Text of your lab SSH public key (~/.ssh/p4lab_ed25519.pub). scripts/Deploy-Lab.ps1 reads the file for you."
  type        = string
  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256) ", var.ssh_public_key))
    error_message = "ssh_public_key must be the text of an OpenSSH public key, not a path."
  }
}

variable "admin_username" {
  description = "Admin user on every VM."
  type        = string
  default     = "p4labadmin"
  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{2,19}$", var.admin_username)) && !contains(["admin", "administrator", "root", "user"], var.admin_username)
    error_message = "admin_username must be 3-20 lowercase characters and not a reserved name like admin or root."
  }
}

variable "vm_size" {
  description = "Size for the three Linux VMs."
  type        = string
  default     = "Standard_B2s"
}

variable "deploy_windows_agent" {
  description = "Create the optional Windows build agent."
  type        = bool
  default     = false
}

variable "windows_vm_size" {
  description = "Size for the optional Windows agent. Standard_B2ms (8 GiB) if builds run out of memory."
  type        = string
  default     = "Standard_B2s"
}

variable "allowed_vm_sizes" {
  description = "VM sizes the policy allows in the core resource group."
  type        = list(string)
  default     = ["Standard_B2s", "Standard_B2ms", "Standard_B2als_v2", "Standard_B2as_v2", "Standard_B2ats_v2"]
}

variable "p4_data_disk_gb" {
  description = "Size of the P4 data disk (/p4). 32 GiB is the smallest Standard SSD billing tier (E4)."
  type        = number
  default     = 32
}

variable "encryption_at_host" {
  description = "Enable encryption at host on the VMs. Register the feature first: az feature register --namespace Microsoft.Compute --name EncryptionAtHost"
  type        = bool
  default     = false
}

variable "shutdown_time" {
  description = "Daily auto-shutdown time, HHMM in shutdown_timezone."
  type        = string
  default     = "2200"
  validation {
    condition     = can(regex("^([01][0-9]|2[0-3])[0-5][0-9]$", var.shutdown_time))
    error_message = "shutdown_time must be HHMM, for example 2200."
  }
}

variable "shutdown_timezone" {
  description = "Windows time zone ID for auto-shutdown, for example UTC or Eastern Standard Time."
  type        = string
  default     = "UTC"
}

variable "monthly_budget" {
  description = "Monthly budget for the core resource group, in the billing currency."
  type        = number
  default     = 20
  validation {
    condition     = var.monthly_budget > 0
    error_message = "monthly_budget must be greater than 0."
  }
}

variable "log_daily_cap_gb" {
  description = "Log Analytics daily ingestion cap in GB. Ingestion stops for the day when reached."
  type        = number
  default     = 0.5
}
