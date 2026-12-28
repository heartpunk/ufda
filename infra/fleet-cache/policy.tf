variable "policy_path" {
  description = "Path to the reviewed, complete tailnet policy including the current rules and fleet cache grant."
  type        = string
}

import {
  to = tailscale_acl.current
  id = "acl"
}

resource "tailscale_acl" "current" {
  acl                        = file(var.policy_path)
  overwrite_existing_content = false
  reset_acl_on_destroy       = false

  lifecycle {
    prevent_destroy = true
  }
}
