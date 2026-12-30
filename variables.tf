# =================================================================
# REQUIRED VARIABLES
# =================================================================

variable "resource_group_name" {
  type        = string
  description = "Name of the Azure resource group to create"
}

variable "location" {
  type        = string
  description = "Azure region where resources will be deployed"
}

variable "db_password" {
  type        = string
  description = "PostgreSQL administrator password"
  sensitive   = true
}

# =================================================================
# OPTIONAL VARIABLES
# =================================================================

# Subscription Configuration
variable "subscription_id" {
  type        = string
  description = "Azure subscription ID"
  default     = null
}

# Database Configuration
variable "postgres_server_name" {
  type        = string
  description = "PostgreSQL server name (for recovery scenarios)"
  default     = ""
}

variable "db_username" {
  type        = string
  description = "PostgreSQL administrator username"
  default     = "reportmate"
}

variable "db_name" {
  type        = string
  description = "Name of the PostgreSQL database"
  default     = "reportmate"
}

variable "db_sku_name" {
  type        = string
  description = "PostgreSQL SKU name"
  default     = "B_Standard_B1ms"
}

# Connection budget. db_max_connections is the server ceiling; the API's
# per-replica pools are sized against it in the containers module, which fails
# the plan if a fully scaled-out API would not fit. Raising max_connections
# restarts the Postgres server, so change it in a maintenance window.
variable "db_max_connections" {
  type        = number
  description = "Postgres max_connections on the ReportMate server. Must cover api_db_pool_max * api_max_replicas plus db_connection_reserve; the containers module fails the plan otherwise."
  default     = 250
}

variable "api_db_pool_max" {
  type        = number
  description = "Max pooled Postgres connections per API replica (DB_POOL_MAX). Matches the API's request threadpool (40 workers) so a full house of concurrent endpoint handlers can each hold one connection; a smaller pool blocks borrowers and queues requests past the frontend's 30s abort."
  default     = 40
}

variable "api_db_pool_min" {
  type        = number
  description = "Warm pooled Postgres connections per API replica (DB_POOL_MIN)."
  default     = 2
}

variable "api_min_replicas" {
  type        = number
  description = "Replicas the API is never scaled below. Raising this keeps a warm replica for bursts, at continuous cost. See the containers module for when that is worth paying."
  default     = 1
}

variable "api_cpu" {
  type        = number
  description = "vCPU for each API container. Ignored in proxy mode."
  default     = 2.0
}

variable "api_memory" {
  type        = string
  description = "Memory for each API container. On the Consumption plan this must be twice api_cpu, in Gi. Ignored in proxy mode."
  default     = "4Gi"
}

variable "api_log_level" {
  type        = string
  description = "LOG_LEVEL for the API. Null leaves it unset, and the API then logs at INFO."
  default     = null

  validation {
    condition     = var.api_log_level == null || contains(["CRITICAL", "ERROR", "WARNING", "INFO", "DEBUG"], coalesce(var.api_log_level, "INFO"))
    error_message = "api_log_level must be CRITICAL, ERROR, WARNING, INFO or DEBUG."
  }
}

variable "api_max_replicas" {
  type        = number
  description = "Max API container replicas."
  default     = 5
}

variable "db_storage_mb" {
  type        = number
  description = "PostgreSQL storage floor in MB. Only sets the size at create time -- auto-grow owns it afterwards and the resource ignores changes to it. The default matches the live server (256 GB); a lower value would read as an attempt to shrink, which the service rejects."
  default     = 262144
}

variable "db_backup_retention_days" {
  type        = number
  description = "Point-in-time restore window. Seven days is shorter than the feedback loop on most data-quality problems here -- the 2026-07-16 storage incident ran longer than that from onset to diagnosis -- and shorter than a statutory long weekend plus a slow ticket."
  default     = 35

  validation {
    condition     = var.db_backup_retention_days >= 7 && var.db_backup_retention_days <= 35
    error_message = "Azure allows a retention window between 7 and 35 days."
  }
}

variable "db_geo_redundant_backup" {
  type        = bool
  description = "Replicate backups to the paired region. Costs roughly the backup storage again and can only be set when the server is created, so flipping it on an existing server is a rebuild, not an update."
  default     = false
}

variable "allowed_ips" {
  type        = list(string)
  description = <<-EOT
    Extra client IP ranges (CIDR) allowed to reach the database, on top of the
    always-present allow_azure rule that lets Azure-hosted services connect.
    Empty by default: the database is not reachable from the public internet
    unless an operator opts in. Passing "0.0.0.0/0" creates an allow_all rule
    that exposes the server to every address on the internet - only ever do
    that knowingly, and never in production.
  EOT
  default     = []
}

