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

run "default_retains_publishing_behavior" {
  command = plan

  module {
    source = "./modules/functions"
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.main.webdeploy_publish_basic_authentication_enabled
    error_message = "The default must retain existing SCM publishing behavior."
  }
}

run "explicit_disable_persists_in_the_app_resource" {
  command = plan

  module {
    source = "./modules/functions"
  }

  variables {
    webdeploy_basic_authentication_enabled = false
  }

  assert {
    condition     = !azurerm_function_app_flex_consumption.main.webdeploy_publish_basic_authentication_enabled
    error_message = "A disabled SCM input must disable Basic authentication on the Function App."
  }
}
