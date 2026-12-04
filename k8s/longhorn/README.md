# Longhorn backups

Longhorn backs up directly to the NFS export used by `nas-backup`,
`nas-01.lab.lemisieur.com:/backup_k8s_storage`, using NFSv4.1. Longhorn
stores its data in a `backupstore` directory on the export; it does not use a
PVC. Before syncing, check the current default backup target: this
configuration changes it, but does not migrate or delete existing backups.
The NAS must allow every Longhorn node to mount and write to the export.

The daily job cron is evaluated in UTC: `0 7 * * *` is 02:00 EST (03:00 EDT;
adjust it for daylight saving time). It retains
14 backups per volume, and backs up two volumes concurrently. Longhorn skips
creating a backup when the volume has not changed. Detached volumes may be
attached temporarily for their backup. These are crash-consistent snapshots,
not application-consistent database backups.

The assignment CronJob runs every 10 minutes and assigns the backup job to
all Longhorn volumes, including volumes with other recurring jobs. If a PVC
is the recurring-job source, the assignment is applied to that PVC instead.
Its service account can read and patch PVCs cluster-wide for this purpose.
Ensure GitOps does not remove the added PVC label on source-enabled PVCs.
Check failed assignment jobs and their logs; a newly created volume may not
be assigned until the next run.

There is no 200 GB PVC or capacity limit in this direct-NFS configuration.
Set a quota on the NAS if a 200 GB limit is required, and monitor free space
and backup failures. The export is shared with other PVC directories, so
scope any quota appropriately.

After syncing, check the target and job, then inspect the assignment and
Longhorn backup status:

```sh
kubectl -n longhorn get backuptargets.longhorn.io,recurringjobs.longhorn.io
kubectl -n longhorn get cronjob longhorn-backup-assignment
kubectl -n longhorn get jobs
kubectl -n longhorn get volumes.longhorn.io -L recurring-job.longhorn.io/daily-nas-backup
kubectl -n longhorn get backups.longhorn.io
```

Verify that each volume has a successful backup and periodically restore a
backup to a separate test volume. Restoring requires access to the NAS export;
the NAS is a separate failure domain from Longhorn, not an off-site backup.
