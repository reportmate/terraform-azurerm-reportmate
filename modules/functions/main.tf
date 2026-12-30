# Azure Functions App for ReportMate
# Storage alerts and other scheduled functions


locals {
  uses_user_assigned_identity = var.user_assigned_identity != null
  uses_storage_identity       = var.create_storage_identity && var.use_storage_identity
  attached_identities = concat(
    local.uses_user_assigned_identity ? [var.user_assigned_identity.id] : [],
    local.uses_storage_identity ? [azurerm_user_assigned_identity.storage[0].id] : []
  )
  storage_app_settings = local.uses_storage_identity ? {
    "AzureWebJobsStorage__blobServiceUri"  = azurerm_storage_account.functions.primary_blob_endpoint
    "AzureWebJobsStorage__queueServiceUri" = azurerm_storage_account.functions.primary_queue_endpoint
    "AzureWebJobsStorage__tableServiceUri" = azurerm_storage_account.functions.primary_table_endpoint
    "AzureWebJobsStorage__credential"      = "managedidentity"
    "AzureWebJobsStorage__clientId"        = azurerm_user_assigned_identity.storage[0].client_id
    "REPORTMATE_STORAGE_BLOB_URL"          = azurerm_storage_account.functions.primary_blob_endpoint
    "REPORTMATE_STORAGE_TABLE_URL"         = azurerm_storage_account.functions.primary_table_endpoint
    "REPORTMATE_STORAGE_CLIENT_ID"         = azurerm_user_assigned_identity.storage[0].client_id
    } : {
    "AzureWebJobsStorage" = azurerm_storage_account.functions.primary_connection_string
  }
}

# Storage account for Functions App (required for Azure Functions)
resource "azurerm_storage_account" "functions" {
  name                            = "${replace(var.function_app_name, "-", "")}storage"
  resource_group_name             = var.resource_group_name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  allow_nested_items_to_be_public = false

  dynamic "sas_policy" {
    for_each = var.storage_sas_expiration_period == null ? [] : [var.storage_sas_expiration_period]
    content {
      expiration_period = sas_policy.value
      expiration_action = "Log"
    }
  }

  tags = var.tags
}

# Blob data access for the deployment's administrators group. Management-plane
# ownership of the account does not imply data-plane access, so both roles are
# granted explicitly.
resource "azurerm_role_assignment" "storage_blob_data_contributor" {
  count                = var.storage_data_owners_group_object_id != null ? 1 : 0
  scope                = azurerm_storage_account.functions.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_type       = "Group"
  principal_id         = var.storage_data_owners_group_object_id
}

resource "azurerm_role_assignment" "storage_blob_data_owner" {
  count                = var.storage_data_owners_group_object_id != null ? 1 : 0
  scope                = azurerm_storage_account.functions.id
  role_definition_name = "Storage Blob Data Owner"
  principal_type       = "Group"
  principal_id         = var.storage_data_owners_group_object_id
}

# Table Storage for render farm alert aggregation
# render_alerts_receive upserts per-machine rows here; render_alerts_digest
# reads them at 04:15 UTC to build the daily Teams message.
resource "azurerm_storage_table" "render_alerts" {
  name                 = "renderalerts"
  storage_account_name = azurerm_storage_account.functions.name
}

# App Service Plan (Flex Consumption — replaces retired Linux Y1 Consumption).
# Renamed from "<app>-plan": Y1->FC1 is not an in-place SKU change, so a fresh
# plan is created and the old one destroyed.
resource "azurerm_service_plan" "functions" {
  name                = "${var.function_app_name}-flex-plan"
  resource_group_name = var.resource_group_name
  location            = var.location
  os_type             = "Linux"
  sku_name            = var.sku_name

  tags = var.tags
}

# Flex Consumption requires a dedicated blob container for the deployment package.
resource "azurerm_storage_container" "deployments" {
  name               = "deployments"
  storage_account_id = azurerm_storage_account.functions.id
}

# Durable copy of usage_history. Every other table is a current-state snapshot
# a device re-reports on its next check-in; usage_history is the one record
# that cannot be re-collected, and the database keeps 35 days of backups. The
# archive function exports each closed month here as gzip CSV, plus a rolling
# snapshot of the open month, so losing the server loses at most a day of it.
resource "azurerm_storage_container" "usage_archive" {
  name               = "usage-archive"
  storage_account_id = azurerm_storage_account.functions.id
}

