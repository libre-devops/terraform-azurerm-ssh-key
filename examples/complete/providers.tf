provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # SSH public keys and the vault their generated halves are written to.
  resource_providers_to_register = [
    "Microsoft.Compute",
    "Microsoft.KeyVault",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
