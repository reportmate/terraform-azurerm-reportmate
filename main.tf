# ReportMate - Main Module
# This module provisions a complete ReportMate infrastructure on Azure

# Resource Group - Use existing
data "azurerm_resource_group" "rg" {
  name = var.resource_group_name
}

# Database Module
module "database" {
  count  = var.enable_database ? 1 : 0
  source = "./modules/database"

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  postgres_server_name     = var.postgres_server_name
  db_username              = var.db_username
  db_password              = var.db_password
  db_name                  = var.db_name
  db_sku_name              = var.db_sku_name
  db_storage_mb            = var.db_storage_mb
  db_max_connections       = var.db_max_connections
  db_backup_retention_days = var.db_backup_retention_days
  db_geo_redundant_backup  = var.db_geo_redundant_backup

  allowed_ips = var.allowed_ips
  tags        = var.tags
}

# With the database retired the API container app has nothing to connect to, so it is
# only allowed to stay as a proxy to wherever the deployment now runs.
locals {
  postgres_fqdn = var.enable_database ? module.database[0].postgres_fqdn : ""
}

resource "terraform_data" "retired_database_needs_proxy" {
  count = var.enable_database ? 0 : 1

  lifecycle {
    precondition {
      condition     = var.api_proxy_upstream != ""
      error_message = "enable_database = false needs api_proxy_upstream, or the API container app has no database."
    }
  }
}

moved {
  from = module.database
  to   = module.database[0]
}

moved {
  from = module.maintenance
  to   = module.maintenance[0]
}

# Storage Module
module "storage" {
  source = "./modules/storage"

  providers = {
    azurerm = azurerm.ingestion_storage
  }

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  storage_account_name          = var.storage_account_name
  use_exact_name                = true
  storage_tier                  = var.storage_tier
  storage_replication           = var.storage_replication
  storage_sas_expiration_period = var.storage_sas_expiration_period
  storage_entra_only            = var.storage_entra_only

  tags = var.tags
}

# Monitoring Module
module "monitoring" {
  source = "./modules/monitoring"

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  app_insights_name      = var.app_insights_name
  log_analytics_name     = var.log_analytics_name
  log_retention_days     = var.log_retention_days
  log_daily_quota_gb     = var.log_daily_quota_gb
  app_insights_daily_cap = var.app_insights_daily_cap

  tags = var.tags
}

# Container Apps discovers the workspace ARM ID by its customer ID. Use the
# Azure response's canonical casing so legacy logging is stable on refresh.
data "azapi_resource" "container_logs_workspace" {
  count                  = var.container_use_azure_monitor_logs ? 0 : 1
  type                   = "Microsoft.OperationalInsights/workspaces@2023-09-01"
  resource_id            = module.monitoring.log_analytics_id
  response_export_values = ["id"]
}

# Functions Module - Storage Alerts and Scheduled Tasks
module "functions" {
  count  = var.enable_functions ? 1 : 0
  source = "./modules/functions"

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  function_app_name                      = var.function_app_name
  http2_enabled                          = var.function_app_http2_enabled
  sku_name                               = var.function_app_sku
  cors_allowed_origins                   = var.function_app_cors_allowed_origins
  webdeploy_basic_authentication_enabled = var.function_app_webdeploy_basic_authentication_enabled
  storage_sas_expiration_period          = var.storage_sas_expiration_period
  create_storage_identity                = var.function_app_create_storage_identity
  use_storage_identity                   = var.function_app_use_storage_identity

  # API Configuration
  api_base_url       = var.api_base_url_override != "" ? var.api_base_url_override : module.containers.api_url
  client_passphrases = var.client_passphrases
  teams_webhook_url  = var.teams_webhook_url
  teams_webhooks     = var.teams_webhooks

  # Adopter-specific settings the module has no opinion about. The functions
  # module has always accepted these; the root module never passed them through,
  # so the only way to add one was `az`, which the next apply then erased.
  additional_app_settings = var.function_app_additional_settings

