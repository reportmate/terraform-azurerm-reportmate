# Random suffix for unique resource names
resource "random_id" "container_suffix" {
  byte_length = 4
}

# Extract image name and tag from container_image variable
locals {
  # Extract image name and tag from the full image path
  # e.g., "myregistry.azurecr.io/reportmate-web:latest" -> "reportmate-web:latest"
  image_name_tag = var.use_custom_registry ? (
    length(split("/", var.container_image)) > 1 ?
    split("/", var.container_image)[length(split("/", var.container_image)) - 1] :
    var.container_image
  ) : var.container_image

  # Compute site URL values - use custom domain if enabled, otherwise derive from container environment
  # Note: We can't use the container app's own FQDN here (self-reference), so we use the environment pattern

  # Site URL: custom domain takes priority, then compute from environment default domain
  site_hostname = var.enable_custom_domain && var.custom_domain_name != "" ? var.custom_domain_name : (
    var.default_site_url != "" ? var.default_site_url : "${var.frontend_container_name}.${azurerm_container_app_environment.main.default_domain}"
  )
  site_url = "https://${local.site_hostname}"
}

# Container Registry (optional - only if using custom registry)
resource "azurerm_container_registry" "acr" {
  count               = var.use_custom_registry ? 1 : 0
  name                = var.container_registry_name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = "Basic"
  admin_enabled       = var.acr_admin_enabled

  tags = var.tags
}

# Container Apps Environment
resource "azurerm_container_app_environment" "main" {
  name                       = var.container_environment_name
  resource_group_name        = var.resource_group_name
  location                   = var.location
  logs_destination           = var.use_azure_monitor_logs ? "azure-monitor" : null
  log_analytics_workspace_id = var.use_azure_monitor_logs ? null : var.log_analytics_workspace_id

  tags = var.tags
}

resource "azurerm_monitor_diagnostic_setting" "container_app_logs" {
  count                          = var.use_azure_monitor_logs ? 1 : 0
  name                           = "container-app-logs"
  target_resource_id             = azurerm_container_app_environment.main.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "ContainerAppConsoleLogs"
  }

  enabled_log {
    category = "ContainerAppSystemLogs"
  }
}

# =================================================================
# FRONTEND WEB APP CONTAINER - Next.js Application (Production)
# NOTE: The full production container is defined below as frontend_prod_main
# =================================================================

# =================================================================
# FRONTEND WEB APP CONTAINER - Next.js Application (Production)
# Complete production setup with authentication and Key Vault integration
# =================================================================

