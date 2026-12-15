# Nightly backups and restore drill (systemd)

These units are the single-VM/Compose scheduler referenced by `docs/RUNBOOKS.md`. Kubernetes
deployments run the same two commands from a `CronJob`; no script changes are needed.

## Install

```bash
sudo useradd --system --home /opt/neatsprint-platform neatsprint || true
sudo mkdir -p /opt/neatsprint-platform /var/lib/neatsprint
sudo chown neatsprint:neatsprint /opt/neatsprint-platform /var/lib/neatsprint
# deploy the repository to /opt/neatsprint-platform and create its .env
sudo -u neatsprint python3 -m venv /opt/neatsprint-platform/.venv
sudo -u neatsprint /opt/neatsprint-platform/.venv/bin/pip install -r \
  /opt/neatsprint-platform/scripts/requirements-backup.txt
sudo cp infra/backup/*.service infra/backup/*.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now neatsprint-backup.timer neatsprint-restore-drill.timer
```

`backup.service` runs the platform `pg_dump` pass and the tenant `NSBK` pass at **18:30 UTC**
(00:00 Asia/Colombo), with a randomised delay. The restore drill provisions, backs up, purges and
restores a disposable `verify-*` tenant every Sunday at 04:00 UTC; it never touches a customer
tenant.

The scripts read `.env` from the repository. In production, supply `BACKUP_PASSPHRASE`,
`BACKUP_S3_BUCKET`, S3 credentials and database credentials through the host's secret mechanism
(for example an `EnvironmentFile=` drop-in) rather than committing them.
