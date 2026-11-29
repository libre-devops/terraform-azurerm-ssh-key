provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # SSH public key (the resource group needs none).
  resource_providers_to_register = [
    "Microsoft.Compute",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