# Storage Configuration
variable "storage_account_name" {
  type        = string
  description = "Name of the storage account (will be made globally unique)"
  default     = "reportmatestorage"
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

# Monitoring Configuration
variable "app_insights_name" {
  type        = string
  description = "Name of the Application Insights instance"
  default     = "reportmate-app-insights"
}

variable "log_analytics_name" {
  type        = string
  description = "Name of the Log Analytics workspace"
  default     = "reportmate-logs"
}

variable "log_retention_days" {
  type        = number
  description = "Log retention period in days"
  default     = 30
}

variable "log_daily_quota_gb" {
  description = "Daily ingestion cap in GB for the Log Analytics workspace. Runaway backstop only -- ingestion pauses for the rest of the UTC day once reached. -1 disables it."
  type        = number
  default     = 2
}

variable "app_insights_daily_cap" {
  type        = number
  description = "Application Insights daily data cap in GB"
  default     = 1
}

# Functions Configuration
variable "function_app_http2_enabled" {
  description = "Allow clients to negotiate HTTP/2 with the Function App frontend."
  type        = bool
  default     = false
}

variable "function_app_name" {
  type        = string
  description = "Name of the Azure Functions App"
  default     = "reportmate-functions"
}

variable "function_app_sku" {
  type        = string
  description = "App Service Plan SKU for the Functions App. The functions module deploys a Flex Consumption function app, so FC1 is the supported configuration; other tiers are accepted by the module but are not used by this root module."
  default     = "FC1"
}

variable "function_app_cors_allowed_origins" {
  description = "Browser origins allowed by the Function App. Set an empty list for an app with only non-browser clients."
  type        = list(string)
  default     = ["*"]
  nullable    = false
}

variable "function_app_webdeploy_basic_authentication_enabled" {
  description = "Allow Basic authentication for Function App SCM publishing."
  type        = bool
  default     = true
  nullable    = false
}

variable "enable_functions" {
  type        = bool
  description = "Enable Azure Functions deployment (separate from Container Apps API)"
  default     = false
}

variable "teams_webhook_url" {
  type        = string
  description = "Default Microsoft Teams webhook URL for alerts. Exposed to functions as TEAMS_WEBHOOK_URL."
  default     = ""
  sensitive   = true
}

variable "teams_webhooks" {
  type        = list(string)
  description = "Additional Teams webhook URLs, exposed to functions as TEAMS_WEBHOOK_1, TEAMS_WEBHOOK_2, ... The index-to-purpose mapping is documented privately alongside the function code that consumes them."
  default     = []
  sensitive   = true
}

variable "function_app_use_managed_identity" {
  type        = bool
  default     = false
  description = <<-EOT
    Run the Function App as the deployment's user-assigned managed identity (the
    one the container apps use) instead of a system-assigned identity of its own.
    The identity then needs whatever the functions read, including any Key Vault
    secret referenced from function_app_additional_settings.
  EOT
}

variable "function_app_create_storage_identity" {
  type        = bool
  default     = false
  nullable    = false
  description = "Provision a dedicated Functions storage identity and its account-scoped Blob and Table roles before configuring the app to use it."
}

variable "function_app_use_storage_identity" {
  type        = bool
  default     = false
  nullable    = false
  description = "Use the provisioned Functions storage identity for the deployment package, host, and application storage clients. The release process must ensure AzureRM has not recreated key-based storage settings after applying."
}

variable "function_app_external_secret_vault_ids" {
  type        = list(string)
  default     = []
  description = <<-EOT
    Resource IDs of RBAC-enabled Key Vaults, owned outside this deployment, whose
    secrets the Function App's identity may read.

    Same reasoning as function_app_additional_settings: a grant made with `az` is
    invisible to the next plan, which then reverts it. A cross-stack vault grant
    is exactly the kind of thing that gets clicked in once and silently lost, so
    it is declared here instead.
  EOT
}

variable "function_app_additional_settings" {
  type        = map(string)
  description = <<-EOT
    Extra application settings for the Function App, merged over the ones this
    module sets. Use it for anything a function needs that the module has no
    opinion about — an integration's endpoint, a per-adopter feature flag.

    Values may be Key Vault references (`@Microsoft.KeyVault(SecretUri=...)`)
    rather than literals, which is how a secret reaches a function without being
    written here or into state. The Function App's identity needs read access to
    the referenced secret, or the setting resolves empty at runtime.

    Terraform owns app_settings outright, so a setting added by hand with `az` is
    erased by the next apply. This variable is the durable way to add one.
  EOT
  default     = {}
}

