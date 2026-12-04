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

run "default_keeps_existing_origins" {
  command = plan

  module {
    source = "./modules/functions"
  }

  assert {
    condition     = toset(azurerm_function_app_flex_consumption.main.site_config[0].cors[0].allowed_origins) == toset(["*"])
    error_message = "The default must preserve existing callers."
  }
}

run "empty_list_disallows_all_browser_origins" {
  command = plan

  module {
    source = "./modules/functions"
  }

  variables {
    cors_allowed_origins = []
  }

  assert {
    condition     = length(azurerm_function_app_flex_consumption.main.site_config[0].cors) == 0
    error_message = "An empty list must plan an empty Azure CORS allowlist."
  }
}

run "specific_browser_origins" {
  command = plan

  module {
    source = "./modules/functions"
  }

  variables {
    cors_allowed_origins = ["https://www.example.com"]
  }

  assert {
    condition     = toset(azurerm_function_app_flex_consumption.main.site_config[0].cors[0].allowed_origins) == toset(["https://www.example.com"])
    error_message = "An explicit allowlist must reach Azure."
  }
}