  # Monitoring
  app_insights_connection_string = module.monitoring.app_insights_connection_string

  # Key Vault access (optional)
  key_vault_id = var.enable_key_vault ? module.key_vault[0].key_vault_id : null

  # Vaults owned by another stack that this app's identity must read from.
  external_secret_vault_ids = var.function_app_external_secret_vault_ids

  user_assigned_identity = var.function_app_use_managed_identity ? {
    id           = module.identity.managed_identity_id
    client_id    = module.identity.managed_identity_client_id
    principal_id = module.identity.managed_identity_principal_id
  } : null

  # Blob data access for the deployment's administrators group.
  storage_data_owners_group_object_id = var.devops_resource_infrasec_group_object_id

  tags = var.tags
}

# Maintenance Module - Automated Database Cleanup
module "maintenance" {
  count  = var.enable_database ? 1 : 0
  source = "./modules/maintenance"

  resource_group_name          = data.azurerm_resource_group.rg.name
  location                     = data.azurerm_resource_group.rg.location
  container_app_environment_id = module.containers.container_app_environment_id

  acr_login_server    = module.containers.acr_login_server
  managed_identity_id = module.identity.managed_identity_id

  # Database connection
  db_host     = local.postgres_fqdn
  db_user     = var.db_username
  db_name     = var.db_name
  db_password = var.db_password

  # Configuration
  event_retention_days = var.event_retention_days
  schedule_cron        = var.maintenance_schedule_cron
}

# Identity Module
module "identity" {
  source = "./modules/identity"

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  managed_identity_name         = var.managed_identity_name
  existing_managed_identity_id  = var.existing_managed_identity_id
  create_managed_identity       = coalesce(var.create_managed_identity, var.existing_managed_identity_id == null)
  enable_pipeline_permissions   = var.enable_pipeline_permissions
  pipeline_service_principal_id = var.pipeline_service_principal_id

  # Dependencies
  storage_account_id = module.storage.storage_account_id
  app_insights_id    = module.monitoring.app_insights_id

  tags = var.tags
}

# The sign-in URLs come from the custom domain or the web container app. With neither
# there is no host to register in Entra ID. The .invalid name only keeps the provider's
# URL checks quiet so the precondition below is the one error; it is never applied.
locals {
  sign_in_base_url = var.enable_custom_domain && var.custom_domain_name != "" ? "https://${var.custom_domain_name}" : (
    var.deploy_frontend ? module.containers.frontend_url : "https://no-dashboard-url.invalid"
  )
}

resource "terraform_data" "frontend_url_needed" {
  count = var.deploy_frontend ? 0 : 1

  lifecycle {
    precondition {
      condition     = var.enable_custom_domain && var.custom_domain_name != ""
      error_message = "deploy_frontend = false needs enable_custom_domain = true and custom_domain_name, or there is no dashboard URL for sign-in."
    }
  }
}

# Authentication Module
module "auth" {
  source = "./modules/auth"

  # Application Configuration
  app_display_name = "ReportMate${var.environment != "prod" ? " (${title(var.environment)})" : ""}"
  homepage_url     = local.sign_in_base_url
  logout_url       = "${local.sign_in_base_url}/auth/signout"
  # OAuth Configuration
  redirect_uris = concat([
    # Production/Custom domain URLs
    "${local.sign_in_base_url}/api/auth/callback/azure-ad"
    ], var.environment != "prod" ? [
    # Development URLs for non-prod environments
    "http://localhost:3000/api/auth/callback/azure-ad"
  ] : [])

  # Security Settings
  app_role_assignment_required = var.environment == "prod" ? true : false
  grant_admin_consent          = var.environment == "dev" ? true : false # Auto-consent only in dev
  sign_in_audience             = var.auth_sign_in_audience

  # App Ownership
  app_owners = var.app_owners

