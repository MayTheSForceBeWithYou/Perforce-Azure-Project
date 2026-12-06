variable "name" {
  description = "VM name and computer name, for example vm-agent-win-01. Windows computer names are limited to 15 characters."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,13}[a-z0-9]$", var.name))
    error_message = "name must be 3-15 lowercase letters, digits or hyphens, starting with a letter."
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

variable "admin_password" {
  description = "Local administrator password. Windows VMs require one, and azurerm stores it in Terraform state (there is no write-only form for this argument)."
  type        = string
  sensitive   = true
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
