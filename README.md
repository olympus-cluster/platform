# olympus-cluster / platform

The local Kubernetes platform for the **olympus-cluster** learning lab: a disposable
[kind](https://kind.sigs.k8s.io/) cluster on Windows (WSL2 + Docker Desktop) that runs
databases, Spring Boot / FastAPI APIs and Angular SSR portals.

| Folder | What's inside |
|---|---|
| `cluster/` | `kind-config.yaml` (1 control-plane + 1 worker, ports 80/443), namespaces, local-registry wiring |
| `infra/` | Helm values for shared components: Traefik, metrics-server, Headlamp |
| `data/` | PostgreSQL (CloudNativePG), MongoDB, Redis — `kubectl apply -k data` |
| `tools/` | pgAdmin, mongo-express, RedisInsight — `kubectl apply -k tools` |
| `scripts/` | `up.ps1` · `down.ps1` · `verify.ps1` · `secrets.ps1` |
| `learn/` | Step-by-step lessons: [01 hello](learn/01-hello/README.md) · [02 data](learn/02-data/README.md) |

## Quick start

Requires Docker Desktop (WSL2), kind, kubectl and helm.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\up.ps1      # build everything (~8 min from scratch)
powershell -ExecutionPolicy Bypass -File scripts\verify.ps1  # check everything
```

| URL | What |
|---|---|
| http://headlamp.localtest.me | Cluster dashboard (`kubectl create token headlamp -n tools`) |
| http://pgadmin.localtest.me | PostgreSQL UI |
| http://mongo.localtest.me | MongoDB UI |
| http://redis.localtest.me | Redis UI |
| http://traefik.localtest.me/dashboard/ | Ingress dashboard |

Passwords are generated into `.env` (gitignored) on the first run. Template: [`.env.example`](.env.example).

## Backups

Databases live inside the cluster, so `down.ps1` and `kind delete cluster` erase them.
**Take a backup first:**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\backup-db.ps1 -Database hera
```

Backups go to `D:\backups\olympus\<database>`; the newest 30 are kept and results are written to `backup.log` there.
`scripts\register-backup.ps1` schedules a daily backup of `hera`: it is tried every hour until that day's backup exists,
and after two days without one a message appears on screen. Use `-Destination` with a synced folder to
also survive losing this PC. The files are not encrypted, so choose a folder only you can read.

Try a backup without touching live data (it goes into the database `hera_restore_test`):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\restore-db.ps1 -Database hera -File <backup.dump>
```

Replace the live data. The app stops for a moment, and the previous data is kept as `hera_before_<time>`:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\restore-db.ps1 -Database hera -File <backup.dump> -Live -App hera-wedding-portal
```

After rebuilding the cluster with `up.ps1`, deploy the app and restore with `-Live`. Choose the newest backup from
**before** the rebuild: one made after it, while the new database was still empty, would restore nothing.
