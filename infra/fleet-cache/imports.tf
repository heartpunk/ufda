import {
  for_each = var.attic_public_key == null ? {} : { ixyk = "ixyk:ATTIC_PUBLIC_KEY" }
  to       = github_actions_variable.attic_key[each.key]
  id       = each.value
}
