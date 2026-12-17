# Monthly updates: Docker hosts, Proxmox VE, PBS and the NAS

**Use this when:** it's patch day. Order matters: low-risk boxes first, the backup server never during its backup window, the NAS last.

| | |
|---|---|
| Example names | Docker hosts `docker1` `docker2`, nodes `pve1`–`pve3`, backup server `pbs` (VM 500), NAS `192.0.2.50` |
| Window | outside the backup/prune/GC hours (mine: 00:00–06:00) |
| Risk | low, if you go one box at a time and check each before the next |

**Order:** Docker hosts → Portainer → container stacks → Proxmox nodes → PBS → NAS. Snapshot a VM first if the update is big (`qm snapshot <vmid> pre-update-$(date +%Y%m%d)`), and **delete the snapshot within a week** (on ZFS it pins space and slows replication).

---

## 1. Ubuntu / Debian Docker hosts

```bash
# on each Docker host
sudo apt update
apt list --upgradable
sudo apt full-upgrade -y
sudo apt autoremove --purge -y
[ -f /var/run/reboot-required ] && sudo reboot || echo "No reboot needed"
```

After the reboot:

```bash
uname -r
docker ps --format '{{.Names}}\t{{.Status}}'
findmnt -t nfs,nfs4          # NFS mounts back? (use nofail,_netdev in fstab so the host boots without the NAS)
```

## 2. Portainer CE

> ⚠️ Never `docker rm -v` and never `docker volume prune` here: the `portainer_data` volume holds every setting and stack.

```bash
PV=<NEW_VERSION>
docker pull portainer/portainer-ce:$PV
docker stop portainer && docker rm portainer
docker run -d --name portainer --restart=always \
  -p 9443:9443 \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v portainer_data:/data \
  portainer/portainer-ce:$PV
```

HTTPS 9443 only; don't publish 8000/9000 unless you use Edge agents. If Portainer greets you with "create an admin user", **don't**: the volume didn't attach. `docker rm -f portainer` and run it again.

**Rollback:** the same `docker run` with the previous `PV`.

## 3. Container stacks

Which running containers have a newer image?

```bash
for img in $(docker ps --format '{{.Image}}' | sort -u | grep -v portainer); do docker pull -q "$img"; done
for c in $(docker ps --format '{{.Names}}'); do
  img=$(docker inspect -f '{{.Config.Image}}' "$c")
  [ "$(docker inspect -f '{{.Image}}' "$c")" = "$(docker image inspect -f '{{.Id}}' "$img")" ] && echo "OK      $c" || echo "UPDATE  $c"
done
```

For each `UPDATE`: Portainer → Stacks → stack → Editor → **Update the stack** with **Re-pull image**. Read the release notes first for anything with a database (Immich, Nextcloud, ...). Then `docker image prune -f`.

Apps you deploy with compose and a pinned version (`APP_VERSION=1.2.3` in `.env`): change the version, then `docker compose pull && docker compose up -d`. Pinning keeps "what's running" and "what should be running" the same thing.

## 4. Proxmox VE nodes

**One node at a time.** With HA and `shutdown_policy=migrate`, guests move away before each reboot.

Automated: [`pve-rolling-update`](https://github.com/ojplayerone/proxmox-ha-tools) (dry run first, then `--apply`; it checks cluster health before every node and reboots only for a new kernel).

By hand:

```bash
# on one node
pvecm status | grep Quorate          # Yes
ha-manager status                    # everything started
apt update && apt full-upgrade -y
# reboot only if a newer *-pve kernel was installed
uname -r; ls /boot/vmlinuz-*-pve | sort -V | tail -1
reboot
```

Wait until the node is back, `pvecm status` shows all votes, every HA resource is `started` and replication is green. **Then** the next node.

> ⚠️ A node reboot **live-migrates** VMs rather than rebooting them. Your backup server VM needs its own update and reboot (section 5).

## 5. Proxmox Backup Server (as a VM)

Low risk: while PBS is down, backups and restores can't run; nothing else is affected. **Never during the backup window.**

```bash
# on pbs
apt update && apt full-upgrade -y
proxmox-backup-manager task list | grep -i running   # only your own shell (termproxy) is OK
uname -r; ls /boot/vmlinuz-* | sort -V | tail -1     # different = reboot needed
reboot
```

**After the reboot, check the datastore mount.** If the datastore lives on NFS with `nofail`, PBS starts happily *without* it and writes backups into the VM's small local disk instead, or fails them all:

```bash
# on pbs
findmnt /mnt/<datastore-mount>                       # must show the NAS export (nfs)
ls /mnt/<datastore-mount>/datastore | head           # .chunks, vm, ct
systemctl is-active proxmox-backup proxmox-backup-proxy
```

Nothing mounted? `mount /mnt/<datastore-mount> && systemctl restart proxmox-backup-proxy`.

If PBS's web shell hangs (a stale NFS mount does this), reboot the VM from Proxmox: **Shutdown ▾ → Reboot**. If the graceful shutdown hangs, HA restarts the VM, which is fine.

Next morning: the nightly backup job is green.

## 6. The NAS

Update it outside the backup window, last of all.

Some NAS updates **invalidate every client's NFS file handles**: mounts still look fine, but every access fails with `ESTALE: Stale file handle`, quietly breaking backups and apps. Restarting Proxmox nodes does **not** fix a VM's mount (the VM is live-migrated, not rebooted).

- With [nfs-heal](https://github.com/ojplayerone/nfs-heal) on every NFS client, it's repaired within ~5 minutes. Check `journalctl -t nfs-heal --since today` on one client.
- Without it, on each client: `umount -f -l <mountpoint> && mount <mountpoint>`, then restart whatever uses it.

The story behind this: [incidents/2026-12-11-backups-failed-on-stale-nfs.md](../incidents/2026-12-11-backups-failed-on-stale-nfs.md).

## Done when

- [ ] Every host on the expected kernel, no `/var/run/reboot-required` left.
- [ ] Cluster quorate, all HA resources started, replication green.
- [ ] Next nightly backup green.
- [ ] Pre-update snapshots deleted (within a week).
