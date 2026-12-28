variable "lean4_nix_immutable_subject" {
  description = "Set true after verifying the immutable subject setting in GitHub."
  type        = bool
  default     = false
}

variable "attic_public_key" {
  description = "Independently verified public Nix signing key for the fleet cache."
  type        = string
  default     = null

  validation {
    condition = var.attic_public_key == null ? true : can(
      regex("^[A-Za-z0-9._-]+:[A-Za-z0-9+/]{43}=$", var.attic_public_key)
    )
    error_message = "The public key must use Nix's name:base64 format."
  }
}

variable "attic_sealed_tokens" {
  description = "Per-repository Attic tokens sealed outside OpenTofu with the GitHub repository public key."
  type = map(object({
    key_id     = string
    ciphertext = string
  }))
  sensitive = true
  default   = {}

  validation {
    condition = alltrue([
      for token in values(var.attic_sealed_tokens) :
      token.key_id != "" && can(regex("^[A-Za-z0-9+/]{64,}={0,2}$", token.ciphertext))
    ])
    error_message = "Each token entry requires a GitHub key ID and a base64-encoded sealed box."
  }
}

variable "enabled_repositories" {
  description = "Repositories explicitly enabled after trusted runner connectivity and cache readiness checks."
  type        = set(string)
  default     = []
}
