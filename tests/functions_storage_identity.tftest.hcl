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
