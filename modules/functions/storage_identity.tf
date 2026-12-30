resource "azurerm_user_assigned_identity" "storage" {
  count = var.create_storage_identity ? 1 : 0

  name                = "${var.function_app_name}-storage"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_role_assignment" "storage_identity_data" {
  for_each = var.create_storage_identity ? {
    blob  = "Storage Blob Data Owner"
    table = "Storage Table Data Contributor"
  } : {}

  scope                = azurerm_storage_account.functions.id
  role_definition_name = each.value
  principal_type       = "ServicePrincipal"
  principal_id         = azurerm_user_assigned_identity.storage[0].principal_id
}
