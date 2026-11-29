<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure SSH Key

Azure SSH public keys with ephemeral generation: private keys go straight to Key Vault write-only and
never touch Terraform state.

[![CI](https://github.com/libre-devops/terraform-azurerm-ssh-key/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-ssh-key/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-ssh-key?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-ssh-key/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-ssh-key)](./LICENSE)

---

## Overview

SSH keys keyed by the Azure resource name, in two modes per entry:

- **Bring your own** (`public_key` set, ssh-rsa or ssh-ed25519): only the `azurerm_ssh_public_key`
  resource is created; no private key exists anywhere. The most state-hygienic mode.
- **Generate** (the default): the key pair comes from the tls provider's **ephemeral**
  `tls_private_key`, so it exists only during the run and is **never stored in plan or state**. Both
  halves are written into your Key Vault through the provider's write-only `value_wo` argument, and
  the public half is read back (public material, safe to persist) to create the Azure resource.
  `algorithm` picks **RSA** (default, `rsa_bits` >= 2048, default 4096) or **ED25519** (the provider
  doc's rsa-only claim is stale; ed25519 acceptance was verified against ARM directly).

Rotation is one knob: an ephemeral resource regenerates every run, but the vault is only written when
`value_wo_version` changes, so bumping it rotates the whole pair (both halves come from the same
ephemeral instance, so they always match) and the Azure resource follows. The module exports no
private key material, and none exists in state to export.

Vault secret conveniences: names default to the key name with underscores dashed (vault names forbid
underscores), `secret_format` picks PEM (default), OpenSSH, or PKCS#8, and each half takes its own
content type (`application/x-pem-file` and `text/plain` by default), expiry and not-before date. The
public half's dates follow the private half's unless you set `public_secret_expiration_date` or
`public_secret_not_before_date`, so both halves of a pair share one validity window. Outputs cover
ids, zipmap, OpenSSH public key text (what a VM's `admin_ssh_key` consumes), and the vaulted secret
ids. The resource group is passed by id and parsed.

**No expiry by default.** Key Vault treats a secret's expiry as informational (reads still work after
it), a fixed date in the module would go stale, and one worked out on each run would rewrite the
secrets on every apply. Rotating replaces the Azure resource, and so every VM using the key, which is
your decision rather than a timer's. Set `secret_expiration_date` where a policy needs one (for
example Azure Policy's "Key Vault secrets should have an expiration date"), and the public half
follows it.

Every argument and block of the three Azure resources can be set through an input, except these,
left out on purpose:

- the secrets' ordinary `value`: both halves are written through the write-only `value_wo`, which
  keeps the private key out of state (the module's purpose), and Terraform only lets the ephemeral
  key reach a write-only argument;
- `triggers_replace` and `store` on `terraform_data.key_revision`, the module's own latch (not an
  Azure resource): nothing replaces the latch itself, and what it holds is not secret.

**Timeouts:** each `ssh_keys` entry takes `timeouts` for the Azure SSH public key resource, and
`secret_timeouts` / `public_secret_timeouts` for the private and public secrets. Every key is
optional with no default, so the provider's own default applies unless you set one.

## Usage

```hcl
module "ssh_key" {
  source  = "libre-devops/ssh-key/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  key_vault_id = module.keyvault.ids["kv-ldo-uks-prd-001"]

  ssh_keys = {
    # Generated: RSA 4096, private key vaulted write-only.
    "ssh-ldo-uks-prd-001" = {}

    # Bring your own: no private key anywhere.
    "ssh-ldo-uks-prd-002" = {
      public_key = file("~/.ssh/id_rsa.pub")
    }
  }
}
```

## Upgrading from 4.x

Version 5 of this module requires azurerm `>= 5.0.0, < 6.0.0` (Terraform `>= 1.11.0` as before). No
input is renamed or removed, so a 4.x call works unchanged: there is nothing a caller must change.
azurerm 5 changed neither `azurerm_ssh_public_key` nor `azurerm_key_vault_secret`.

One behaviour changes: the public key secret now takes the private key secret's
`secret_expiration_date` and `secret_not_before_date` unless it is given its own. A 4.x deployment
that set either sees the public secret updated in place on the first apply; the key, the secrets'
values and the Azure resource are not replaced. Set `public_secret_expiration_date` or
`public_secret_not_before_date` to give the public half other dates.

`value_wo_version` must be a whole number, since azurerm's argument is an integer; a fractional value
now fails the plan with the module's own message.

The new inputs are all optional, per `ssh_keys` entry: `public_secret_content_type` (default
`text/plain`, the value 4.x always used), `public_secret_expiration_date`,
`public_secret_not_before_date`, `timeouts`, `secret_timeouts` and `public_secret_timeouts`.

azurerm 5 also registers no resource providers by default. The subscription needs
`Microsoft.Compute` registered (and `Microsoft.KeyVault` for the vault); list them in the provider's
`resource_providers_to_register`, as the examples do.

## Examples

- [`examples/minimal`](./examples/minimal) - a bring-your-own public key (no vault needed).
- [`examples/complete`](./examples/complete) - the full surface: a generated key with the secure
  defaults, a generated key exercising every storage option (format, name, content type, expiry,
  rotation version, per-key tags, timeouts), and a bring-your-own key, with the vault the private
  keys land in.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, and `just docs` (the
plan/apply/destroy recipes mirror the action, including the storage firewall dance; `just e2e`
applies an example then always destroys it, defaulting to `minimal`, so nothing is left running).
Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in a table
here so the reason is auditable.

| ID | Scope | Reason |
| --- | --- | --- |
| AVD-AZU-0013 (vault network ACL default action) | `examples/complete/main.tf` | The disposable example vault opts out of the keyvault module's deny-by-default firewall so the CI self-test runner can reach the data plane; real deployments keep the secure default, and the firewalled shape plus the terraform-azure action's key vault dance are documented alongside. |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here recording the reason. Both the file and
the table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.
