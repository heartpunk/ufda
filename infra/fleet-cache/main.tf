terraform {
  required_version = ">= 1.12.0"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "= 6.13.0"
    }
    tailscale = {
      source  = "tailscale/tailscale"
      version = "= 0.30.0"
    }
  }
}

provider "github" {
  owner = "heartpunk"
}

provider "tailscale" {}

locals {
  owner_id = "114833"
  repositories = {
    ifrl       = { id = "1419319464", workflow = "ci.yml" }
    lean4-nix  = { id = "1190698728", workflow = "macos-dylibs.yml" }
    ayxg       = { id = "1419319715", workflow = "ci.yml" }
    wruh       = { id = "1419320013", workflow = "ci.yml" }
    utem       = { id = "1423657264", workflow = "ci.yml" }
    equanimity = { id = "1472644783", workflow = "baselines.yml" }
    ufda       = { id = "1426063145", workflow = "cachix.yml" }
    ixyk       = { id = "1353984899", workflow = "cachix.yml" }
  }
}

resource "tailscale_federated_identity" "runner" {
  for_each   = local.repositories
  depends_on = [tailscale_acl.current]

  description = "Fleet Attic GitHub ${each.key}"
  issuer      = "https://token.actions.githubusercontent.com"
  subject = each.key == "lean4-nix" && !var.lean4_nix_immutable_subject ? (
    "repo:heartpunk/lean4-nix:ref:refs/heads/main"
    ) : (
    "repo:heartpunk@${local.owner_id}/${each.key}@${each.value.id}:ref:refs/heads/main"
  )
  scopes = ["auth_keys"]
  tags   = ["tag:github-attic-ci"]

  custom_claim_rules = {
    event_name    = "push"
    repository_id = each.value.id
    workflow_ref  = "heartpunk/${each.key}/.github/workflows/${each.value.workflow}@refs/heads/main"
  }
}

resource "github_actions_variable" "tailscale_client" {
  for_each = local.repositories

  repository    = each.key
  variable_name = "ATTIC_TS_CLIENT_ID"
  value         = tailscale_federated_identity.runner[each.key].id
}

resource "github_actions_variable" "tailscale_audience" {
  for_each = local.repositories

  repository    = each.key
  variable_name = "ATTIC_TS_AUDIENCE"
  value         = tailscale_federated_identity.runner[each.key].audience
}

resource "github_actions_variable" "attic_key" {
  for_each = var.attic_public_key == null ? {} : local.repositories

  repository    = each.key
  variable_name = "ATTIC_PUBLIC_KEY"
  value         = var.attic_public_key
}

resource "github_actions_secret" "attic_publish" {
  for_each = toset(nonsensitive(keys(var.attic_sealed_tokens)))

  repository      = each.key
  secret_name     = "ATTIC_PUSH_TOKEN"
  key_id          = var.attic_sealed_tokens[each.key].key_id
  value_encrypted = var.attic_sealed_tokens[each.key].ciphertext

  lifecycle {
    precondition {
      condition     = contains(keys(local.repositories), each.key)
      error_message = "Attic tokens are supported only for the eight rollout repositories."
    }
  }
}

resource "github_actions_variable" "attic_enabled" {
  for_each = local.repositories

  repository    = each.key
  variable_name = "ATTIC_CI_ENABLED"
  value         = contains(var.enabled_repositories, each.key) ? "true" : "false"

  lifecycle {
    precondition {
      condition     = length(setsubtract(var.enabled_repositories, toset(keys(local.repositories)))) == 0
      error_message = "Every enabled repository must be in the fleet rollout."
    }
    precondition {
      condition = !contains(var.enabled_repositories, each.key) || (
        var.attic_public_key != null && contains(nonsensitive(keys(var.attic_sealed_tokens)), each.key)
      )
      error_message = "An enabled repository needs the verified signing key and a sealed Attic publish token."
    }
  }

  depends_on = [
    github_actions_variable.tailscale_client,
    github_actions_variable.tailscale_audience,
    github_actions_variable.attic_key,
    github_actions_secret.attic_publish,
  ]
}
