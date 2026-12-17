# <Task>: <what it achieves>

**Use this when:** <the situation, in one sentence>.

| | |
|---|---|
| Applies to | <product + version you tested on> |
| Example names | <placeholder hosts/IPs used below, e.g. pve1, 192.0.2.10> |
| Time | <how long it really takes> |
| Risk | <low / ⚠️ what can break, and how badly> |

---

## 0. Before you start

- [ ] Backup or snapshot of <what>, and you know how to roll back.
- [ ] <Health check that must pass first, with the command>.
- [ ] Outside <maintenance/backup window>.

## 1. <Step>

> ⚠️ Put any warning **before** the command it applies to, never after.

```bash
# on <host>
<command>
```

Expect: <what success looks like>.

## Rollback

```bash
# on <host>
<command that undoes it>
```

## Done when

- [ ] <Verification>
- [ ] <Verification the next day, e.g. backups green>

## Change log

- YYYY-MM-DD: <what changed in this runbook, and why>