  # Authorized Groups for Sign-in
  authorized_groups = var.authorized_groups

  # Principals (users or groups) granted the Administrator app role
  admin_principal_ids = var.admin_principal_ids

  # OIDC API bearer auth — separate ReportMate API app registration (no-op until enabled)
  enable_oidc_api           = var.enable_oidc_api
  oidc_reader_principal_ids = var.oidc_reader_principal_ids
  oidc_ingest_principal_ids = var.oidc_ingest_principal_ids
  oidc_admin_principal_ids  = var.oidc_admin_principal_ids

  # Authentication Configuration
  auth_providers             = var.auth_providers
  default_auth_provider      = var.default_auth_provider
  allowed_domains            = [for domain in split(",", var.allowed_domains) : trimspace(domain)]
  require_email_verification = var.require_email_verification

  # Secret Management (if Key Vault is enabled)
  enable_key_vault        = var.enable_key_vault
  key_vault_id            = var.enable_key_vault ? module.key_vault[0].key_vault_id : null
  client_secret_expiry    = var.auth_client_secret_expiry
  secret_rotation_version = var.auth_secret_rotation_version

  # Environment and Tagging
  environment  = var.environment
  tags         = var.tags
  azuread_tags = ["ReportMate", "Authentication", "Environment:${var.environment}"]
}

# Authentication configuration is now handled directly in the container app resource
# This eliminates the need for az CLI commands which violate the Terraform-only policy

# Optional Key Vault Module for secure secret storage
module "key_vault" {
  count  = var.enable_key_vault ? 1 : 0
  source = "./modules/key_vault"

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  key_vault_name = var.key_vault_name
  environment    = var.environment

  # Grant access to managed identity
  managed_identity_principal_id  = module.identity.managed_identity_principal_id
  enable_managed_identity_access = true

  # Grant access to DevOps Resource InfraSec group
  devops_resource_infrasec_group_object_id = var.devops_resource_infrasec_group_object_id
  enable_devops_group_key_vault_admin      = var.enable_devops_group_key_vault_admin

  # Optional group of people who read and write the vault's secrets
  key_vault_access_group_object_id = var.key_vault_access_group_object_id

  # Sensitive secrets to store in Key Vault
  db_password          = var.db_password
  postgres_server_name = var.postgres_server_name
  db_username          = var.db_username
  db_name              = var.db_name
  azure_ad_client_id   = var.azure_ad_client_id
  azure_ad_tenant_id   = var.azure_ad_tenant_id
  client_passphrases   = var.client_passphrases
  custom_domain_name   = var.custom_domain_name
  nextauth_secret      = var.nextauth_secret
  api_internal_secret  = var.api_internal_secret
  kiosk_tokens         = var.kiosk_tokens

  # Azure Service Connection Strings (for backup/portability)
  # Note: These are from modules that key_vault doesn't depend on
  storage_connection_string      = module.storage.storage_connection_string
  app_insights_connection_string = module.monitoring.app_insights_connection_string

  # URLs are NOT stored here to avoid circular dependencies
  # The restore script will get these from the current Azure resources

  tags = var.tags

  depends_on = [module.storage, module.monitoring]
}

# Containers Module
module "containers" {
  source = "./modules/containers"

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  container_registry_name    = var.container_registry_name
  use_custom_registry        = var.use_custom_registry
  acr_admin_enabled          = var.acr_admin_enabled
  existing_registry_server   = var.existing_registry_server
  container_environment_name = var.container_environment_name
  frontend_image_tag         = var.frontend_image_tag
  api_image_tag              = var.api_image_tag
  environment                = var.environment
  deploy_dev                 = var.deploy_dev
  deploy_prod                = var.deploy_prod
  deploy_frontend            = var.deploy_frontend

  # Container naming
  frontend_container_name = var.frontend_container_name
  api_container_name      = var.api_container_name
  frontend_image_name     = var.frontend_image_name
  api_image_name          = var.api_image_name

