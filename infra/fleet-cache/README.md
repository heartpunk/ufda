# Fleet Attic provisioning

This configuration manages the eight rollout repositories under `heartpunk`.
It creates one Tailscale workload identity for each repository and sets
the Actions variables that identify that workload. The trust rules match
the repository, exact workflow file, main branch and push event. Each
identity can create auth keys only for `tag:github-attic-ci`. The runner's
actual network access comes from the tailnet policy.

The verified live GitHub configuration uses the immutable subject in seven
repositories. lean4-nix still uses the legacy subject. If a repository
administrator switches lean4-nix to the immutable subject, set
`lean4_nix_immutable_subject = true` before creating the Tailscale identity.

## Existing deployment

The eight repositories were provisioned on December 2, 2026. This directory
tracks the source for that deployment. Use the existing operator directory
and state with its private policy export, activation inputs, and sealed
publisher tokens. First verify a no-change plan against that state. The
defaults here are for a new bootstrap and can disable cache access if used
without the deployed inputs.

## Authenticate the provisioning runner

Save two API Credential items in 1Password. Use Password-type fields for
the GitHub token and Tailscale client secret.

| Item | Fields |
|---|---|
| Fleet Attic GitHub | `token` |
| Fleet Attic Tailscale | `client-id`, `client-secret` |

Enable **Integrate with 1Password CLI** in the desktop app's Developer
settings for an interactive run. Copy `1password.env.example` to
`1password.env` and fill in references from the items' **Copy Secret
Reference** menu. This file contains only `op://` references. `op run`
passes the values in the child process environment. Keep shell tracing and
provider debug logs off for authenticated operations. If this moves to an
unattended runner, give its 1Password service account access only to a
vault containing these provisioning credentials.

Initialize the root and download its pinned providers before
authenticating. With `tofu` and `op` on PATH and from this directory:

```sh
tofu init -input=false
op run --env-file ./1password.env -- tofu plan -input=false \
  -var='policy_path=/absolute/path/to/reviewed-policy.hujson'
```

Use a private working directory for real plans and state. Set up the team's chosen backend before
creating resources if the state will be shared. Provider credentials come
from the environment. GitHub secret resources accept only a repository
key ID and a sealed box computed outside OpenTofu.

## Bring the existing tailnet policy under management

`policy.tf` imports and manages the **complete** file in the same plan as
the runner identities and GitHub variables. The identities depend on the
policy resource, so the tag is defined before any identities are created.
Start with an export of the live policy. Preserve its existing rules and add the
runner tag plus a grant from that tag to Abraxas's exact tailnet address
or an existing host alias on TCP 8080. Check the tag's effective policy
for other matching rules. Add tests for successful access on 8080 and
denied access to SSH and unrelated tailnet destinations.

Review the complete diff against the just-exported policy. The pinned
provider validates policy during planning but writes without an ETag.
Use an exclusive policy edit window and recheck the live file immediately
before applying. If a controller already owns the policy, update its
source and use its existing deployment path.

## Stage GitHub and Attic activation

1. Review the first provisioning plan with all eight activation flags off.
   Verify there is no existing managed variable or identity that should be
   imported. After the network policy is in place, confirm the bootstrap
   OAuth client can create an `auth_keys` workload identity for the runner
   tag. Live delegation has not been exercised.
2. Obtain the fleet cache's public signing key from its trusted
   configuration. Issue one expiring publish token per repository for
   `fleet`. Use each repository's Actions public key and key ID to seal
   its token with libsodium's sealed-box operation outside OpenTofu.
   Provide the key through `attic_public_key` and the sealed boxes through
   `attic_sealed_tokens`. Supply a repository's box again on future plans
   while this configuration owns its GitHub secret.
3. After the endpoint responds and the workflow is approved, enable
   lean4-nix and IFRL in parallel and validate a signed restore from a
   clean authorized runner. Follow with AYXG, WRUH, UTEM and Equanimity.
   UFDA warms its own locked component closures. Enable IXYK last.
   Remove a repository from `enabled_repositories` to turn its workflow
   off without removing its identity or token.

The initial draft passed OpenTofu validation with the locked providers. A mocked plan exercised the eight-repository default and
rejection of an activation that lacks a signing key and publisher token.