# Production Frontend Container App for ReportMate Next.js Web Dashboard
resource "azurerm_container_app" "frontend_prod_main" {
  count                        = var.deploy_frontend && (var.deploy_prod || var.environment == "prod" || var.environment == "both") ? 1 : 0
  name                         = var.frontend_container_name
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = var.resource_group_name
  revision_mode                = "Single"

  # Assign managed identity to Container App for Key Vault access and ACR
  identity {
    type         = "UserAssigned"
    identity_ids = [var.managed_identity_id]
  }

  lifecycle {
    ignore_changes = [
      container_app_environment_id, # Ignore case sensitivity changes in Azure resource IDs
      # Image tag is owned by the deploy pipeline, which pushes immutable tags
      # straight to the container app with `az containerapp update`. Terraform must
      # not revert them to the tfvars value on every plan. Do not remove this:
      # without it, each apply rolls the running image back.
      template[0].container[0].image,
    ]
  }

  # The frontend carried the same three values in plain `env` as the API did,
  # including the full Postgres connection string with the password in it --
  # `az containerapp show` on this app printed database credentials to anyone
  # with Reader on the resource group. Same fix, same reasoning as on the API.
  secret {
    name  = "db-url"
    value = var.database_url
  }

  secret {
    name  = "client-passphrase"
    value = var.client_passphrases
  }

  secret {
    name  = "api-internal-secret"
    value = var.api_internal_secret
  }

  secret {
    name  = "kiosk-tokens"
    value = var.kiosk_tokens
  }

  template {
    container {
      name   = "container"
      image  = var.use_custom_registry ? "${azurerm_container_registry.acr[0].login_server}/${var.frontend_image_name}:${var.frontend_image_tag}" : "${var.existing_registry_server}/${var.frontend_image_name}:${var.frontend_image_tag}"
      cpu    = 0.5   # More CPU for production
      memory = "1Gi" # More memory for production

      env {
        name  = "NODE_ENV"
        value = "production"
      }

      env {
        name        = "DATABASE_URL"
        secret_name = "db-url"
      }

      # Internal API URL for server-side calls (container-to-container within same environment)
      # Uses internal DNS: http://<container-app-name> - traffic stays within Container Apps environment
      env {
        name  = "API_BASE_URL"
        value = "http://${var.api_container_name}"
      }

      # External API URL for client-side browser calls (must use HTTPS external URL)
      env {
        name  = "NEXT_PUBLIC_API_BASE_URL"
        value = "https://${azurerm_container_app.api_functions.ingress[0].fqdn}"
      }

      # Shared secret for internal container-to-container API authentication
      env {
        name        = "API_INTERNAL_SECRET"
        secret_name = "api-internal-secret"
      }

      # Kiosk viewer tokens: /kiosk exchanges one for a read-only display session
      env {
        name        = "KIOSK_TOKENS"
        secret_name = "kiosk-tokens"
      }

      env {
        name  = "PORT"
        value = "3000"
      }

      env {
        name  = "HOSTNAME"
        value = "0.0.0.0"
      }

      env {
        name  = "HOST"
        value = local.site_hostname
      }

      env {
        name  = "NEXT_PUBLIC_SITE_URL"
        value = local.site_url
      }

      env {
        name  = "NEXT_PUBLIC_URL"
        value = local.site_url
      }

      # Authentication secrets from Key Vault (if available)
      dynamic "env" {
        for_each = var.key_vault_uri != null && var.auth_secrets != null ? [1] : []
        content {
          name        = "NEXTAUTH_SECRET"
          secret_name = var.auth_secrets.nextauth_secret_name
        }
      }

      dynamic "env" {
        for_each = var.key_vault_uri != null && var.auth_secrets != null ? [1] : []
        content {
          name        = "AZURE_AD_CLIENT_SECRET"
          secret_name = var.auth_secrets.client_secret_name
        }
      }

      # Authentication non-sensitive environment variables
      env {
        name  = "AZURE_AD_CLIENT_ID"
        value = var.auth_client_id
      }

      env {
        name  = "NEXT_PUBLIC_AZURE_AD_CLIENT_ID"
        value = var.auth_client_id
      }

      env {
        name  = "AZURE_AD_TENANT_ID"
        value = var.auth_tenant_id
      }

      env {
        name  = "AUTH_PROVIDERS"
        value = "azure-ad"
      }

      env {
        name  = "DEFAULT_AUTH_PROVIDER"
        value = "azure-ad"
      }

      env {
        name  = "ALLOWED_DOMAINS"
        value = var.allowed_domains
      }

      env {
        name  = "REQUIRE_EMAIL_VERIFICATION"
        value = "false"
      }

      env {
        name  = "NEXTAUTH_URL"
        value = local.site_url
      }

      env {
        name  = "NEXTAUTH_URL_INTERNAL"
        value = local.site_url
      }

      env {
        name  = "AUTH_TRUST_HOST"
        value = "true"
      }

      # Authentication secrets from Key Vault (if available)
      dynamic "env" {
        for_each = var.key_vault_uri != null && var.auth_secrets != null ? [1] : []
        content {
          name        = "NEXTAUTH_SECRET"
          secret_name = var.auth_secrets.nextauth_secret_name
        }
      }

      env {
        name  = "VERCEL_URL"
        value = local.site_hostname
      }

      env {
        name  = "NEXT_PUBLIC_VERCEL_URL"
        value = local.site_hostname
      }

      env {
        name        = "REPORTMATE_PASSPHRASE"
        secret_name = "client-passphrase"
      }

      env {
        name  = "NEXT_PUBLIC_AUTO_SSO"
        value = "false"
      }

      # Version tracking environment variables
      env {
        name  = "CONTAINER_IMAGE_TAG"
        value = var.frontend_image_tag
      }

      env {
        name  = "BUILD_TIME"
        value = formatdate("YYYY-MM-DD'T'hh:mm:ss'Z'", timestamp())
      }

      env {
        name  = "BUILD_ID"
        value = substr(var.frontend_image_tag, length(var.frontend_image_tag) - 7, 7)
      }

      # NEXT_PUBLIC version tracking (exposed to client)
      env {
        name  = "NEXT_PUBLIC_VERSION"
        value = var.frontend_image_tag
      }

      env {
        name  = "NEXT_PUBLIC_BUILD_ID"
        value = substr(var.frontend_image_tag, length(var.frontend_image_tag) - 7, 7)
      }

      env {
        name  = "NEXT_PUBLIC_BUILD_TIME"
        value = formatdate("YYYY-MM-DD'T'hh:mm:ss'Z'", timestamp())
      }

      # Azure Managed Identity Client ID (for Key Vault access)
      env {
        name  = "AZURE_CLIENT_ID"
        value = var.managed_identity_client_id
      }

      # Add startup and liveness probes
      startup_probe {
        transport = "HTTP"
        port      = 3000
        path      = "/"

        failure_count_threshold = 3
        initial_delay           = 10
        interval_seconds        = 10
        timeout                 = 5
      }

      liveness_probe {
        transport = "HTTP"
        port      = 3000
        path      = "/"

        failure_count_threshold = 3
        initial_delay           = 30
        interval_seconds        = 30
        timeout                 = 5
      }

      readiness_probe {
        transport = "HTTP"
        port      = 3000
        path      = "/"

        failure_count_threshold = 3
        interval_seconds        = 10
        timeout                 = 5
        success_count_threshold = 1
      }
    }

    min_replicas = 1 # Always keep at least one instance for prod
    max_replicas = 5 # Higher max replicas for prod
  }

  ingress {
    allow_insecure_connections = false
    external_enabled           = true
    target_port                = 3000

    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  # Key Vault secrets configuration
  dynamic "secret" {
    for_each = var.key_vault_uri != null && var.auth_secrets != null ? [
      {
        name                = var.auth_secrets.nextauth_secret_name
        identity            = var.managed_identity_id
        key_vault_secret_id = "${var.key_vault_uri}secrets/${var.auth_secrets.nextauth_secret_name}"
      },
      {
        name                = var.auth_secrets.client_secret_name
        identity            = var.managed_identity_id
        key_vault_secret_id = "${var.key_vault_uri}secrets/${var.auth_secrets.client_secret_name}"
      }
    ] : []

    content {
      name                = secret.value.name
      identity            = secret.value.identity
      key_vault_secret_id = secret.value.key_vault_secret_id
    }
  }

  # Use managed identity for ACR authentication
  # When use_custom_registry = true, use the created ACR
  # When use_custom_registry = false, use the existing registry server
  dynamic "registry" {
    for_each = var.use_custom_registry ? [1] : []
    content {
      server   = azurerm_container_registry.acr[0].login_server
      identity = var.managed_identity_id
    }
  }

  dynamic "registry" {
    for_each = var.use_custom_registry ? [] : [1]
    content {
      server   = var.existing_registry_server
      identity = var.managed_identity_id
    }
  }

  tags = merge(var.tags, {
    Environment = "production"
  })
}

# ACR Role Assignments (only if using custom registry)
resource "azurerm_role_assignment" "container_acr_pull" {
  count                = var.use_custom_registry ? 1 : 0
  scope                = azurerm_container_registry.acr[0].id
  role_definition_name = "AcrPull"
  principal_id         = var.managed_identity_principal_id

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [azurerm_container_registry.acr]
}

resource "azurerm_role_assignment" "container_acr_push" {
  count                = var.use_custom_registry ? 1 : 0
  scope                = azurerm_container_registry.acr[0].id
  role_definition_name = "AcrPush"
  principal_id         = var.managed_identity_principal_id

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [azurerm_container_registry.acr]
}

# =================================================================
# API FUNCTIONS CONTAINER - FastAPI Application
# =================================================================
# CRITICAL CONFIGURATION WARNING
# external_enabled MUST be TRUE for Windows/Mac clients to check in!
# If set to false:
#   - Windows/Mac devices get 404 errors and cannot check in
#   - Frontend continues working (internal network), masking the issue
#   - Devices stop reporting for days/weeks before anyone notices
# See: infrastructure/modules/containers/TERRAFORM_DRIFT_EXTERNAL_ACCESS.md
# =================================================================

# API Functions Container App for ReportMate FastAPI Backend
locals {
  api_proxy = var.api_proxy_upstream != ""
}

resource "azurerm_container_app" "api_functions" {
  name                         = var.api_container_name
  resource_group_name          = var.resource_group_name
  container_app_environment_id = azurerm_container_app_environment.main.id
  revision_mode                = "Single"

  # Assign managed identity to Container App
  identity {
    type         = "UserAssigned"
    identity_ids = [var.managed_identity_id]
  }

  # External ingress for API endpoints
  # external_enabled MUST be true - do not change!
  ingress {
    external_enabled = true # MUST be true for Windows/Mac client check-ins
    target_port      = 8000
    transport        = "auto"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }

    # CORS configuration for browser-side API calls
    # Required for frontend to make direct browser requests to API
    # Note: Frontend URL constructed from environment default domain to avoid circular dependency
    cors {
      allow_credentials_enabled = true
      allowed_headers           = ["*"]
      allowed_methods           = ["GET", "POST", "PUT", "DELETE", "OPTIONS"]
      allowed_origins = compact([
        # Frontend container app URL (uses environment default domain pattern)
        "https://${var.frontend_container_name}.${azurerm_container_app_environment.main.default_domain}",
        # Custom domain (if enabled)
        var.enable_custom_domain && var.custom_domain_name != "" ? "https://${var.custom_domain_name}" : null,
      ])
      exposed_headers    = []
      max_age_in_seconds = 3600
    }
  }

  # Use managed identity for ACR authentication
  registry {
    server   = var.use_custom_registry ? azurerm_container_registry.acr[0].login_server : var.existing_registry_server
    identity = var.managed_identity_id
  }

  # Database connection as secure secret
  secret {
    name  = "db-url"
    value = "postgresql://${var.database_username}:${urlencode(var.database_password)}@${var.database_host}:5432/${var.database_name}?sslmode=require"
  }

  # These three were plain `env` values, which means `az containerapp show`
  # printed a Web PubSub access key, the client passphrase and the internal
  # service secret in full to anyone holding Reader on the resource group.
  # db-url above had the pattern right and the other three simply never
  # adopted it. Reading a secret now needs a separate, separately-authorised
  # call rather than falling out of a routine resource dump.
  #
  # Container Apps secrets rather than Key Vault references: all three values
  # are already Terraform variables, and the vault is itself populated from
  # those same variables, so a reference would add indirection without keeping
  # anything extra out of state. It is worth doing once the vault stops being
  # conditional on enable_key_vault -- but the exposure being closed here is
  # the resource dump, and that closes either way.
  secret {
    name  = "client-passphrase"
    value = var.client_passphrases
  }

  secret {
    name  = "api-internal-secret"
    value = var.api_internal_secret
  }

  template {
    container {
      name   = "api"
      image  = var.use_custom_registry ? "${azurerm_container_registry.acr[0].login_server}/${var.api_image_name}:${var.api_image_tag}" : "${var.existing_registry_server}/${var.api_image_name}:${var.api_image_tag}"
      cpu    = local.api_proxy ? 0.25 : 2.0
      memory = local.api_proxy ? "0.5Gi" : "4Gi"

      # Proxy mode: the image is Caddy, set by the deploy pipeline, and the
      # container forwards everything to the upstream with its Host header.
      command = local.api_proxy ? ["caddy"] : null
      args    = local.api_proxy ? ["reverse-proxy", "--from", ":8000", "--to", var.api_proxy_upstream, "--change-host-header"] : null

      # Database connection from secure secret
      env {
        name        = "DATABASE_URL"
        secret_name = "db-url"
      }

      # Application Insights connection
      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = var.app_insights_connection_string
      }

      # Client passphrase for Windows client authentication
      env {
        name        = "REPORTMATE_PASSPHRASE"
        secret_name = "client-passphrase"
      }

      # Environment indicator
      env {
        name  = "ENVIRONMENT"
        value = "production"
      }

      # Internal API secret for container-to-container authentication (frontend to API)
      env {
        name        = "API_INTERNAL_SECRET"
        secret_name = "api-internal-secret"
      }

      # Federated OIDC bearer auth (provider-agnostic SSO). Inert unless
      # ENABLE_OIDC_AUTH is true AND issuers/audience are non-empty.
      env {
        name  = "ENABLE_OIDC_AUTH"
        value = tostring(var.enable_oidc_auth)
      }

      env {
        name  = "OIDC_ISSUERS"
        value = var.oidc_issuers
      }

      env {
        name  = "OIDC_AUDIENCE"
        value = var.oidc_audience
      }

      # Postgres connection pool sizing. Total fleet demand is
      # api_db_pool_max * api_max_replicas and is bounded against the server's
      # max_connections by the precondition below.
      env {
        name  = "DB_POOL_MAX"
        value = tostring(var.api_db_pool_max)
      }

      env {
        name  = "DB_POOL_MIN"
        value = tostring(var.api_db_pool_min)
      }

      # Both probes previously targeted /api/v1/health, which borrows a pooled
      # connection and runs SELECT 1 on every call. The API exposes two
      # purpose-built endpoints instead, and they are what these should have
      # been using:
      #
      #   /api/v1/health/live   no dependencies, async, answered on the event
      #                         loop -- cannot queue behind busy worker threads
      #   /api/v1/health/ready  checks the database, 503 when unreachable
      #
      # Liveness keeps the protection added after 2026-07-20, when replicas
      # whose pools had filled with dead connections stayed in rotation serving
      # 500s until someone restarted the revision by hand: a process that is up
      # but cannot answer at all still fails this and is recycled. What it no
      # longer does is kill a healthy replica because the database was briefly
      # slow. That case belongs to readiness, which drains rather than kills.
      #
      # Timeouts go to 10s from 5s, and readiness tolerates 3 failures rather
      # than 2. At the old budget a replica was pulled from rotation unless it
      # answered within 5s twice running, which produced 4,241 ReplicaUnhealthy
      # events in 3 days and 2,568 container starts in 7 -- an in-flight ingest
      # blocked the event loop for longer than the probe would wait. The API
      # change removes the blocking; this removes the hair trigger that turned
      # any slow moment into a rescale.
      liveness_probe {
        transport               = "HTTP"
        path                    = "/api/v1/health/live"
        port                    = 8000
        initial_delay           = 20
        interval_seconds        = 20
        timeout                 = 10
        failure_count_threshold = 3
      }

      # Readiness gates traffic rather than killing the replica, so a pool that
      # is briefly unable to reach the database drains out of the load balancer
      # instead of returning errors to clients.
      readiness_probe {
        transport               = "HTTP"
        path                    = "/api/v1/health/ready"
        port                    = 8000
        interval_seconds        = 10
        timeout                 = 10
        failure_count_threshold = 3
        success_count_threshold = 1
      }
    }

    # Scaling configuration (always keep at least 1 instance)
    min_replicas = var.api_min_replicas
    max_replicas = var.api_max_replicas

    # Declared rather than left to the platform default. With no rule at all
    # Container Apps applies its own HTTP rule, which is invisible in the plan,
    # absent from every review, and free to change under us on a platform
    # upgrade. Naming it makes the number one that has to be edited on purpose.
    #
    # That default is 10 concurrent requests per replica, and it was reached
    # almost immediately once requests started taking seconds rather than
    # milliseconds: the app sat at max_replicas in most hours while CPU averaged
    # 0.83% of its allocation, paying for five replicas' worth of allocated vCPU
    # to do nothing but wait.
    #
    # The value is tied to api_db_pool_max rather than written as a literal,
    # because that is the actual capacity constraint. A replica can work that
    # many handlers at once, each holding one pooled connection, so it is
    # precisely the point at which a replica is genuinely full and a second one
    # earns its cost. Tying the two together also stops them drifting apart.
    #
    # Concurrency is what this workload queues on: a check-in holds a worker for
    # as long as its body takes to arrive and its modules take to write, and the
    # Postgres server behind it is IOPS-bound before it is CPU-bound. A CPU or
    # memory rule would scale out after the queue had already formed.
    http_scale_rule {
      name                = "http-concurrency"
      concurrent_requests = tostring(var.api_db_pool_max)
    }
  }

  # Workaround for Azure's API cache returning old resource group casing
  lifecycle {
    # Every replica opens its own pool, so a fully scaled-out API must still fit
    # inside max_connections with the reserve intact. Fail the plan rather than
    # discover the ceiling when autoscale hits it under load.
    precondition {
      condition     = var.api_db_pool_max * var.api_max_replicas <= var.db_max_connections - var.db_connection_reserve
      error_message = "API pool demand (api_db_pool_max * api_max_replicas) exceeds usable Postgres connections (db_max_connections - db_connection_reserve). Lower the pool or replica count, or raise max_connections on the server."
    }

    ignore_changes = [
      container_app_environment_id, # Ignore changes to environment ID due to Azure API cache
      # Image tag is owned by the deploy pipeline, which mirrors the API image
      # into ACR and pushes the tag with `az containerapp update`. Terraform must
      # not revert it to the tfvars value on every plan. Do not remove this:
      # without it, each apply rolls the running image back.
      template[0].container[0].image,
    ]
  }

  tags = merge(var.tags, {
    Purpose = "API"
  })
}