  # Dependencies
  managed_identity_id            = module.identity.managed_identity_id
  managed_identity_principal_id  = module.identity.managed_identity_principal_id
  managed_identity_client_id     = module.identity.managed_identity_client_id
  database_url                   = "postgresql://${var.db_username}:${urlencode(var.db_password)}@${local.postgres_fqdn}:5432/${var.db_name}?sslmode=require"
  app_insights_connection_string = module.monitoring.app_insights_connection_string
  log_analytics_workspace_id     = var.container_use_azure_monitor_logs ? module.monitoring.log_analytics_id : data.azapi_resource.container_logs_workspace[0].output.id
  use_azure_monitor_logs         = var.container_use_azure_monitor_logs

  # Database parameters (required by current module interface)
  database_host     = local.postgres_fqdn
  database_name     = var.db_name
  database_username = var.db_username
  database_password = var.db_password

  # Database connection pool budget (bounded against db_max_connections)
  api_db_pool_max    = var.api_db_pool_max
  api_db_pool_min    = var.api_db_pool_min
  api_min_replicas   = var.api_min_replicas
  api_max_replicas   = var.api_max_replicas
  api_cpu            = var.api_cpu
  api_memory         = var.api_memory
  api_log_level      = var.api_log_level
  api_proxy_upstream = var.api_proxy_upstream
  db_max_connections = var.db_max_connections

  # Client authentication
  client_passphrases  = var.client_passphrases
  api_internal_secret = var.api_internal_secret
  kiosk_tokens        = var.kiosk_tokens
  allowed_domains     = var.allowed_domains

  # Dashboard sign-in providers
  # The dashboard has no "credentials" sign-in, so it is not passed on.
  auth_providers        = length(setsubtract(var.auth_providers, ["credentials"])) > 0 ? [for p in var.auth_providers : p if p != "credentials"] : ["azure-ad"]
  default_auth_provider = var.default_auth_provider == "credentials" ? "azure-ad" : var.default_auth_provider

  # OIDC bearer auth env for the API container (issuer/audience come from the auth module)
  enable_oidc_auth = var.enable_oidc_api
  oidc_issuers     = module.auth.oidc_issuer
  oidc_audience    = module.auth.oidc_api_audience

  # Key Vault integration for secrets
  key_vault_uri = var.enable_key_vault ? module.key_vault[0].key_vault_uri : null
  auth_secrets = var.enable_key_vault ? {
    nextauth_secret_name = "nextauth-secret"
    client_secret_name   = "auth-client-secret"
  } : null

  # Authentication Configuration 
  auth_client_id = var.azure_ad_client_id
  auth_tenant_id = var.azure_ad_tenant_id

  # Custom domain configuration (for CORS)
  enable_custom_domain = var.enable_custom_domain
  custom_domain_name   = var.custom_domain_name

  tags = var.tags
}

# Networking Module (Front Door)
module "networking" {
  count = var.enable_custom_domain && var.custom_domain_name != "" ? 1 : 0

  source = "./modules/networking"

  resource_group_name = data.azurerm_resource_group.rg.name
  location            = data.azurerm_resource_group.rg.location

  frontdoor_name     = var.frontdoor_name
  custom_domain_name = var.custom_domain_name
  environment        = var.environment

  # Dependencies
  frontend_fqdn    = var.frontdoor_origin_fqdn != "" ? var.frontdoor_origin_fqdn : module.containers.frontend_fqdn
  api_app_hostname = module.containers.api_fqdn

  origin_certificate_check = var.frontdoor_origin_fqdn != ""

  tags = var.tags
}

# The auth module used to write its own copy of the nextauth-secret vault
# entry alongside the key_vault module's. Drop it from state without deleting
# the vault secret, which the key_vault module still manages.
removed {
  from = module.auth.azurerm_key_vault_secret.nextauth_secret

  lifecycle {
    destroy = false
  }
}
