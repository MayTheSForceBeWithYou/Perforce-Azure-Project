variable "name" {
  description = "VM name and host name, for example vm-p4-01. Also the record name the private DNS zone auto-registers."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}[a-z0-9]$", var.name))
    error_message = "name must be 3-32 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "size" {
  description = "VM size, for example Standard_B2s."
  type        = string
}

variable "subnet_id" {
  type = string
}

variable "application_security_group_id" {
  description = "The role's ASG. NSG rules target the ASG, so the VM's address never appears in a rule."
  type        = string
}

variable "admin_username" {
  type = string
}

variable "ssh_public_key" {
  description = "OpenSSH public key text (ssh-ed25519 ...). Password sign-in is disabled."
  type        = string
  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256) ", var.ssh_public_key))
    error_message = "ssh_public_key must be the text of an OpenSSH public key, not a path."
  }
}

variable "custom_data" {
  description = "cloud-init document (plain text; base64-encoded here). Must not contain secrets: Azure returns it through the VM model."
  type        = string
  default     = null
}

variable "public_dns_label" {
  description = "Optional DNS label for the public IP (<label>.<region>.cloudapp.azure.com)."
  type        = string
  default     = null
}

variable "data_disks" {
  description = "Extra managed disks, attached at the given LUNs."
  type = list(object({
    lun     = number
    size_gb = number
  }))
  default = []
}

variable "os_disk_size_gb" {
  type    = number
  default = 32
}

variable "encryption_at_host" {
  description = "Encrypt temp disk and caches on the host. Needs the Microsoft.Compute/EncryptionAtHost feature registered first."
  type        = bool
  default     = false
}

variable "data_collection_rule_id" {
  description = "Data collection rule the Azure Monitor Agent sends through."
  type        = string
}

variable "shutdown_time" {
  description = "Daily auto-shutdown time, HHMM."
  type        = string
}

variable "shutdown_timezone" {
  description = "Windows time zone ID for the shutdown schedule, for example UTC or Eastern Standard Time."
  type        = string
}

variable "tags" {
  type = map(string)
}
