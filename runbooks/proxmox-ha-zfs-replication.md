# Proxmox VE: HA on per-node ZFS with replication

**Use this when:** you have a 3-node Proxmox VE cluster without shared storage (or don't want every guest to depend on a NAS) and you want guests to survive a node reboot or failure.

**Result:** every guest runs from a local ZFS pool, is replicated to the other nodes every few hours, and is an HA resource. Planned reboots live-migrate guests away; an unplanned failure restarts them elsewhere from the last replica.

| | |
|---|---|
| Tested on | Proxmox VE 9.x, 3 × mini PCs, one 1 GbE NIC each |
| Example names | nodes `pve1` `pve2` `pve3`, pool `tank-zfs`, NAS `192.0.2.50` |
| Time | an evening to build, plus an hour of failover tests |
| Risk | ⚠️ Step 2 wipes a disk. Moving guest disks (step 4) is safe but slow. |

---

## 0. Before you start

- [ ] Backups of every guest, tested by restoring one (PBS or vzdump to another box).
- [ ] Cluster quorate: `pvecm status` shows `Quorate: Yes`.
- [ ] A **dedicated** empty disk per node for the ZFS pool. Never the OS disk.
- [ ] Clocks in sync on every node (`chronyc tracking`).

## 1. Identify the right disk on every node

NVMe names (`nvme0n1`, `nvme1n1`) are **not** stable or obvious: on one of my nodes the OS disk was `nvme1n1`. Go by serial number and model:

```bash
# on each node
lsblk -o NAME,SIZE,MODEL,SERIAL,MOUNTPOINTS
ls -l /dev/disk/by-id/ | grep -v part
```

Write down, per node: the **OS disk** (has mountpoints / LVM; don't touch) and the **pool disk** (by-id path).

## 2. Create the pool (each node)

> ⚠️ **Destructive:** this erases the disk you name. Check the by-id path twice.

Use the **same pool name** on every node; that's what lets one cluster storage entry cover all of them.

```bash
# on each node, with ITS pool disk
zpool create -o ashift=12 -O compression=lz4 -O atime=off tank-zfs /dev/disk/by-id/<POOL-DISK-ID>
zpool status tank-zfs
```

Then register it once for the whole cluster (Datacenter → Storage → Add → ZFS, or):

```bash
# on any node
pvesm add zfspool tank-zfs --pool tank-zfs --content images,rootdir --sparse 1 --nodes pve1,pve2,pve3
```

**Rollback:** `pvesm remove tank-zfs`, then `zpool destroy tank-zfs` per node (after moving guests off).

## 3. Settings that make HA behave on reboots

- Datacenter → Options → **HA Settings: `shutdown_policy=migrate`**. Without it a node reboot freezes or stops its guests instead of moving them.
- Datacenter → Options → **Cluster Resource Scheduling: `ha=dynamic`** (and `ha-rebalance-on-start=1`) to spread load.

```bash
# /etc/pve/datacenter.cfg should contain lines like
ha: shutdown_policy=migrate
crs: ha=dynamic,ha-rebalance-on-start=1
```

## 4. Move guest disks onto the pool

Per guest, in the UI: **Hardware → disk → Disk Action → Move Storage → `tank-zfs`**, tick *Delete source*. It works with the guest running. For containers: **Resources → Root Disk → Volume Action → Move Storage** (the CT must be stopped).

Keep ISOs, templates and backups on the NAS storage, but **no guest disks**: that's the point.

## 5. Replication

Each guest replicates to **both** other nodes, so it can fail over anywhere:

```bash
# guest 100 lives on pve1: replicate to pve2 and pve3 every 2 h, capped at 60 MB/s
pvesr create-local-job 100-0 pve2 --schedule '*/2:00' --rate 60
pvesr create-local-job 100-1 pve3 --schedule '*/2:00' --rate 60
pvesr status
```

- The rate cap matters on a single 1 GbE NIC: corosync shares that link and hates latency.
- **Your data-loss window is the schedule** (here up to 2 h). Pick it per guest.
- After a failover the replication direction reverses by itself.
- Don't delete `__replicate_*` snapshots. Destroying a guest leaves its replicas on the other nodes: find them with `zfs list -t all | grep -- '-<VMID>-'` and destroy them by hand.

## 6. HA resources and placement rules

```bash
ha-manager add vm:100 --state started
ha-manager add ct:103 --state started
ha-manager status
```

Placement with node-affinity rules (PVE 9: Datacenter → HA → Affinity Rules; on PVE 8 use HA groups instead). Example: guest 100 prefers pve1, then pve2, then pve3:

```bash
ha-manager rules add node-affinity media-priority --resources vm:100 --nodes "pve1:3,pve2:2,pve3:1" --strict 1
ha-manager rules config
```

`--strict 1` = only those nodes; leave it off for "preferred, but anywhere is fine".

## 7. Guests that can't live-migrate (PCI/GPU passthrough)

A VM with a passed-through device (GPU, iGPU for transcoding, USB controller) **can't live-migrate**. HA moves it by stop/start, a few seconds of downtime, but only if the device exists on the target node too.

1. Datacenter → **Resource Mappings → PCI Devices → Add**: one mapping (e.g. `igpu`) with the same device on every node.
2. VM → Hardware → PCI Device → **Mapped Device: `igpu`** instead of a raw PCI address.
3. **Turn failback off for this VM.** With failback on, HA kept trying to live-migrate it home, failed on VFIO and retried every 20 s. Bring it home deliberately instead: by hand (`ha-manager crm-command relocate vm:100 pve1`) or automatically with [proxmox-ha-tools](https://github.com/ojplayerone/proxmox-ha-tools) (`pve-safe-reboot` + `pve-ha-return`).

## 8. Test failover (don't skip this)

| Test | How | Expect |
|---|---|---|
| Planned reboot | reboot one node from the UI | VMs live-migrate, CTs restart elsewhere (~20 s each), all back after it returns |
| Passthrough VM | `ha-manager crm-command relocate vm:100 pve2` | stops, starts on pve2, the device works inside |
| Unplanned failure | pull the node's network cable | node fences itself; HA restarts its guests elsewhere after ~2–3 min from the last replica |

Write down the times you measured. They're your real RTO/RPO.

## 9. Day to day

- **Daily glance:** Datacenter → Replication (no errors), Datacenter → HA (everything `started`).
- **New guest:** disk on `tank-zfs` → add to HA → two replication jobs → add to a placement rule.
- **Maintenance window:** keep updates and reboots out of the backup/prune/GC hours.
- **Updates:** one node at a time, never two at once (with two down, the last one loses quorum). See [updates.md](updates.md), or automate it with `pve-rolling-update` from [proxmox-ha-tools](https://github.com/ojplayerone/proxmox-ha-tools).

## Gotchas I hit

- **Node-name prefixes.** In scripts, `grep "(pve1"` also matches `(pve10, started)`. Match the comma: `(pve1,`.
- **Rebooting a node doesn't reboot its VMs.** They live-migrate, so a VM with a broken mount inside (e.g. a backup server with a stale NFS handle) stays broken across node reboots. See [the stale NFS incident](../incidents/2026-12-11-backups-failed-on-stale-nfs.md).
- **Node names may not resolve between nodes.** Proxmox's own tools connect by the IP in `/etc/pve/.members` with per-node host keys in `/etc/pve/nodes/<node>/ssh_known_hosts`. A plain `ssh pve2` from a script can fail while the cluster is perfectly healthy.
