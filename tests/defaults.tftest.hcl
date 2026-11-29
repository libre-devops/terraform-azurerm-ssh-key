# Tests for the module. azurerm is mocked (no credentials, no cloud); the tls provider runs for real
# so ephemeral key generation is exercised. command = apply is used so the ephemeral resource opens
# and the write-only vault path executes; the secret metadata and timeouts runs check the plan:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {
  # The read-back data source must return a PARSEABLE ssh-rsa key: the Azure resource's provider-side
  # validation parses public_key, so the default random-string mock would fail it.
  mock_data "azurerm_key_vault_secret" {
    defaults = {
      value = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example"
    }
  }
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"
  tags              = { Environment = "tst" }
  key_vault_id      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.KeyVault/vaults/kv-ldo-uks-tst-001"
}

# The secure default: an ephemerally generated key lands as two write-only vault secrets plus the
# Azure resource fed from the read-back public half. No tls resource exists in state at all.
run "generated_key_defaults" {
  command = apply

  variables {
    ssh_keys = {
      ssh_app_key = {}
    }
  }

  assert {
    condition     = azurerm_key_vault_secret.private_key["ssh_app_key"].name == "ssh-app-key"
    error_message = "The private secret name should default to the key name with underscores dashed."
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["ssh_app_key"].name == "ssh-app-key-pub"
    error_message = "The public secret name should default to the private name with a -pub suffix."
  }

  assert {
    condition     = azurerm_key_vault_secret.private_key["ssh_app_key"].value_wo_version == 1
    error_message = "value_wo_version should default to 1."
  }

  assert {
    condition     = azurerm_key_vault_secret.private_key["ssh_app_key"].content_type == "application/x-pem-file"
    error_message = "The private secret content type should default to the PEM media type."
  }

  assert {
    condition     = startswith(azurerm_ssh_public_key.this["ssh_app_key"].public_key, "ssh-rsa ")
    error_message = "The Azure resource should carry the public key read back from the vault."
  }

  assert {
    condition     = azurerm_ssh_public_key.this["ssh_app_key"].tags["Environment"] == "tst"
    error_message = "Module tags should apply to the Azure resource."
  }
}

# Bring your own: only the Azure resource exists, no secrets and no vault needed.
run "byo_public_key" {
  command = apply

  variables {
    key_vault_id = null
    ssh_keys = {
      byo-key = {
        public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example"
      }
    }
  }

  assert {
    condition     = length(azurerm_key_vault_secret.private_key) == 0 && length(azurerm_key_vault_secret.public_key) == 0
    error_message = "A bring-your-own key should create no secrets."
  }

  assert {
    condition     = length(azurerm_ssh_public_key.this) == 1
    error_message = "The Azure SSH public key resource should be created."
  }
}

# Generated key with the vault storage options exercised.
run "secret_options" {
  command = apply

  variables {
    ssh_keys = {
      rotated = {
        rsa_bits               = 2048
        secret_name            = "ssh-rotated-custom"
        secret_format          = "openssh"
        secret_content_type    = "text/plain"
        secret_expiration_date = "2027-01-01T00:00:00Z"
        value_wo_version       = 2
      }
    }
  }

  assert {
    condition     = azurerm_key_vault_secret.private_key["rotated"].name == "ssh-rotated-custom"
    error_message = "An explicit secret_name should be used."
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["rotated"].name == "ssh-rotated-custom-pub"
    error_message = "The public secret should follow the explicit private name."
  }

  assert {
    condition     = azurerm_key_vault_secret.private_key["rotated"].value_wo_version == 2 && azurerm_key_vault_secret.public_key["rotated"].value_wo_version == 2
    error_message = "The rotation version should apply to both halves."
  }
}

# Generating without a vault fails the plan: generated key material has nowhere safe to live.
run "rejects_generated_without_vault" {
  command = plan

  variables {
    key_vault_id = null
    ssh_keys = {
      nowhere = {}
    }
  }

  # The deferred data source never evaluates once the secrets' preconditions fail, so only the two
  # secret resources report.
  expect_failures = [
    azurerm_key_vault_secret.private_key,
    azurerm_key_vault_secret.public_key,
  ]
}