variable "api_base_url_override" {
  type        = string
  description = "Override for API base URL (if not using container API URL)"
  default     = ""
}

# Identity Configuration
variable "managed_identity_name" {
  type        = string
  description = "Name of the user-assigned managed identity the module creates"
  default     = "reportmate-identity"
}

variable "existing_managed_identity_id" {
  type        = string
  description = <<-EOT
    Resource ID of an existing user-assigned managed identity for the container
    apps and the maintenance job to run as, instead of one this module creates.
    The module still grants it the storage, monitoring, registry and Key Vault
    roles the services need, and the identity running Terraform needs
    Managed Identity Operator on it to attach it.
  EOT
  default     = null
}

variable "create_managed_identity" {
  type        = bool
  description = <<-EOT
    Whether to create the module's own managed identity. Defaults to creating it
    only when existing_managed_identity_id is unset. Set it to true alongside
    existing_managed_identity_id to keep a previously created identity while the
    services move to the existing one, then drop it to remove that identity.
  EOT
  default     = null
}

variable "enable_pipeline_permissions" {
  type        = bool
  description = "Enable RBAC permissions for Azure DevOps pipeline service principal"
  default     = false
}

variable "pipeline_service_principal_id" {
  type        = string
  description = "Object ID of the Azure DevOps pipeline service principal"
  default     = ""
}

# Container Configuration
variable "container_registry_name" {
  type        = string
  description = "Name of the Azure Container Registry (will be made globally unique)"
}

variable "acr_admin_enabled" {
  description = "Turn on the shared admin account of a registry created by this module. Nothing in the module needs it: images are pulled with the managed identity."
  type        = bool
  default     = false
  nullable    = false
}

variable "use_custom_registry" {
  type        = bool
  description = "Whether to use a custom container registry instead of the public GitHub registry"
  default     = false
}

variable "existing_registry_server" {
  type        = string
  description = "Existing container registry server URL (used when use_custom_registry is false)"
}

variable "container_use_azure_monitor_logs" {
  description = "Route Container Apps console and system logs through Azure Monitor diagnostic settings."
  type        = bool
  default     = false
}

variable "container_environment_name" {
  type        = string
  description = "Name of the Container Apps Environment"
  default     = "reportmate-env"
}

variable "frontend_container_name" {
  type        = string
  description = "Name of the frontend container app"
  default     = "reportmate-web-app-prod"
}

variable "api_container_name" {
  type        = string
  description = "Name of the API container app"
  default     = "reportmate-functions-api"
}

variable "frontend_image_name" {
  type        = string
  description = "Name of the frontend container image (without registry prefix)"
  default     = "reportmate"
}

variable "api_image_name" {
  type        = string
  description = "Name of the API container image (without registry prefix)"
  default     = "reportmate-api"
}

variable "container_image" {
  type        = string
  description = "Deprecated: has no effect. The web image is <registry>/<frontend_image_name>:<frontend_image_tag>."
  default     = null
}

# A warning rather than a validation error, so configurations that still set the
# variable keep applying.
check "container_image_has_no_effect" {
  assert {
    condition     = var.container_image == null
    error_message = "container_image is deprecated and has no effect: remove it. Set frontend_image_name and frontend_image_tag to choose the web image."
  }
}

variable "allowed_domains" {
  type        = string
  description = <<-EOT
    Comma-separated email domains permitted to sign in, e.g.
    "example.edu,alumni.example.edu". Required and deliberately without a
    default: the application treats an empty allow-list as "permit every
    domain", so a blank default would silently open sign-in to any tenant,
    and a populated one would hardcode somebody else's organisation.
  EOT
}

# Environment Configuration
variable "environment" {
  type        = string
  description = "Deployment environment (dev, prod, or both)"
  default     = "prod"
  validation {
    condition     = contains(["dev", "prod", "both"], var.environment)
    error_message = "Environment must be 'dev', 'prod', or 'both'."
  }
}

variable "deploy_dev" {
  type        = bool
  description = "Deploy development container app"
  default     = false
}

variable "deploy_prod" {
  type        = bool
  description = "Deploy production container app"
  default     = true
}

# Networking Configuration
variable "enable_custom_domain" {
  type        = bool
  description = "Enable custom domain configuration with Azure Front Door"
  default     = false
}

