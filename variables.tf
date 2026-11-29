variable "key_vault_id" {
  description = "The Key Vault generated key material lives in: both halves are written as write-only secrets, and the public half is read back to feed the Azure resource. Required when any key is generated (bring-your-own keys need no vault)."
  type        = string
  default     = null
}

variable "location" {
  description = "Azure region for the SSH public key resources."
  type        = string
}

variable "resource_group_id" {
  description = "Resource id of the resource group to create the SSH public key resources in. The name is parsed from it (pass the rg module's ids output)."
  type        = string

  validation {
    condition     = try(provider::azurerm::parse_resource_id(var.resource_group_id).resource_type, "") == "resourceGroups"
    error_message = "resource_group_id must be a resource group id of the form /subscriptions/<sub>/resourceGroups/<name>."
  }
}

variable "ssh_keys" {
  description = <<DESC
The SSH keys to manage, keyed by the Azure SSH public key resource name. Two modes per entry:

- Bring your own: set public_key (ssh-rsa at 2048-bit or larger, or ssh-ed25519) and only the Azure
  public key resource is created; no private key exists anywhere.
- Generate (when public_key is null, the default): the key pair is generated EPHEMERALLY (never in
  plan or state) and both halves are written into key_vault_id through the provider's write-only
  value_wo argument; the public half is read back (public material, safe to persist) to create the
  Azure public key resource. algorithm picks RSA (default; size via rsa_bits, default 4096, minimum
  2048 per Azure) or ED25519. Rotation is one knob: bump value_wo_version and a freshly generated
  pair replaces both secrets and the Azure resource's key. The module deliberately exports NO private
  key material.

Generated-key attributes: algorithm and rsa_bits; secret_name (defaults to the key name with underscores dashed,
since vault secret names forbid underscores); public_secret_name (defaults to the private name with a
-pub suffix); secret_format for the private half (pem, openssh, or pkcs8; default pem);
secret_content_type (default application/x-pem-file) and public_secret_content_type (default
text/plain); secret_expiration_date / secret_not_before_date (RFC 3339, for example
2027-01-01T00:00:00Z); public_secret_expiration_date / public_secret_not_before_date (default: the
private half's dates, so both halves share one validity window); value_wo_version (bump to rotate the
pair). tags merge over the module tags on the Azure resource and the secrets.

No expiry is set by default. Key Vault treats a secret's expiry as informational (reads still work
after it), a fixed date in the module would go stale, and one worked out each run would rewrite the
secrets on every apply; rotating replaces the Azure resource and so every VM using the key, which is
the caller's decision. Set secret_expiration_date where a policy needs one, and the public half
follows it.

timeouts sets the Azure SSH public key resource's create, read, update and delete timeouts;
secret_timeouts and public_secret_timeouts set those of the private and public secrets. Each key left
unset uses the provider's default.
DESC

  type = map(object({
    public_key = optional(string)
    algorithm  = optional(string, "RSA")
    rsa_bits   = optional(number, 4096)

    secret_name                   = optional(string)
    public_secret_name            = optional(string)
    secret_format                 = optional(string, "pem")
    secret_content_type           = optional(string, "application/x-pem-file")
    public_secret_content_type    = optional(string, "text/plain")
    secret_expiration_date        = optional(string)
    secret_not_before_date        = optional(string)
    public_secret_expiration_date = optional(string)
    public_secret_not_before_date = optional(string)
    value_wo_version              = optional(number, 1)

    tags = optional(map(string))

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
    secret_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
    public_secret_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k in values(var.ssh_keys) : contains(["RSA", "ED25519"], k.algorithm)])
    error_message = "algorithm must be RSA or ED25519 (the two key types the Azure SSH public key resource accepts)."
  }

  validation {
    condition     = alltrue([for k in values(var.ssh_keys) : k.algorithm != "RSA" || k.rsa_bits >= 2048])
    error_message = "rsa_bits must be at least 2048 (the Azure SSH public key resource rejects smaller RSA keys)."
  }

  validation {
    condition     = alltrue([for k in values(var.ssh_keys) : contains(["pem", "openssh", "pkcs8"], k.secret_format)])
    error_message = "secret_format must be pem, openssh, or pkcs8."
  }

  validation {
    condition     = alltrue([for k in values(var.ssh_keys) : k.public_key == null || can(regex("^(ssh-rsa|ssh-ed25519) ", coalesce(k.public_key, "ssh-rsa ")))])
    error_message = "A supplied public_key must be in ssh-rsa or ssh-ed25519 format (the two key types the Azure SSH public key resource accepts)."
  }

  validation {
    # azurerm takes value_wo_version as an integer of at least 1.
    condition     = alltrue([for k in values(var.ssh_keys) : k.value_wo_version >= 1 && floor(k.value_wo_version) == k.value_wo_version])
    error_message = "value_wo_version must be a positive integer (start at 1 and increment to rotate)."
  }
}

variable "tags" {
  description = "Tags applied to every SSH public key resource (merged with any per-key tags)."
  type        = map(string)
  default     = {}
}