# ED25519 end to end: the provider's client-side public_key validation accepts ssh-ed25519 (BYO
# carries a real ed25519 key through the Azure resource), and generation accepts the algorithm.
run "ed25519_supported" {
  command = apply

  variables {
    ssh_keys = {
      byo-ed = {
        public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMYVf/be1JH06E7HqRjPvFq8uvTBtXqOtEhvONICACzt probe"
      }
      generated-ed = {
        algorithm = "ED25519"
      }
    }
  }

  assert {
    condition     = startswith(azurerm_ssh_public_key.this["byo-ed"].public_key, "ssh-ed25519 ")
    error_message = "A bring-your-own ed25519 key should pass the provider's public_key validation."
  }

  assert {
    condition     = length(azurerm_key_vault_secret.private_key) == 1 && azurerm_key_vault_secret.private_key["generated-ed"].name == "generated-ed"
    error_message = "The generated ed25519 key should land in the vault like any other."
  }
}

# An unknown algorithm is rejected by variable validation.
run "rejects_unknown_algorithm" {
  command = plan

  variables {
    ssh_keys = {
      dsa = { algorithm = "DSA" }
    }
  }

  expect_failures = [var.ssh_keys]
}

# Weak RSA sizes are rejected by variable validation.
run "rejects_weak_rsa" {
  command = plan

  variables {
    ssh_keys = {
      weak = { rsa_bits = 1024 }
    }
  }

  expect_failures = [var.ssh_keys]
}

# The public key is latched on the Azure resource and replaced only through key_revision: the rotation
# knob for generated keys, a hash of the key for bring-your-own. Anything else (a routine tag update
# that defers the read-back to apply) must leave the key, and so every VM using it, untouched.
run "key_revision_tracks_rotation_and_byo" {
  command = apply

  variables {
    ssh_keys = {
      generated-key = { value_wo_version = 3 }
      byo-key = {
        public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example"
      }
    }
  }

  assert {
    condition     = terraform_data.key_revision["generated-key"].output == "3"
    error_message = "A generated key's revision should follow value_wo_version."
  }

  assert {
    condition     = terraform_data.key_revision["byo-key"].output == sha256(var.ssh_keys["byo-key"].public_key)
    error_message = "A bring-your-own key's revision should follow the key itself."
  }
}

# The secrets' metadata defaults: a PEM content type on the private half, text/plain on the public
# half, and no expiry or not-before date unless the caller sets one (see the ssh_keys description).
run "secret_metadata_defaults" {
  command = plan

  variables {
    ssh_keys = {
      ssh_app_key = {}
    }
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["ssh_app_key"].content_type == "text/plain"
    error_message = "The public secret content type should default to text/plain."
  }

  assert {
    condition = alltrue([
      azurerm_key_vault_secret.private_key["ssh_app_key"].expiration_date == null,
      azurerm_key_vault_secret.private_key["ssh_app_key"].not_before_date == null,
      azurerm_key_vault_secret.public_key["ssh_app_key"].expiration_date == null,
      azurerm_key_vault_secret.public_key["ssh_app_key"].not_before_date == null,
    ])
    error_message = "No secret should get an expiry or not-before date unless the caller sets one."
  }
}