variable "custom_domain_name" {
  type        = string
  description = "Custom domain name for the frontend (e.g., reportmate.example.com)"
  default     = ""
}

variable "frontdoor_name" {
  type        = string
  description = "Name of the Azure Front Door profile"
  default     = "reportmate-frontdoor"
}

# Client Authentication Configuration
variable "client_passphrases" {
  type        = string
  description = "Comma-separated list of client passphrases for restricted access"
  default     = ""
  sensitive   = true
}

variable "api_internal_secret" {
  type        = string
  description = "Shared secret for internal container-to-container API authentication (frontend to API). Set in terraform.tfvars (gitignored)."
  sensitive   = true
}

variable "kiosk_tokens" {
  type        = string
  description = "Comma-separated kiosk viewer tokens (label:token) that /kiosk exchanges for a read-only session. Empty disables kiosk sessions."
  sensitive   = true
  default     = ""
}

variable "enable_machine_groups" {
  type        = bool
  description = "Enable per-machine-group passphrase authentication"
  default     = false
}

variable "enable_business_units" {
  type        = bool
  description = "Enable business units for organizational access control"
  default     = false
}

# Tags
variable "tags" {
  type        = map(string)
  description = "A map of tags to assign to the resources"
  default = {
    Environment = "production"
    Project     = "ReportMate"
    ManagedBy   = "Terraform"
  }
}

# =================================================================
# AUTHENTICATION CONFIGURATION
# =================================================================

variable "auth_sign_in_audience" {
  type        = string
  description = "Who can sign in to the application"
  default     = "AzureADMyOrg"
  validation {
    condition = contains([
      "AzureADMyOrg",
      "AzureADMultipleOrgs",
      "AzureADandPersonalMicrosoftAccount",
      "PersonalMicrosoftAccount"
    ], var.auth_sign_in_audience)
    error_message = "Sign in audience must be one of: AzureADMyOrg, AzureADMultipleOrgs, AzureADandPersonalMicrosoftAccount, PersonalMicrosoftAccount."
  }
}

variable "auth_providers" {
  type        = list(string)
  description = "List of enabled authentication providers"
  default     = ["azure-ad"]
  validation {
    condition = alltrue([
      for provider in var.auth_providers : contains([
        "azure-ad",
        "google",
        "credentials"
      ], provider)
    ])
    error_message = "Auth providers must be one of: azure-ad, google."
  }
}

variable "default_auth_provider" {
  type        = string
  description = "Default authentication provider"
  default     = "azure-ad"
}

variable "allowed_auth_domains" {
  type        = list(string)
  description = "Deprecated and ignored. Use allowed_domains."
  default     = []
}

check "deprecated_auth_settings" {
  assert {
    condition     = length(var.allowed_auth_domains) == 0
    error_message = "allowed_auth_domains is deprecated and ignored: remove it and set allowed_domains."
  }

  assert {
    condition     = !contains(var.auth_providers, "credentials") && var.default_auth_provider != "credentials"
    error_message = "The \"credentials\" sign-in provider is deprecated and ignored: the dashboard does not have it."
  }
}

variable "require_email_verification" {
  type        = bool
  description = "Whether to require email verification for certain providers"
  default     = false
}

variable "auth_client_secret_expiry" {
  type        = string
  description = "Expiry date for the Entra ID client secret (RFC3339 format)"
  default     = null
}

variable "nextauth_secret" {
  type        = string
  description = "NextAuth session encryption secret (will be auto-generated if not provided)"
  default     = null
  sensitive   = true
}

variable "enable_key_vault" {
  type        = bool
  description = "Enable Azure Key Vault for secure secret storage"
  default     = true
}

variable "key_vault_name" {
  type        = string
  description = "Name of the Azure Key Vault for secret storage"
}

# Entra ID Configuration
variable "azure_ad_client_id" {
  type        = string
  description = "Entra ID application (client) ID"
}

variable "azure_ad_tenant_id" {
  type        = string
  description = "Entra ID tenant (directory) ID"
}

# DevOps Configuration
variable "devops_resource_infrasec_group_object_id" {
  type        = string
  description = "Object ID of the DevOps Resource Infrastructure Security group"
}

variable "enable_devops_group_key_vault_admin" {
  type        = bool
  description = "Grant devops_resource_infrasec_group_object_id Key Vault Administrator on the Key Vault"
  default     = true
}

variable "key_vault_access_group_object_id" {
  type        = string
  description = "Object ID of a group granted Key Vault Secrets Officer on the Key Vault (optional)"
  default     = null
}

