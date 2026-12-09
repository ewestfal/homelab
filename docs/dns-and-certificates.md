# DNS and certificates

How the reverse proxy gets trusted HTTPS, how renewal works, and how to undo each part.
Example values only: `example.com`, `192.0.2.20`. Real values live in the private config repo.

## Overview

| Piece | Where | Managed by |
|---|---|---|
| DNS records (`home`, `photos`, ...) | Cloudflare zone | OpenTofu, `terraform/environments/dns` |
| Wildcard certificate `*.example.com` | Proxy VM, `/etc/letsencrypt/live/example.com/` | Ansible role `certbot` (Let's Encrypt, DNS-01) |
| HTTPS server blocks, HTTP→HTTPS redirect | Proxy VM, nginx | Ansible role `nginx` |

The records point at the proxy's **private** LAN address and are DNS-only (not proxied through
Cloudflare). Anyone can resolve the names, but from outside the LAN they lead nowhere. Nothing
is forwarded from the internet in this setup.

A wildcard certificate is used so the individual hostnames don't appear in public Certificate
Transparency logs (the DNS records themselves are still public).

## Two Cloudflare API tokens

Both use the "Edit zone DNS" template (Zone > DNS > Edit), limited to the one zone:

| Token | Used by | Stored |
|---|---|---|
| OpenTofu | `scripts/tofu dns ...` on the workstation | Password manager only, injected with `op run` |
| certbot | Renewals on the proxy VM | Password manager, and on the proxy in `/etc/letsencrypt/cloudflare.ini` (root, 0600) |

The certbot token has to be on the proxy because renewals are unattended. Keeping it separate
means it can be rotated (or revoked) without touching the OpenTofu one.

## First-time setup

```sh
# DNS records
scripts/tofu dns init
scripts/tofu dns plan -out="$HOMELAB_CONFIG/dns.tfplan"     # review
scripts/tofu dns apply "$HOMELAB_CONFIG/dns.tfplan"

# Certificate + HTTPS (the token is only needed on first run or to rotate it)
cd ansible
op run --env-file="$HOMELAB_CONFIG/ansible.env.tpl" -- \
  ansible-playbook playbooks/reverse-proxy.yml --check --diff
op run --env-file="$HOMELAB_CONFIG/ansible.env.tpl" -- \
  ansible-playbook playbooks/reverse-proxy.yml
```

## How renewal works

- Debian's certbot package installs `certbot.timer`, which runs `certbot renew` twice a day.
  Certificates are renewed when they are close to expiry (about 30 days before by default).
- For each renewal certbot creates a temporary `_acme-challenge` TXT record through the
  Cloudflare API, Let's Encrypt checks it, and certbot deletes it again.
- After a successful renewal, `/etc/letsencrypt/renewal-hooks/deploy/50-reload-nginx` runs
  `nginx -t` and reloads nginx only if the configuration is valid.

Check it on the proxy:

```sh
systemctl list-timers certbot.timer
sudo certbot certificates                 # names and expiry date
sudo certbot renew --dry-run              # full test against the staging CA, changes nothing
```

If renewal fails (for example, a revoked token), the current certificate keeps working until
it expires; `certbot renew --dry-run` shows the error.

## Rotating the certbot token

1. Create a new token in Cloudflare and replace the value in the password manager.
2. Re-run the playbook under `op run` (above). It rewrites `/etc/letsencrypt/cloudflare.ini`.
3. `sudo certbot renew --dry-run` on the proxy.
4. Delete the old token in Cloudflare.

## Rollback

| To undo | Do |
|---|---|
| HTTPS on nginx | Clear `nginx_tls_certificate` / `nginx_tls_certificate_key` and re-run the playbook (back to HTTP on port 80). |
| A DNS record | Remove it from `records` in the tfvars, then plan and apply. |
| All DNS records | `scripts/tofu dns destroy` (only removes records OpenTofu created). |
| The certificate | `sudo certbot delete --cert-name example.com` on the proxy (after removing it from nginx). |
| The certbot token | Delete it in Cloudflare, then `sudo rm /etc/letsencrypt/cloudflare.ini` on the proxy. |

Public exposure (router port forward, public records pointing at the WAN address) is a separate,
later step and is not part of this setup.
