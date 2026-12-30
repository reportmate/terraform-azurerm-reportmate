mock_provider "azurerm" {}
mock_provider "azapi" {}

variables {
  resource_group_name            = "example-resources"
  location                       = "eastus"
  function_app_name              = "example-alerts"
  api_base_url                   = "https://api.example.com"
  client_passphrases             = "example"
  app_insights_connection_string = "InstrumentationKey=11111111-1111-4111-8111-111111111111"
}

run "default_creates_no_storage_identity_or_grants" {
  command = plan

  module {
    source = "./modules/functions"
  }

  assert {
    condition     = length(azurerm_user_assigned_identity.storage) == 0 && length(azurerm_role_assignment.storage_identity_data) == 0
    error_message = "The default must not introduce a storage identity or data access."
  }
}

run "storage_identity_is_prepared_without_switching_app_authentication" {
  command = plan

  module {
    source = "./modules/functions"
  }

  variables {
    create_storage_identity = true
  }

  assert {
    condition = azurerm_user_assigned_identity.storage[0].name == "example-alerts-storage" && tomap({
      for service, grant in azurerm_role_assignment.storage_identity_data : service => grant.role_definition_name
    }) == tomap({ blob = "Storage Blob Data Owner", table = "Storage Table Data Contributor" })
    error_message = "The dedicated identity must have exactly the Blob and Table data roles."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.main.storage_authentication_type == "StorageAccountConnectionString"
    error_message = "Provisioning the identity must preserve deployment authentication."
  }
}

run "storage_authentication_uses_dedicated_identity" {
  command = plan

  module {
    source = "./modules/functions"
  }

  variables {
    create_storage_identity = true
    use_storage_identity    = true
    user_assigned_identity = {
      id           = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/example-resources/providers/Microsoft.ManagedIdentity/userAssignedIdentities/example-app"
      client_id    = "22222222-2222-4222-8222-222222222222"
      principal_id = "33333333-3333-4333-8333-333333333333"
    }
  }

  assert {
    condition = (
      azurerm_function_app_flex_consumption.main.storage_authentication_type == "UserAssignedIdentity" &&
      azurerm_function_app_flex_consumption.main.storage_access_key == null &&
      azurerm_function_app_flex_consumption.main.identity[0].type == "UserAssigned"
    )
    error_message = "Flex must use managed identity for the deployment package and retain the app identity type."
  }

  assert {
    condition = (
      !contains(keys(azurerm_function_app_flex_consumption.main.app_settings), "AzureWebJobsStorage") &&
      azurerm_function_app_flex_consumption.main.app_settings["AzureWebJobsStorage__credential"] == "managedidentity" &&
      contains(keys(azurerm_function_app_flex_consumption.main.app_settings), "REPORTMATE_STORAGE_CLIENT_ID") &&
      azurerm_function_app_flex_consumption.main.app_settings["AZURE_CLIENT_ID"] == var.user_assigned_identity.client_id
    )
    error_message = "Host and SDK storage must use the dedicated configuration and leave the app's default client ID in place."
  }
}

run "storage_authentication_without_provisioning_is_refused" {
  command = plan

  module {
    source = "./modules/functions"
  }

  variables {
    use_storage_identity = true
  }

  expect_failures = [azurerm_function_app_flex_consumption.main]
}

run "storage_authentication_overrides_are_refused" {
  command = plan

  module {
    source = "./modules/functions"
  }

  variables {
    create_storage_identity = true
    use_storage_identity    = true
    additional_app_settings = { "AzureWebJobsStorage" = "example-legacy-storage" }
  }

  expect_failures = [azurerm_function_app_flex_consumption.main]
}
