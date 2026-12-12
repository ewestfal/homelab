# CLAUDE.md

Infrastructure as Code for a self-hosted home environment: Proxmox, OpenTofu, Ansible.
This repo will hold all of the home IaC. It grows one service at a time.

## This repository is public

The code here must be reusable and must not reveal anything about the real environment.

- **Never commit environment-specific values:** IP addresses, hostnames, domain names, VM IDs,
  node, storage or bridge names, hardware details, usernames, SSH keys, or anything else that
  describes the real home network.
- **Never commit secrets or state:** state files, saved plans, real `*.tfvars`, `.env`, API tokens,
  passwords, private keys, ACME or certificate keys, Ansible vault files or passwords, encryption keys.
- Everything site-specific comes in through **variables, inventory and env vars that live outside
  the repo**. Commit only `*.example` files with obviously fake placeholders
  (`192.0.2.x`, `example.com`, `<proxmox-node>`).
- Keep `.gitignore` strict, and check `git diff --staged` for leaked values before every commit.
- Use RFC 5737 / RFC 2606 documentation values in examples, docs and comments. Don't write real
  values into examples, docs or comments, and don't put them in commit messages either.

**Where the real values live:** a separate **private** repo, `homelab-config`, cloned next to this
one and referenced as `$HOMELAB_CONFIG` (`export HOMELAB_CONFIG="$HOME/Projects/homelab-config"`).
- **Committed there (non-secret):** `home.tfvars`, the Ansible inventory, `group_vars/` and `host_vars/`, and `docs/` (the environment
  inventory, discovery results, and the ChatGPT project handoff `home-ops-claude-code-handoff.md`).
- **Never committed, even there:** secrets and state. Local OpenTofu state lives in
  `$HOMELAB_CONFIG/state/` (gitignored, encrypted, backed up separately).
- **Secrets live in 1Password** and are injected at runtime with the 1Password CLI (`op`), e.g.
  `op run --env-file="$HOMELAB_CONFIG/<file>.env.tpl" -- tofu plan ...`. The template holds only
  `op://vault/item/field` references and goes in the config repo. Never write secret values to disk,
  never echo them, and don't pass them as CLI arguments (they'd show up in shell history and `ps`).
- Pass the values in explicitly (`-var-file`, `-i`). Don't copy them into this repo.

## Current focus

**Done and in production:**
- An nginx reverse proxy VM (OpenTofu + Ansible) gives Home Assistant and Immich trusted public
  HTTPS. Cloudflare DNS, a Let's Encrypt wildcard certificate and ddclient go with it
  (`docs/dns-and-certificates.md`).
- A manual Alexa Smart Home skill drives a Lambda bridge to Home Assistant. Its AWS root holds the
  Lambda, its IAM role, its log group and a cost budget (`docs/alexa-smart-home.md`).

No active build work. Ideas for later, each needing approval:
- Immich 2FA (OIDC)
- Raising the HSTS max-age
- CloudWatch alarms for Lambda errors
- Backup and disaster-recovery runbooks
- CI validation

## Decisions

| Topic | Decision |
|---|---|
| IaC engine | **OpenTofu**. Run `tofu`, never `terraform`. |
| Directory name | **`terraform/`** (convention, kept on purpose). Files use `.tf`. |
| Reverse proxy | **Plain nginx**, config kept in Git. No Nginx Proxy Manager or other GUI as the source of truth. |
| Proxy guest | Small Debian 13 **VM** (not LXC), around 1–2 vCPU, 1–2 GB RAM, 8–16 GB disk. |
| Config management | Ansible, idempotent |
| Proxmox provider | `bpg/proxmox` (proposed). Check compatibility with the installed PVE version and pin the version you tested. |
| Execution host | The owner's Mac. A dedicated management VM may come later. |
| Environment config | Private `homelab-config` repo (`$HOMELAB_CONFIG`) |
| Secrets | **1Password**, injected at runtime via `op run` / `op://` references |
| State | Local, encrypted (OpenTofu native state encryption), in `$HOMELAB_CONFIG/state/` (gitignored), backed up separately. Remote backend later. |
| Alexa | Manual Alexa Smart Home skill (developer console, Dev stage) + our own Lambda bridge (`services/alexa-smart-home`, stdlib Python). No Nabu Casa subscription. See `docs/alexa-smart-home.md`. |
| Alexa exposure | HA `alexa.smart_home` with an explicit `include_entities` allowlist. Expose coordination scripts, not raw device power (e.g. TV and projector stay hidden). The skill is linked as a dedicated **non-admin** HA user. |
| Lambda auth | Account-linking OAuth only. **No long-lived HA token** and no debug mode. Certificate verification is always on. Tokens and request bodies are never logged. |
| AWS account | Standard ("advanced") sign-up with a root user. The new "projects" sign-up was rejected because it locks US accounts to us-east-2, and English (US) Alexa skills need **us-east-1**. |
| AWS auth | Root user: MFA, no access keys. An admin IAM user (passkey MFA, no access keys) signs in with `aws login` (temporary credentials). OpenTofu uses a `credential_process` profile that wraps it. |
| AWS state | Separate root `terraform/environments/aws`, same encrypted local state and `scripts/tofu` flow. `allowed_account_ids` pins the account. |
| nginx install | **Debian package** on the VM (not Docker), so security fixes come with unattended-upgrades |
| DNS | **Cloudflare**, records managed by OpenTofu in their own state root (`terraform/environments/dns`) |
| Certificates | **Let's Encrypt wildcard via certbot DNS-01** (Cloudflare plugin, Debian packages). No inbound port needed. See `docs/dns-and-certificates.md`. |
| Cloudflare tokens | Two, both DNS Edit on the one zone: one for OpenTofu (workstation only), one for certbot (stored root-only on the proxy for renewals) |
| Public access | Router port forward of TCP 443 (IPv4) to the proxy. HA and Immich are both public. |
| Dynamic DNS | `ddclient` on the proxy keeps the A/AAAA records current; those records have `ddns = true` so OpenTofu ignores their content. Reuses the certbot token. |
| LAN name resolution | AAAA records pointing at the proxy's global IPv6 (LAN clients connect directly, avoiding the gateway's flaky hairpin NAT); A records point at the public IPv4. Inbound IPv6 stays blocked at the gateway. See `docs/dns-and-certificates.md`. |