# API Image Configuration
variable "frontend_image_tag" {
  type        = string
  description = "Tag for the frontend container image"
  default     = "latest"
}

variable "api_image_tag" {
  type        = string
  description = "Tag for the API container image"
  default     = "latest"
}

# App Ownership and Security
variable "app_owners" {
  type        = list(string)
  description = "List of email addresses for app owners"
  default     = []
}

variable "authorized_groups" {
  type        = list(string)
  description = "List of Entra ID group IDs authorized for sign-in"
  default     = []
}

variable "admin_principal_ids" {
  type        = list(string)
  description = "Entra ID principal object IDs (users or groups) granted the Administrator app role. Required to perform destructive actions in the web app such as deleting devices."
  default     = []
}

# ---------------------------------------------------------------------------
# OIDC API bearer auth (Phase 2 — separate ReportMate API app registration)
# ---------------------------------------------------------------------------

variable "enable_oidc_api" {
  type        = bool
  description = "Create the ReportMate API app registration and wire OIDC bearer auth env into the API container. No-op when false — enabling it creates Entra objects and turns on bearer auth."
  default     = false
}

variable "oidc_reader_principal_ids" {
  type        = list(string)
  description = "Entra object IDs (users, groups, or service principals) granted the ReportMate.Read API role."
  default     = []
}

variable "oidc_ingest_principal_ids" {
  type        = list(string)
  description = "Entra object IDs granted the ReportMate.Ingest API role (telemetry submission)."
  default     = []
}

variable "oidc_admin_principal_ids" {
  type        = list(string)
  description = "Entra object IDs granted the ReportMate.Admin API role (full access)."
  default     = []
}
variable "auth_secret_rotation_version" {
  description = "Change this version to replace the web application's Entra client credential"
  type        = string
  default     = "initial"
}

# Retiring the Azure hosting once the deployment runs elsewhere. Both stay true for a
# deployment that runs here.
#
# enable_database = false removes the PostgreSQL server and the maintenance job that
# cleans it. It needs api_proxy_upstream, so the API container app has somewhere to go.
#
# deploy_frontend = false removes the web container app; Front Door then has to point
# at frontdoor_origin_fqdn. It also needs enable_custom_domain and custom_domain_name,
# because the sign-in URLs are built from that name.
variable "enable_database" {
  type        = bool
  description = "Create the PostgreSQL server and its maintenance job."
  default     = true
}

variable "deploy_frontend" {
  type        = bool
  description = "Create the web dashboard container app."
  default     = true
}

# Moving the deployment to another host while keeping its public names.
#
# frontdoor_origin_fqdn points the Front Door origin somewhere other than the web
# container app, so the custom domain serves a dashboard hosted elsewhere.
#
# api_proxy_upstream turns the API container app into a reverse proxy to that URL.
# Clients configured with the container app's own hostname keep working while they are
# repointed. The deploy pipeline sets the proxy image (Caddy), since it owns the image tag.
variable "frontdoor_origin_fqdn" {
  type        = string
  description = "Front Door origin host name. Empty uses the web container app."
  default     = ""

  validation {
    condition     = var.frontdoor_origin_fqdn == "" || can(regex("^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$", var.frontdoor_origin_fqdn))
    error_message = "frontdoor_origin_fqdn must be a bare host name, with no scheme, port or path."
  }
}

variable "api_proxy_upstream" {
  type        = string
  description = "When set (https://host), the API container app only proxies to this URL."
  default     = ""

  validation {
    condition     = var.api_proxy_upstream == "" || startswith(var.api_proxy_upstream, "https://")
    error_message = "api_proxy_upstream must be an https:// URL."
  }
}

variable "storage_sas_expiration_period" {
  description = "SAS validity period for the ingestion and Functions accounts in d.hh:mm:ss format. Longer requests are logged. Null leaves the policies unconfigured."
  type        = string
  default     = null
}

variable "storage_entra_only" {
  description = "Disable Shared Key and prefer Microsoft Entra authentication on the ingestion storage account. The Terraform identity needs Azure Storage data-plane access to manage the ingestion queue."
  type        = bool
  default     = false
  nullable    = false
}

variable "event_retention_days" {
  type        = number
  description = "Days of events the nightly database maintenance job keeps."
  default     = 30
}

variable "maintenance_schedule_cron" {
  type        = string
  description = "Cron schedule, in UTC, for the database maintenance job."
  default     = "0 2 * * *"
}
