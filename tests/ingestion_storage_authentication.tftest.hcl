mock_provider "azurerm" {}
mock_provider "random" {}

variables {
  resource_group_name  = "example-resources"
  location             = "eastus"
  storage_account_name = "exampleingeststorage"
  use_exact_name       = true
}

run "default_retains_storage_authentication" {
  command = plan

  module {
    source = "./modules/storage"
  }

  assert {
    condition     = azurerm_storage_account.main.shared_access_key_enabled && !azurerm_storage_account.main.default_to_oauth_authentication
    error_message = "The default must retain the existing storage authentication settings."
  }
}

run "entra_only_updates_storage_authentication" {
  command = plan

  module {
    source = "./modules/storage"
  }

  variables {
    storage_entra_only = true
  }

  assert {
    condition     = !azurerm_storage_account.main.shared_access_key_enabled && azurerm_storage_account.main.default_to_oauth_authentication
    error_message = "Entra-only mode must disable Shared Key and prefer Microsoft Entra authentication."
  }

  assert {
    condition     = azurerm_storage_queue.ingest.name == "osquery-ingest"
    error_message = "Entra-only mode must preserve the ingestion queue."
  }
}
