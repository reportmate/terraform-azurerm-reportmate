variable "resource_group_name" {
  description = "Name of the resource group"
  type        = string
}

variable "location" {
  description = "Azure region for resources"
  type        = string
}

variable "http2_enabled" {
  description = "Allow clients to negotiate HTTP/2 with the Function App frontend."
  type        = bool
  default     = false
}

variable "function_app_name" {
  description = "Name of the Azure Functions App"
  type        = string
  default     = "reportmate-functions"
}

variable "cors_allowed_origins" {
  description = "Browser origins allowed by the Function App. An empty list disables cross-origin browser access."
  type        = list(string)
  default     = ["*"]
  nullable    = false
}

variable "webdeploy_basic_authentication_enabled" {
  description = "Allow Basic authentication for Function App SCM publishing."
  type        = bool
  default     = true
  nullable    = false
}

variable "sku_name" {
  description = "SKU for the App Service Plan (FC1=Flex Consumption, Y1=Consumption, B1=Basic, S1=Standard, P1V2=Premium). FC1 requires the azurerm_function_app_flex_consumption resource."
  type        = string
  default     = "FC1"

  validation {
    condition     = contains(["FC1", "Y1", "B1", "B2", "B3", "S1", "S2", "S3", "P1V2", "P2V2", "P3V2"], var.sku_name)
    error_message = "SKU must be a valid App Service Plan tier"
  }
}

variable "api_base_url" {
  description = "Base URL for ReportMate API (for storage alerts function)"
  type        = string
}

variable "client_passphrases" {
  description = "API passphrase for authentication"
  type        = string
  sensitive   = true
}

variable "teams_webhook_url" {
  description = "Default Microsoft Teams incoming webhook URL for alerts. Exposed to functions as the TEAMS_WEBHOOK_URL env var."
  type        = string
  default     = ""
  sensitive   = true
}

variable "teams_webhooks" {
  description = <<-EOT
    Additional Microsoft Teams incoming webhook URLs. Exposed to functions as
    indexed env vars TEAMS_WEBHOOK_1, TEAMS_WEBHOOK_2, ... in the order they
    appear in the list. Adopters can add as many as they need and reference
    them from their function code by index. Keep the assignment (which index
    serves which purpose) documented privately alongside your function code.
  EOT
  type        = list(string)
  default     = []
  sensitive   = true
}

variable "app_insights_connection_string" {
  description = "Application Insights connection string for monitoring"
  type        = string
  sensitive   = true
}

variable "key_vault_id" {
  description = "Optional Key Vault ID for secrets access"
  type        = string
  default     = null
}

variable "additional_app_settings" {
  description = "Additional application settings for the Function App"
  type        = map(string)
  default     = {}
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "external_secret_vault_ids" {
  description = <<-EOT
    Resource IDs of RBAC-enabled Key Vaults, owned outside this deployment, whose
    secrets this Function App's identity may read.

    `key_vault_id` above grants against the vault this stack creates. A vault
    someone else owns needs its own Key Vault Secrets User role assignment --
    this is that. Pass full resource IDs; the caller is the only one that knows
    them.

    The apply principal needs rights to create role assignments at the target
    scope, which for a vault in another resource group is not implied by owning
    this one.
  EOT
  type        = list(string)
  default     = []
}

variable "storage_data_owners_group_object_id" {
  description = <<-EOT
    Object ID of an Entra group granted Storage Blob Data Contributor and Storage
    Blob Data Owner on the Function App's storage account, so the people who
    administer the deployment can read and repair its blob data without a
    portal-side grant. Null grants nothing.
  EOT
  type        = string
  default     = null
}

variable "create_storage_identity" {
  type        = bool
  default     = false
  nullable    = false
  description = "Provision an identity dedicated to the Functions storage account. The identity is available for a subsequent app authentication change."
}

variable "use_storage_identity" {
  type        = bool
  default     = false
  nullable    = false
  description = "Use the dedicated managed identity for the deployment package, Functions host, and application storage clients."
}

variable "user_assigned_identity" {
  description = <<-EOT
    A user-assigned managed identity for the Function App to run as, in place of a
    system-assigned one. When set, the app gets this identity only, AZURE_CLIENT_ID
    names it for DefaultAzureCredential, Key Vault references resolve through it,
    and the Key Vault grants below go to it. Null keeps a system-assigned identity.
  EOT
  type = object({
    id           = string
    client_id    = string
    principal_id = string
  })
  default = null
}

variable "storage_sas_expiration_period" {
  description = "SAS validity period in d.hh:mm:ss format. Longer requests are logged. Null leaves the policy unconfigured."
  type        = string
  default     = null
}
