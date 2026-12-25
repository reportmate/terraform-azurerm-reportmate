mock_provider "azurerm" {}
mock_provider "azuread" {
  mock_data "azuread_client_config" {
    defaults = {
      object_id = "00000000-0000-0000-0000-000000000000"
      tenant_id = "00000000-0000-0000-0000-000000000000"
    }
  }
}
mock_provider "azapi" {}
mock_provider "random" {}
mock_provider "null" {}

variables {
  allowed_domains     = "example.com"
  db_password         = "example-password-1234"
  client_passphrases  = "example"
  api_internal_secret = "example"
  nextauth_secret     = "example"
  deploy_frontend     = false
  enable_key_vault    = false

  resource_group_name                      = "example"
  location                                 = "eastus"
  container_registry_name                  = "example"
  existing_registry_server                 = "example.azurecr.io"
  key_vault_name                           = "example"
  azure_ad_client_id                       = "00000000-0000-0000-0000-000000000000"
  azure_ad_tenant_id                       = "00000000-0000-0000-0000-000000000000"
  devops_resource_infrasec_group_object_id = "00000000-0000-0000-0000-000000000000"
}

run "default_web_image_is_the_published_name" {
  command = plan

  variables {
    deploy_frontend = true
  }

  assert {
    condition     = var.container_image == "ghcr.io/reportmate/web:latest"
    error_message = "The default web image must be the one reportmate-app-web publishes."
  }
}
