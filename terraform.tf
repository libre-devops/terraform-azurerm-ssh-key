terraform {
  # 1.11 is the floor for the write-only (value_wo) private key handling.
  required_version = ">= 1.11.0, < 2.0.0"

  required_providers {
    azurerm = {
      source = "hashicorp/azurerm"
      # 5.0.0 has every argument the module sets, value_wo and value_wo_version included.
      version = ">= 5.0.0, < 6.0.0"
    }
    tls = {
      source = "hashicorp/tls"
      # 4.1.0 is where the tls provider gained the ephemeral tls_private_key.
      version = ">= 4.1.0, < 5.0.0"
    }
  }
}
