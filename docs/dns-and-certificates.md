# DNS and certificates

How the reverse proxy gets trusted HTTPS, how renewal works, and how to undo each part.
Example values only: `example.com`, `192.0.2.20`. Real values live in the private config repo.

## Overview

| Piece | Where | Managed by |
|---|---|---|
| DNS records (`home`, `photos`, ...) | Cloudflare zone | OpenTofu, `terraform/environments/dns` |
| Wildcard certificate `*.example.com` | Proxy VM, `/etc/letsencrypt/live/example.com/` | Ansible role `certbot` (Let's Encrypt, DNS-01) |
| HTTPS server blocks, HTTP→HTTPS redirect | Proxy VM, nginx | Ansible role `nginx` |

All records are DNS-only (not proxied through Cloudflare). Each name has two records; see
[Public access](#public-access) for why:

| Record | Points at | Used by |
|---|---|---|
| A | The home connection's public IPv4 address (router forwards TCP 443 to the proxy) | Clients outside the LAN |
| AAAA | The proxy VM's own global IPv6 address | Clients inside the LAN |

A LAN-only setup is the same with one A record per name pointing at the proxy's private address
and no port forward.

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

## Dynamic DNS

`ddclient` (Debian package, Ansible role `ddclient`) runs on the proxy and checks every 5 minutes:

- **A records:** the public IPv4, from a lookup URL that returns only the address
  (`ddclient_ipv4_lookup_url`). It's fetched by a small wrapper script rather than by ddclient's
  built-in web lookup, because ddclient 3.11 also scans response headers for an address and can
  pick up a wrong one from a cookie.
- **AAAA records:** the proxy's own global IPv6 address, read from its interface.

When an address changes, ddclient updates the existing record's content through the Cloudflare
API. It doesn't create, delete or rename records, and leaves comments alone. In OpenTofu these
records have `ddns = true`, which makes OpenTofu ignore content changes so it doesn't put the
old address back. ddclient needs a token with DNS edit on the zone (`DDCLIENT_CLOUDFLARE_API_TOKEN`
on the first playbook run or to rotate it; it can be the certbot token). It's stored in
`/etc/ddclient.conf` (root, 0600).

Check it on the proxy:

```sh
systemctl status ddclient
journalctl -u ddclient -n 20          # SUCCESS / FAILED lines per name and address family
sudo cat /var/cache/ddclient/ddclient.cache | grep -o 'host=[^,]*\|ipv[46]=[^,]*'
```

A failed update is retried after 5 minutes. If the records ever hold a wrong address, stop
ddclient first (`sudo systemctl disable --now ddclient`), then fix the record: either set
`ddns = false` on it temporarily and plan and apply, or correct it in the Cloudflare dashboard.

## Rollback

| To undo | Do |
|---|---|
| HTTPS on nginx | Clear `nginx_tls_certificate` / `nginx_tls_certificate_key` and re-run the playbook (back to HTTP on port 80). |
| A DNS record | Remove it from `records` in the tfvars, then plan and apply. |
| All DNS records | `scripts/tofu dns destroy` (only removes records OpenTofu created). |
| The certificate | `sudo certbot delete --cert-name example.com` on the proxy (after removing it from nginx). |
| The certbot token | Delete it in Cloudflare, then `sudo rm /etc/letsencrypt/cloudflare.ini` on the proxy. |
| Dynamic DNS | `sudo systemctl disable --now ddclient` on the proxy (records keep their last address), then remove the role from the playbook. |
| Public access (fast) | Delete the router's port forward for TCP 443. The sites stop working from outside at once; the LAN keeps working over IPv6. |
| Public access (DNS) | Point the A records back at the proxy's private address (or remove them), then plan and apply. |

## Public access

The router forwards TCP 443 (IPv4) to the proxy. Only nginx answers there: it serves the
configured names, rejects TLS handshakes for any other name, and rate-limits login endpoints.
Port 80 is not forwarded, and nothing else on the LAN is reachable.

**Why the AAAA records.** Many ISP gateways handle hairpin NAT (a LAN client connecting to the
home's own public IPv4) poorly: connections time out, and the proxy sees every LAN client as
the gateway's address, which breaks per-client login bans and rate limits. LAN clients prefer
IPv6, so with an AAAA record pointing at the proxy's global IPv6 address they connect to it
directly, with no NAT and no per-device setup.

**Why outside clients still use IPv4.** Some gateways can't open a single inbound IPv6 port
safely (for example, a stateless packet filter whose "drop everything else" rule also drops
replies to outbound traffic). With inbound IPv6 left blocked, outside clients try the AAAA
record, fail, and fall back to IPv4 within a fraction of a second ("Happy Eyeballs").

Caveats:
- A LAN device that uses IPv4 for these names goes through the hairpin. Only these names are
  affected; other internet traffic is not.
- If the ISP changes the public IPv4 address or the IPv6 prefix, the dynamic DNS updater
  (below) corrects the records within about 5 minutes.

**Testing.** From a phone on mobile data with Wi-Fi off, open each site in a browser and in the
apps. On the proxy, `sudo tcpdump -ni eth0 'tcp dst port 443 and not src net <lan-cidr>'` shows
whether outside connections arrive.
