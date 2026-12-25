mock_provider "azurerm" {}
mock_provider "azuread" {}
mock_provider "random" {}

variables {
  resource_group_name            = "example"
  location                       = "eastus"
  container_registry_name        = "example"
  managed_identity_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/example-resources/providers/Microsoft.ManagedIdentity/userAssignedIdentities/example"
  managed_identity_principal_id  = "example"
  managed_identity_client_id     = "example"
  database_url                   = "example"
  app_insights_connection_string = "example"
  log_analytics_workspace_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/example-resources/providers/Microsoft.OperationalInsights/workspaces/example"
  client_passphrases             = "example"
  api_internal_secret            = "example"
  database_host                  = "example"
  database_name                  = "example"
  database_username              = "example"
  database_password              = "example"
  existing_registry_server       = "example"
}

run "defaults_are_unchanged" {
  command = plan

  module {
    source = "./modules/containers"
  }

  assert {
    condition     = azurerm_container_app.api_functions.template[0].container[0].cpu == 2 && azurerm_container_app.api_functions.template[0].container[0].memory == "4Gi"
    error_message = "The API container must default to 2 vCPU and 4 GiB."
  }

  assert {
    condition     = !contains(azurerm_container_app.api_functions.template[0].container[0].env[*].name, "LOG_LEVEL")
    error_message = "LOG_LEVEL must stay unset by default."
  }
}

run "settings_reach_the_container" {
  command = plan

  module {
    source = "./modules/containers"
  }

  variables {
    api_cpu       = 1
    api_memory    = "2Gi"
    api_log_level = "WARNING"
  }

  assert {
    condition     = azurerm_container_app.api_functions.template[0].container[0].cpu == 1 && azurerm_container_app.api_functions.template[0].container[0].memory == "2Gi"
    error_message = "api_cpu and api_memory must reach the API container."
  }

  assert {
    condition     = contains([for e in azurerm_container_app.api_functions.template[0].container[0].env : "${e.name}=${e.value}" if e.name == "LOG_LEVEL"], "LOG_LEVEL=WARNING")
    error_message = "api_log_level must reach the API container."
  }
}

run "unknown_log_level_is_refused" {
  command = plan

  module {
    source = "./modules/containers"
  }

  variables {
    api_log_level = "LOUD"
  }

  expect_failures = [var.api_log_level]
}

run "sign_in_settings_reach_the_dashboard" {
  command = plan

  module {
    source = "./modules/containers"
  }

  variables {
    auth_providers        = ["azure-ad", "google"]
    default_auth_provider = "google"
    allowed_domains       = "example.com"
    deploy_frontend       = true
    deploy_prod           = true
  }

  assert {
    condition = alltrue([
      for pair in ["AUTH_PROVIDERS=azure-ad,google", "DEFAULT_AUTH_PROVIDER=google", "ALLOWED_DOMAINS=example.com"] :
      contains([for e in azurerm_container_app.frontend_prod_main[0].template[0].container[0].env : "${e.name}=${coalesce(e.value, "-")}"], pair)
    ])
    error_message = "auth_providers, default_auth_provider and allowed_domains must reach the dashboard container."
  }
}
