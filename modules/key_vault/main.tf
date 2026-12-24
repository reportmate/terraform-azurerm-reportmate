# Azure Key Vault for ReportMate secret storage
terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.33"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.1"
    }
  }
}

# Get current client configuration
data "azurerm_client_config" "current" {}

# Create Key Vault
resource "azurerm_key_vault" "reportmate" {
  name                = var.key_vault_name
  location            = var.location
  resource_group_name = var.resource_group_name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = var.sku_name

  # Network access rules
  network_acls {
    bypass         = "AzureServices"
    default_action = var.default_network_action
    ip_rules       = var.allowed_ips
  }

  # RBAC for access control
  rbac_authorization_enabled = true

  # Security features
  purge_protection_enabled   = var.enable_purge_protection
  soft_delete_retention_days = var.soft_delete_retention_days

  tags = var.tags
}

# Grant access to the current user/service principal
resource "azurerm_role_assignment" "current_user" {
  scope                = azurerm_key_vault.reportmate.id
  role_definition_name = "Key Vault Administrator"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Grant access to managed identity for Container Apps to read secrets
resource "azurerm_role_assignment" "managed_identity" {
  scope                = azurerm_key_vault.reportmate.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = var.managed_identity_principal_id

  # Keep resource count known when an identity is being replaced.
  count = var.enable_managed_identity_access ? 1 : 0
}

# Grant access to DevOps Resource InfraSec group. Set
# enable_devops_group_key_vault_admin = false to drop this grant and give people
# access through key_vault_access_group_object_id instead.
resource "azurerm_role_assignment" "devops_group" {
  count                = var.enable_devops_group_key_vault_admin && var.devops_resource_infrasec_group_object_id != null ? 1 : 0
  scope                = azurerm_key_vault.reportmate.id
  role_definition_name = "Key Vault Administrator"
  principal_type       = "Group"
  principal_id         = var.devops_resource_infrasec_group_object_id
}

# Optional group of people who read and write the vault's secrets. Secrets
# Officer covers day-to-day secret work without the right to change the vault's
# role assignments.
resource "azurerm_role_assignment" "access_group" {
  count                = var.key_vault_access_group_object_id != null ? 1 : 0
  scope                = azurerm_key_vault.reportmate.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_type       = "Group"
  principal_id         = var.key_vault_access_group_object_id
}

# =================================================================
# KEY VAULT SECRETS - Infrastructure as Code
# =================================================================

# Database Configuration Secrets
resource "azurerm_key_vault_secret" "db_password" {
  name         = "db-password"
  value        = var.db_password
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "PostgreSQL database password for reportmate user"

  tags = merge(var.tags, {
    Purpose = "Database Authentication"
    Type    = "Password"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "postgres_server_name" {
  name         = "postgres-server-name"
  value        = var.postgres_server_name
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "PostgreSQL server name"

  tags = merge(var.tags, {
    Purpose = "Database Configuration"
    Type    = "ServerName"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "db_username" {
  name         = "db-username"
  value        = var.db_username
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "PostgreSQL database username"

  tags = merge(var.tags, {
    Purpose = "Database Configuration"
    Type    = "Username"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "db_name" {
  name         = "db-name"
  value        = var.db_name
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "PostgreSQL database name"

  tags = merge(var.tags, {
    Purpose = "Database Configuration"
    Type    = "DatabaseName"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Authentication Configuration Secrets
resource "azurerm_key_vault_secret" "azure_ad_client_id" {
  name         = "azure-ad-client-id"
  value        = var.azure_ad_client_id
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Azure AD application client ID"

  tags = merge(var.tags, {
    Purpose = "Azure AD Authentication"
    Type    = "ClientID"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "azure_ad_tenant_id" {
  name         = "azure-ad-tenant-id"
  value        = var.azure_ad_tenant_id
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Azure AD tenant ID"

  tags = merge(var.tags, {
    Purpose = "Azure AD Authentication"
    Type    = "TenantID"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Client Authentication Passphrase Secret
resource "azurerm_key_vault_secret" "client_passphrase" {
  name         = "client-passphrase"
  value        = var.client_passphrases
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Client authentication passphrase for Windows agents"

  tags = merge(var.tags, {
    Purpose = "Client Authentication"
    Type    = "Passphrase"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Internal API Authentication Secret (frontend -> API container-to-container)
resource "azurerm_key_vault_secret" "api_internal_secret" {
  name         = "api-internal-secret"
  value        = var.api_internal_secret
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Shared secret for internal container-to-container API authentication"

  tags = merge(var.tags, {
    Purpose = "Internal API Authentication"
    Type    = "SharedSecret"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Kiosk viewer tokens (read-only display sessions minted by /kiosk)
resource "azurerm_key_vault_secret" "kiosk_tokens" {
  name         = "kiosk-tokens"
  value        = var.kiosk_tokens
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Comma-separated label:token pairs for kiosk viewer sessions"

  tags = merge(var.tags, {
    Purpose = "Kiosk Viewer Sessions"
    Type    = "SharedSecret"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Security Group Object ID
resource "azurerm_key_vault_secret" "devops_group_object_id" {
  name         = "devops-group-object-id"
  value        = var.devops_resource_infrasec_group_object_id
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "DevOps Resource InfraSec group object ID for access control"

  tags = merge(var.tags, {
    Purpose = "Access Control"
    Type    = "GroupObjectID"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Custom Domain Configuration
resource "azurerm_key_vault_secret" "custom_domain_name" {
  name         = "custom-domain-name"
  value        = var.custom_domain_name
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Custom domain name for ReportMate frontend"

  tags = merge(var.tags, {
    Purpose = "Domain Configuration"
    Type    = "DomainName"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# NextAuth Secret (for session encryption)
resource "azurerm_key_vault_secret" "nextauth_secret" {
  name         = "nextauth-secret"
  value        = var.nextauth_secret != null ? var.nextauth_secret : random_password.nextauth_secret.result
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "NextAuth session encryption secret"

  tags = merge(var.tags, {
    Purpose = "Web Authentication"
    Type    = "Secret"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Generate NextAuth secret if not provided
resource "random_password" "nextauth_secret" {
  length  = 32
  special = true
}

# =================================================================
# AZURE SERVICE CONNECTION STRINGS
# These are dynamically retrieved from Azure services and stored
# in Key Vault for backup/portability when moving to new machines
# =================================================================

# Storage Account Connection String
resource "azurerm_key_vault_secret" "storage_connection_string" {
  count        = var.storage_connection_string != null ? 1 : 0
  name         = "storage-connection-string"
  value        = var.storage_connection_string
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Azure Storage Account connection string"

  tags = merge(var.tags, {
    Purpose = "Azure Storage"
    Type    = "ConnectionString"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Application Insights Connection String
resource "azurerm_key_vault_secret" "app_insights_connection_string" {
  count        = var.app_insights_connection_string != null ? 1 : 0
  name         = "appinsights-connection-string"
  value        = var.app_insights_connection_string
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Application Insights connection string for monitoring"

  tags = merge(var.tags, {
    Purpose = "Monitoring"
    Type    = "ConnectionString"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# API Base URL (for reference)
resource "azurerm_key_vault_secret" "api_base_url" {
  count        = var.api_base_url != null ? 1 : 0
  name         = "reportmate-api-base-url"
  value        = var.api_base_url
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "FastAPI container base URL"

  tags = merge(var.tags, {
    Purpose = "API Configuration"
    Type    = "URL"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# Frontend URL (for reference)
resource "azurerm_key_vault_secret" "frontend_url" {
  count        = var.frontend_url != null ? 1 : 0
  name         = "reportmate-frontend-url"
  value        = var.frontend_url
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Frontend container URL"

  tags = merge(var.tags, {
    Purpose = "Frontend Configuration"
    Type    = "URL"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# =================================================================
# MACOS CLIENT SIGNING SECRETS
# For code signing and notarization of macOS client
# =================================================================

resource "azurerm_key_vault_secret" "macdev_team_id" {
  count        = var.macdev_team_id != "" ? 1 : 0
  name         = "macdev-team-id"
  value        = var.macdev_team_id
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "macOS Team ID for code signing"

  tags = merge(var.tags, {
    Purpose = "macOS Client Signing"
    Type    = "TeamID"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "macdev_signing_identity_app" {
  count        = var.macdev_signing_identity_app != "" ? 1 : 0
  name         = "macdev-signing-identity-app"
  value        = var.macdev_signing_identity_app
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "macOS Developer ID Application for code signing"

  tags = merge(var.tags, {
    Purpose = "macOS Client Signing"
    Type    = "SigningIdentity"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "macdev_signing_identity_installer" {
  count        = var.macdev_signing_identity_installer != "" ? 1 : 0
  name         = "macdev-signing-identity-installer"
  value        = var.macdev_signing_identity_installer
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "macOS Developer ID Installer for PKG signing"

  tags = merge(var.tags, {
    Purpose = "macOS Client Signing"
    Type    = "SigningIdentity"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "macdev_notarization_apple_id" {
  count        = var.macdev_notarization_apple_id != "" ? 1 : 0
  name         = "macdev-notarization-apple-id"
  value        = var.macdev_notarization_apple_id
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Apple ID email for notarization"

  tags = merge(var.tags, {
    Purpose = "macOS Client Notarization"
    Type    = "AppleID"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "macdev_notarization_password" {
  count        = var.macdev_notarization_password != "" ? 1 : 0
  name         = "macdev-notarization-password"
  value        = var.macdev_notarization_password
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "App-specific password for Apple notarization"

  tags = merge(var.tags, {
    Purpose = "macOS Client Notarization"
    Type    = "Password"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

# =================================================================
# AUTHENTICATION & SSH SECRETS
# Additional secrets for Azure AD authentication and SSH access
# =================================================================

resource "azurerm_key_vault_secret" "auth_client_id" {
  count        = var.auth_client_id != "" ? 1 : 0
  name         = "auth-client-id"
  value        = var.auth_client_id
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Azure AD application (client) ID for authentication"

  tags = merge(var.tags, {
    Purpose = "Authentication"
    Type    = "ClientID"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "auth_client_secret" {
  count        = var.auth_client_secret != "" ? 1 : 0
  name         = "auth-client-secret"
  value        = var.auth_client_secret
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Azure AD client secret for authentication"

  tags = merge(var.tags, {
    Purpose = "Authentication"
    Type    = "ClientSecret"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "auth_tenant_id" {
  count        = var.auth_tenant_id != "" ? 1 : 0
  name         = "auth-tenant-id"
  value        = var.auth_tenant_id
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "Azure AD tenant ID for authentication"

  tags = merge(var.tags, {
    Purpose = "Authentication"
    Type    = "TenantID"
  })

  depends_on = [azurerm_role_assignment.current_user]
}

resource "azurerm_key_vault_secret" "ssh_password" {
  count        = var.ssh_password != "" ? 1 : 0
  name         = "ssh-password"
  value        = var.ssh_password
  key_vault_id = azurerm_key_vault.reportmate.id
  content_type = "SSH password for remote access"

  tags = merge(var.tags, {
    Purpose = "Remote Access"
    Type    = "Password"
  })

  depends_on = [azurerm_role_assignment.current_user]
}
