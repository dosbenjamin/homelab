# 0003: Secrets with sops-nix and age

- Status: Accepted
- Date: 2026-12-25

## Context

The homelab needs service API keys, application passwords, backup credentials and Cloudflare tunnel credentials. Configuration is versioned in Git, so secrets must remain encrypted at rest and be decrypted only on the target host.

## Decision

Use sops-nix with age.

- Encrypted sops manifests may be committed under `secrets/`.
- Each host decrypts only the secrets it needs. Host age private keys and decrypted values stay outside the repository.
- The operator chose to back up the Pi age identity as a passphrase-encrypted file and store the passphrase separately. SOPS manifests for the Pi target the Pi recipient alone. See the [backup and recovery procedure](../installation-and-recovery.md#age-identities-and-recovery).
- Inject decrypted values as files or systemd credentials rather than plaintext Nix string values in the store.
- No secret material is provisioned until the real host and its age recipient exist.

## Consequences

- Secret changes are reviewable as encrypted diffs and follow the same Git workflow as configuration.
- After loss of the Pi key, recovery requires both the encrypted backup and its passphrase. If both the original identity and access to its backup are lost, credentials must be reissued and secrets encrypted for a new identity.
- Rotating credentials requires re-encrypting and deploying the affected secrets.
- Cloudflare API tokens and tunnel credentials will follow the same mechanism.