## Existing environment (brownfield: do NOT manage or modify yet)

Proxmox VE, a Home Assistant OS VM, an Immich VM (Docker Compose) and a NAS backup target were
all installed by hand and are in production (home automation and irreplaceable family photos).
They are **not** in OpenTofu state, so don't import them, recreate them or change them unless asked.
The Proxmox host is old and has limited resources, so keep new guests small.

Check facts (addresses, IDs, storage, bridges) against the live system before using them, and
never hardcode common defaults like `vmbr0` or `local-lvm`. Make them variables.

## Repository layout (create directories only when needed)

```
terraform/environments/home/   # Proxmox root module: versions.tf, providers.tf, main.tf, variables.tf, outputs.tf
                               # + terraform.tfvars.example (placeholders only)
terraform/environments/dns/    # Cloudflare DNS records (separate state)
terraform/environments/aws/    # Alexa Lambda, IAM, logs, budget (separate state)
terraform/modules/proxmox-vm/  # reusable VM module
ansible/                       # playbooks/, roles/ (base, firewall, certbot, nginx, ddclient)
services/alexa-smart-home/     # Lambda source + unit tests (packaged by OpenTofu's archive_file)
docs/                          # architecture, deployment, disaster recovery runbooks (generic)
```

Separate state roots (Proxmox, DNS, AWS) are fine once their lifecycles diverge. Don't force one big state.

## Commands

```sh
# scripts/tofu <env> ... injects secrets from 1Password (PROXMOX_VE_API_TOKEN via op run,
# TF_ENCRYPTION via op inject), adds -var-file and the backend state path automatically.
tofu fmt -check -recursive terraform
scripts/tofu home init
scripts/tofu home validate
scripts/tofu home plan -out="$HOMELAB_CONFIG/tfplan"      # owner reviews
scripts/tofu home apply "$HOMELAB_CONFIG/tfplan"

scripts/tofu dns plan -out="$HOMELAB_CONFIG/dns.tfplan"   # Cloudflare records; same flow

aws login --profile homelab                               # first: browser sign-in, temporary credentials (12 h max)
scripts/tofu aws plan -out="$HOMELAB_CONFIG/aws.tfplan"   # Alexa Lambda + budget; same flow
(cd services/alexa-smart-home && python3 -I -m unittest -v)   # Lambda unit tests

# Ansible (run from ansible/; ansible.cfg points at the inventory in $HOMELAB_CONFIG).
# op run supplies CERTBOT_CLOUDFLARE_API_TOKEN; it's only required on first run or to rotate it.
op run --env-file="$HOMELAB_CONFIG/ansible.env.tpl" -- ansible-playbook playbooks/reverse-proxy.yml --check --diff
nginx -t                   # on the proxy, before every reload (the roles' handlers do this)
```

(`$HOMELAB_CONFIG` is the local clone of the private `homelab-config` repo. Non-interactive
shells don't load `~/.zshrc`, so export it explicitly there.)

Never invoke the Alexa Lambda with a fake token: HA counts the 401 toward its IP ban.
Never run `tofu show -json` on a plan or state and print the result: it may contain sensitive values.
New VMs need a per-VM Proxmox grant before the first apply (see `docs/proxmox-bootstrap.md`).

## Rules

- **Get approval first** for: `tofu apply`/`destroy`, anything that changes the existing VMs,
  firewall or router changes, public DNS or exposure, and anything that costs money.
  Explain the command first.
- Read every `tofu plan`. It must not create, change or destroy the existing HA or Immich VMs.
- Don't claim access to infrastructure, or that something worked, without checking it.
  No remote commands without confirmed access.
- Pin tool, provider and image versions. Look up current versions and provider schemas in the docs
  instead of guessing them.
- Small, reviewable changes. Commit only when asked.
- **Do commit** `.terraform.lock.hcl`. The Proxmox API token gets a dedicated user with least
  privilege, and TLS verification stays on (trust the PVE CA rather than turning on `insecure`).

### nginx requirements (when writing the proxy config)

- One hostname per app (e.g. `ha.<domain>`, `photos.<domain>`). Don't serve Immich under a subpath.
- WebSocket upgrade headers (both apps), `X-Forwarded-For` / `X-Forwarded-Proto` / `Host`.
- Immich: large `client_max_body_size` (multi-GB video uploads) and long proxy timeouts. Follow
  Immich's official reverse-proxy docs for the installed version.
- Home Assistant then needs `http.use_x_forwarded_for: true` and `http.trusted_proxies` set to the
  **proxy's IP only**. Merge this with the existing `http:` settings and don't trust the whole LAN.
- Never proxy Proxmox, the NAS, MQTT, SSH or admin UIs to the internet. The router forwards only to the proxy.
- Document how ACME renewal works and how to roll it back (remove the port forward or DNS record).
