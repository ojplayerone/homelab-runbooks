# Key-only root SSH on a Proxmox VE cluster (and PBS)

**Use this when:** root can still log in over SSH with a password. 2FA on the Proxmox web UI doesn't cover SSH, so a leaked root password still opens every node.

| | |
|---|---|
| Example names | nodes `pve1`–`pve3`, backup server `pbs` |
| Time | 30 minutes |
| Risk | ⚠️ **Lockout.** Turn passwords off on a host only after the key works on that host, with a session still open. |

**Fallbacks if you do lock yourself out:** the Proxmox web UI → node → **Shell** (behind 2FA), the PBS VM's console in Proxmox, a physical console.

---

## 0. Check what you have now

```bash
# on each host
sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication)'
```

`permitrootlogin yes` + `passwordauthentication yes` = password logins as root work.

## 1. Make a key (your PC)

- **Windows / PuTTY or mRemoteNG:** PuTTYgen → **EdDSA / Ed25519** → Generate → set a passphrase → save the private key (`.ppk`; keep a copy in your password manager). Copy the public key line.
- **OpenSSH:** `ssh-keygen -t ed25519 -C "my-pc"`.

The public key looks like `ssh-ed25519 AAAA... my-pc`.

## 2. Add it to the cluster nodes (once for all of them)

On Proxmox VE, `/root/.ssh/authorized_keys` is a symlink to **`/etc/pve/priv/authorized_keys`**, shared by every node. Add the key once:

```bash
# on any node
ls -l /root/.ssh/authorized_keys                       # -> /etc/pve/priv/authorized_keys
cp /etc/pve/priv/authorized_keys /root/authorized_keys.bak-$(date +%Y%m%d)
echo '<YOUR_PUBLIC_KEY>' >> /etc/pve/priv/authorized_keys
```

> ⚠️ **Append (`>>`), never overwrite (`>`).** The file also holds the nodes' own keys. Overwrite it and migration, replication and anything else node-to-node breaks.

## 3. Add it to PBS (its own file)

```bash
# on pbs
mkdir -p /root/.ssh && chmod 700 /root/.ssh
cp /root/.ssh/authorized_keys /root/authorized_keys.bak-$(date +%Y%m%d) 2>/dev/null
echo '<YOUR_PUBLIC_KEY>' >> /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys
```

## 4. Prove the key works (every host)

Load the key in your SSH client (Pageant for PuTTY/mRemoteNG), **remove any saved password** from the connection, and open a **new** session to each host. No password prompt = good. Also check other tools that log in as root (Guacamole, scripts, Ansible).

## 5. Turn off root password logins (per host, only after step 4 worked there)

Keep one session open while you do this.

```bash
# on pve1, then pve2, pve3, pbs
echo 'PermitRootLogin prohibit-password' > /etc/ssh/sshd_config.d/10-root-keys-only.conf
sshd -t && systemctl reload ssh
sshd -T | grep -i '^permitrootlogin'          # expect: without-password
```

Open a **new** session to that host with the key before moving to the next one. Node-to-node SSH keeps working: it already uses keys.

## Rollback

```bash
# from the open session, the web UI shell or a console
rm /etc/ssh/sshd_config.d/10-root-keys-only.conf && systemctl reload ssh
```

## Verify the next day

- [ ] Replication green, migrations work (node-to-node SSH).
- [ ] Nightly backups green.
- [ ] A password login as root is refused: `ssh -o PubkeyAuthentication=no root@<host>` → `Permission denied`.