# The public half takes the private half's dates unless it is given its own, so both halves of the
# pair share one validity window.
run "public_secret_follows_private_dates" {
  command = plan

  variables {
    ssh_keys = {
      follows = {
        secret_expiration_date = "2027-01-01T00:00:00Z"
        secret_not_before_date = "2026-01-01T00:00:00Z"
      }
      own_dates = {
        secret_expiration_date        = "2027-01-01T00:00:00Z"
        public_secret_expiration_date = "2028-01-01T00:00:00Z"
        public_secret_not_before_date = "2026-06-01T00:00:00Z"
        public_secret_content_type    = "application/octet-stream"
      }
    }
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["follows"].expiration_date == "2027-01-01T00:00:00Z" && azurerm_key_vault_secret.public_key["follows"].not_before_date == "2026-01-01T00:00:00Z"
    error_message = "The public secret should follow the private secret's expiry and not-before dates."
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["own_dates"].expiration_date == "2028-01-01T00:00:00Z" && azurerm_key_vault_secret.public_key["own_dates"].not_before_date == "2026-06-01T00:00:00Z"
    error_message = "public_secret_expiration_date and public_secret_not_before_date should reach the public secret."
  }

  assert {
    condition     = azurerm_key_vault_secret.private_key["own_dates"].expiration_date == "2027-01-01T00:00:00Z" && azurerm_key_vault_secret.private_key["own_dates"].not_before_date == null
    error_message = "The public secret's own dates should leave the private secret's alone."
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["own_dates"].content_type == "application/octet-stream"
    error_message = "public_secret_content_type should reach the public secret."
  }
}

run "timeouts_reach_resources" {
  command = plan

  variables {
    ssh_keys = {
      generated = {
        timeouts               = { create = "45m", delete = "40m" }
        secret_timeouts        = { create = "15m" }
        public_secret_timeouts = { update = "20m" }
      }
    }
  }

  assert {
    condition     = azurerm_ssh_public_key.this["generated"].timeouts.create == "45m" && azurerm_ssh_public_key.this["generated"].timeouts.delete == "40m"
    error_message = "timeouts should reach the Azure SSH public key resource."
  }

  assert {
    condition     = azurerm_ssh_public_key.this["generated"].timeouts.read == null && azurerm_ssh_public_key.this["generated"].timeouts.update == null
    error_message = "Timeouts the caller leaves out should stay unset, so the provider's defaults apply."
  }

  assert {
    condition     = azurerm_key_vault_secret.private_key["generated"].timeouts.create == "15m"
    error_message = "secret_timeouts should reach the private secret."
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["generated"].timeouts.update == "20m" && azurerm_key_vault_secret.public_key["generated"].timeouts.create == null
    error_message = "public_secret_timeouts should reach the public secret, and only it."
  }
}

run "timeouts_unset_by_default" {
  command = plan

  variables {
    ssh_keys = {
      generated = {}
    }
  }

  assert {
    condition = alltrue([
      azurerm_ssh_public_key.this["generated"].timeouts.create == null,
      azurerm_key_vault_secret.private_key["generated"].timeouts.create == null,
      azurerm_key_vault_secret.public_key["generated"].timeouts.create == null,
    ])
    error_message = "No timeout should be set unless the caller sets one."
  }
}

# azurerm takes value_wo_version as an integer, so a fractional one fails the plan here.
run "rejects_fractional_value_wo_version" {
  command = plan

  variables {
    ssh_keys = {
      generated = { value_wo_version = 1.5 }
    }
  }

  expect_failures = [var.ssh_keys]
}

# Setting a date on a generated key later (as a 4.x deployment that set secret_expiration_date sees
# on upgrade, when the public half starts to follow it) updates the secrets' metadata in place and
# leaves the Azure resource, and so every VM using the key, alone.
run "dates_before" {
  command = apply

  variables {
    ssh_keys = {
      dated = {}
    }
  }
}

run "dates_after_leave_azure_key_alone" {
  command = apply

  variables {
    ssh_keys = {
      dated = { secret_expiration_date = "2027-01-01T00:00:00Z" }
    }
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["dated"].expiration_date == "2027-01-01T00:00:00Z"
    error_message = "The public secret should take the new expiry."
  }

  assert {
    condition     = azurerm_ssh_public_key.this["dated"].id == run.dates_before.ids["dated"]
    error_message = "A date change should not replace the Azure SSH public key resource."
  }

  assert {
    condition     = azurerm_key_vault_secret.public_key["dated"].id == run.dates_before.public_key_secret_ids["dated"]
    error_message = "A date change should update the public secret in place, not replace it."
  }
}
