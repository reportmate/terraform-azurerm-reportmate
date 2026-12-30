# Storage Module Variables

variable "resource_group_name" {
  type        = string
  description = "Name of the resource group"
}

variable "location" {
  type        = string
  description = "Azure region"
}

variable "storage_account_name" {
  type        = string
  description = "Base name of the storage account (will be made globally unique)"
}

variable "storage_tier" {
  type        = string
  description = "Storage account tier"
  default     = "Standard"
}

variable "storage_replication" {
  type        = string
  description = "Storage account replication type"
  default     = "LRS"
}

variable "use_exact_name" {
  type        = bool
  description = "Use exact storage account name without suffix (for existing accounts)"
  default     = false
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to resources"
  default     = {}
}

variable "storage_sas_expiration_period" {
  description = "SAS validity period in d.hh:mm:ss format. Longer requests are logged. Null leaves the policy unconfigured."
  type        = string
  default     = null
}

variable "storage_entra_only" {
  type        = bool
  description = "Disable Shared Key and prefer Microsoft Entra authentication on the ingestion storage account."
  default     = false
  nullable    = false
}