# Function App (Flex Consumption, Python 3.11)
resource "azurerm_function_app_flex_consumption" "main" {
  name                = var.function_app_name
  resource_group_name = var.resource_group_name
  location            = var.location
  service_plan_id     = azurerm_service_plan.functions.id
  https_only          = true

  # The package connection and host storage settings are managed separately.
  storage_container_type            = "blobContainer"
  storage_container_endpoint        = "${azurerm_storage_account.functions.primary_blob_endpoint}${azurerm_storage_container.deployments.name}"
  storage_authentication_type       = local.uses_storage_identity ? "UserAssignedIdentity" : "StorageAccountConnectionString"
  storage_user_assigned_identity_id = local.uses_storage_identity ? azurerm_user_assigned_identity.storage[0].id : null
  storage_access_key                = local.uses_storage_identity ? null : azurerm_storage_account.functions.primary_access_key

  runtime_name    = "python"
  runtime_version = "3.11"

  instance_memory_in_mb                          = 512
  maximum_instance_count                         = 40
  webdeploy_publish_basic_authentication_enabled = var.webdeploy_basic_authentication_enabled

  site_config {
    http2_enabled                          = var.http2_enabled
    application_insights_connection_string = var.app_insights_connection_string

    dynamic "cors" {
      for_each = length(var.cors_allowed_origins) == 0 ? [] : [var.cors_allowed_origins]
      content {
        allowed_origins = cors.value
      }
    }
  }

  # Application settings / environment variables
  app_settings = merge(
    {
      "PYTHON_ENABLE_WORKER_EXTENSIONS" = "1"
      "AzureWebJobsFeatureFlags"        = "EnableWorkerIndexing"

      # ReportMate API Configuration
      "REPORTMATE_API_URL"    = var.api_base_url
      "REPORTMATE_PASSPHRASE" = trimspace(split(",", var.client_passphrases)[0])
      "REPORTMATE_API_KEY"    = trimspace(split(",", var.client_passphrases)[0])

      # Default Teams webhook (optional - set if you want alerts)
      "TEAMS_WEBHOOK_URL" = var.teams_webhook_url

      # Render alerts table (used by render_alerts_receive / render_alerts_digest)
      "RENDER_ALERTS_TABLE" = azurerm_storage_table.render_alerts.name
      # Blob container the usage_history archive function writes to (same
      # account as AzureWebJobsStorage, so no extra credential is needed).
      "USAGE_ARCHIVE_CONTAINER" = azurerm_storage_container.usage_archive.name

      "APPLICATIONINSIGHTS_DISABLE_DEPENDENCY_TRACKING" = "true"
    },
    # Additional indexed Teams webhooks: TEAMS_WEBHOOK_1, TEAMS_WEBHOOK_2, ...
    { for idx, url in var.teams_webhooks : "TEAMS_WEBHOOK_${idx + 1}" => url },
    # With no system-assigned identity, DefaultAzureCredential has no default to
    # fall back to, so name the user-assigned one.
    local.uses_user_assigned_identity ? { "AZURE_CLIENT_ID" = var.user_assigned_identity.client_id } : {},
    local.storage_app_settings,
    var.additional_app_settings
  )

  identity {
    type = local.uses_user_assigned_identity ? "UserAssigned" : (
      local.uses_storage_identity ? "SystemAssigned, UserAssigned" : "SystemAssigned"
    )
    identity_ids = length(local.attached_identities) == 0 ? null : local.attached_identities
  }

  lifecycle {
    precondition {
      condition     = !var.use_storage_identity || var.create_storage_identity
      error_message = "Provision the dedicated storage identity before configuring the app to use it."
    }
    precondition {
      condition = !local.uses_storage_identity || !anytrue([
        for key in keys(var.additional_app_settings) :
        lower(key) == "azurewebjobsstorage" ||
        startswith(lower(key), "azurewebjobsstorage__") ||
        lower(key) == "deployment_storage_connection_string" ||
        contains(["reportmate_storage_blob_url", "reportmate_storage_table_url", "reportmate_storage_client_id"], lower(key))
      ])
      error_message = "Additional app settings cannot override the managed identity storage configuration."
    }
  }

  depends_on = [azurerm_role_assignment.storage_identity_data]

  tags = var.tags
}

locals {
  identity_principal_id = (
    local.uses_user_assigned_identity
    ? var.user_assigned_identity.principal_id
    : azurerm_function_app_flex_consumption.main.identity[0].principal_id
  )
}

# Key Vault references resolve through the system-assigned identity unless the
# site says otherwise. The Flex Consumption resource has no argument for it, so
# set the site property directly.
resource "azapi_update_resource" "key_vault_reference_identity" {
  count = local.uses_user_assigned_identity ? 1 : 0

  type        = "Microsoft.Web/sites@2024-04-01"
  resource_id = azurerm_function_app_flex_consumption.main.id
  body = {
    properties = {
      keyVaultReferenceIdentity = var.user_assigned_identity.id
    }
  }
}

# Grant Functions App access to Key Vault (if provided).
# The vault is RBAC-authorized, so this must be a role assignment: an access
# policy on an RBAC vault grants nothing.
resource "azurerm_role_assignment" "functions_secrets" {
  count = var.key_vault_id != null ? 1 : 0

  scope                = var.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = local.identity_principal_id
  principal_type       = "ServicePrincipal"
}

# Read access to Key Vaults owned elsewhere (RBAC, not access policy)
resource "azurerm_role_assignment" "functions_external_secrets" {
  for_each = toset(var.external_secret_vault_ids)

  scope                = each.value
  role_definition_name = "Key Vault Secrets User"
  principal_id         = local.identity_principal_id
  principal_type       = "ServicePrincipal"
}
