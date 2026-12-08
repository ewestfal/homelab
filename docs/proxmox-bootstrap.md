# Proxmox bootstrap for OpenTofu

One-time manual steps that give OpenTofu a least-privilege API identity on a Proxmox VE 9.x
host. Run them in the Proxmox shell as `root`. Real values (node, storages, bridge, IPs)
belong in the private config repo; the placeholders below use documentation values.

| Placeholder | Meaning |
|---|---|
| `<node>` | Proxmox node name |
| `<image-storage>` | Directory storage with `import` content (cloud images) |
| `<vm-storage>` | Storage with `images` content (VM disks, cloud-init drive) |
| `<bridge>` | Linux bridge the VMs attach to |
| `<pool>` | Resource pool for IaC-managed guests (e.g. `iac`) |
| `<pve-host>` | Proxmox management address, e.g. `192.0.2.10` |

## Design

- **No SSH for the provider.** VMs are created from a cloud image with `import_from` and
  configured with the built-in cloud-init drive. That is API-only, so OpenTofu never needs a
  shell on the hypervisor.
- **Pool-scoped permissions.** VM privileges are granted only on `/pool/<pool>`. The token
  cannot see or modify guests outside the pool, so hand-built VMs are protected even if a
  plan is wrong.
- **API token only.** The `tofu@pve` user has no password and cannot log in to the web UI.
- **TLS verification stays on.** The workstation trusts the cluster CA instead of using
  `insecure = true`.

## 0. Check the API's permission requirements (read-only)

Permission requirements change between Proxmox releases. Proxmox VE 8.1+ lets the
`download-url` API (used to fetch cloud images) be authorized with the narrow
`Sys.AccessNetwork` privilege on the node, instead of `Sys.Modify` on `/`. Confirm:

```sh
grep -rn -B3 -A3 "AccessNetwork" /usr/share/perl5/PVE/API2/Storage/ \
  | grep -iE "AccessNetwork|Sys\.Modify|AllocateTemplate|description"
```

Expect `['perm', '/nodes/{node}', ['Sys.AccessNetwork']]` as an alternative to
`Sys.Modify` on `/`. If it is missing (older Proxmox), do **not** grant `Sys.Modify` on `/`;
download the image manually instead (step 4) and reference it by volume ID.

## 1. Pool, role, user and ACLs

```sh
pveum pool add <pool> --comment "Guests managed by OpenTofu"

pveum role add OpenTofu --privs "\
Pool.Allocate,Pool.Audit,\
VM.Allocate,VM.Audit,VM.PowerMgmt,VM.GuestAgent.Audit,\
VM.Config.CDROM,VM.Config.CPU,VM.Config.Cloudinit,VM.Config.Disk,\
VM.Config.HWType,VM.Config.Memory,VM.Config.Network,VM.Config.Options,\
Datastore.Audit,Datastore.AllocateSpace,Datastore.AllocateTemplate,\
SDN.Audit,SDN.Use,\
Sys.Audit,Sys.AccessNetwork"

pveum user add tofu@pve --comment "OpenTofu automation (API token only)"

pveum acl modify /pool/<pool>                         --users tofu@pve --roles OpenTofu
pveum acl modify /storage/<vm-storage>                --users tofu@pve --roles OpenTofu
pveum acl modify /storage/<image-storage>             --users tofu@pve --roles OpenTofu
pveum acl modify /sdn/zones/localnetwork/<bridge>     --users tofu@pve --roles OpenTofu
pveum acl modify /nodes/<node>                        --users tofu@pve --roles OpenTofu
```

The single role is applied at several paths. Privileges that don't apply to a path type
(for example, VM privileges on a storage path) have no effect there. The two that let the
token download cloud images are `Datastore.AllocateTemplate` (on the image storage) and
`Sys.AccessNetwork` (on the node). Nothing is granted on `/`.

If a later `tofu apply` fails with `403 Permission check failed (<path>, <privilege>)`, add
only that privilege at that path, then record the change here.

### Per-VM grant (required for each new VM)

While a VM is being created, Proxmox checks some privileges (e.g. `VM.Config.Options`)
against `/vms/<vmid>` before the VM has joined the pool, so the pool ACL alone is not enough.
Before the first `tofu apply` that creates a new VM, grant the role on **that VM ID only**:

```sh
pveum acl modify /vms/<vmid> --users tofu@pve --roles OpenTofu
```

Never grant on `/vms` itself: that would cover every guest, including hand-built ones.
When a VM is destroyed for good, remove its grant: `pveum acl delete /vms/<vmid> --users tofu@pve --roles OpenTofu`.

## 2. API token

```sh
pveum user token add tofu@pve opentofu --privsep 0 --comment "homelab OpenTofu"
```

The secret is shown **once**. Store it in the password manager as the full token string
`tofu@pve!opentofu=<secret>`, then run `clear` so it doesn't stay on screen. Don't paste it
anywhere else.

`--privsep 0` means the token inherits exactly the user's ACLs above. The user itself has
nothing else.

## 3. Trust the cluster CA on the workstation

```sh
# On the Proxmox host: print the CA certificate (public, not a secret)
cat /etc/pve/pve-root-ca.pem
```

Save it on the workstation (e.g. in the private config repo as `pve-root-ca.crt`), then
trust it for TLS. On macOS:

```sh
sudo security add-trusted-cert -d -r trustRoot \
  -k /Library/Keychains/System.keychain pve-root-ca.crt
curl -sS https://<pve-host>:8006/api2/json/version   # must succeed without -k (expect a 401)
```

The provider endpoint must use a name or IP that appears in the node certificate's SAN list.

## 4. Cloud image (manual path)

Only needed if step 0 showed that `download-url` requires `Sys.Modify` on `/`. Otherwise
OpenTofu downloads and verifies the image itself (`proxmox_download_file`). In the web UI:
**<node> → <image-storage> → Import → Download from URL**, with:

- URL: the dated Debian 13 `genericcloud-amd64` qcow2 (pin a dated build, not `latest/`)
- Hash algorithm `SHA-512` and the checksum from that build's `SHA512SUMS`

## Undo

```sh
pveum user token remove tofu@pve opentofu
pveum user delete tofu@pve        # also removes its ACLs
pveum role delete OpenTofu
pveum pool delete <pool>          # pool must be empty
```
