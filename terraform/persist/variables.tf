variable "location" {
  description = "Azure region for the lab. Must match the core stack."
  type        = string
  default     = "eastus2"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "Use the region's short name, for example eastus2 (az account list-locations -o table)."
  }
}

variable "environment" {
  description = "Short environment name used in resource names and tags."
  type        = string
  default     = "lab"

  validation {
    condition     = can(regex("^[a-z0-9]{2,6}$", var.environment))
    error_message = "environment must be 2-6 lowercase letters or digits (it becomes part of a storage account name)."
  }
}

variable "alert_email" {
  description = "Where budget alerts are sent. Personal: set it in local.auto.tfvars, never in a committed file."
  type        = string

  validation {
    condition     = can(regex("^[^@ ]+@[^@ ]+[.][^@ ]+$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}

variable "workstation_ip" {
  description = "Your public IPv4 address. The storage firewall allows only this address (plus the lab VMs, from the core stack). Set it in local.auto.tfvars."
  type        = string

  validation {
    condition     = can(regex("^([0-9]{1,3}[.]){3}[0-9]{1,3}$", var.workstation_ip)) && can(cidrhost("${var.workstation_ip}/32", 0))
    error_message = "workstation_ip must be a single public IPv4 address such as 203.0.113.10 (no /32)."
  }
}

variable "monthly_budget" {
  description = "Monthly budget for the persist resource group, in the billing currency. It only stores a few GB, so this is small on purpose."
  type        = number
  default     = 2

  validation {
    condition     = var.monthly_budget > 0
    error_message = "monthly_budget must be greater than 0."
  }
}

variable "retention_days" {
  description = "How long blobs live before the lifecycle policy deletes them."
  type = object({
    artifacts      = number
    build_metadata = number
    backups        = number
  })
  default = {
    artifacts      = 14
    build_metadata = 90
    backups        = 30
  }

  validation {
    condition     = alltrue([for d in values(var.retention_days) : d >= 1 && d <= 365])
    error_message = "Each retention period must be between 1 and 365 days."
  }
}
