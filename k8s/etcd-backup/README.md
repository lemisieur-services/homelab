# Omni etcd backups from Backblaze B2

Omni creates the etcd snapshots in Backblaze B2. This CronJob copies the
contents of the configured B2 bucket to a `nas-backup` PVC daily at 08:00 UTC.
It does not trigger an Omni backup. Because Omni uses a 24-hour interval
rather than a fixed time, a snapshot can take up to a day to reach the NAS.

The job uses `rclone copy`: it keeps local files that are removed from B2, but
updates a local file when an object with the same name changes. It copies the
whole bucket, preserving object paths, including objects for other clusters.
It does not copy hidden or older B2 object versions.

After a successful copy, the job deletes PVC files older than 90 days and
permanently deletes B2 objects older than 30 days, including hidden and older
versions that were not copied to the PVC. Age is based on modification time,
not the date the job copied the file. Retention applies to the whole bucket
and PVC, including objects for other clusters; use a dedicated bucket and
PVC. Cleanup can remove every backup if all backups are older than the
retention periods. A failed transfer or an empty bucket prevents cleanup; a
failed cleanup fails the Job. Monitor failures, last successful execution,
and NAS free space.

## Prerequisites

1. Enable and verify Omni's scheduled B2 backups separately. Check that the
   bucket contains the expected snapshots.
2. Create a dedicated Backblaze B2 application key scoped to that bucket with
   `listBuckets`, `listFiles`, `readFiles`, and `deleteFiles` permissions.
   Write permissions are not required.
3. In the 1Password `lab-k8s` vault, create an item named `omni-b2-backup`
   with fields `application-key-id`, `application-key`, and `bucket`.
   The bucket field must contain the bucket name only, not a URL or prefix.
   The `onepassword-labk8s` ClusterSecretStore supplies these to the Job.
   Do not commit credentials to Git.
4. Ensure NFS CSI and `nas-backup` are ready, and UID/GID 1000 can write to
   the provisioned directory. The requested 10Gi is not an NFS quota;
   configure a NAS quota if needed. If the bucket is large, the 12-hour Job
   deadline may need adjustment.
5. Sync `k8s/argocd/apps/etcd-backup.yaml` through Argo CD, or apply the
   Application manually if the apps directory is not managed.

Restrict access to the namespace and NAS export: backup objects contain
sensitive cluster state. The StorageClass retains its PV after PVC deletion;
the Argo CD annotations also prevent automatic PVC pruning/deletion.

## Verification and recovery

```sh
kubectl -n etcd-backup wait --for=condition=Ready externalsecret/omni-b2-backup --timeout=2m
kubectl -n etcd-backup get pvc,cronjob
kubectl -n etcd-backup create job --from=cronjob/etcd-backup etcd-backup-test
kubectl -n etcd-backup logs job/etcd-backup-test -c copy
kubectl -n etcd-backup get jobs,pods
```

Keep objects in B2 long enough to allow for missed or failed copy runs.
Compare the object paths and sizes on the NAS with B2 and verify the Job
completed successfully. Test recovery in an isolated environment using the
[Omni recovery procedure](https://docs.siderolabs.com/omni/cluster-management/restore-etcd-of-a-cluster-managed-by-cluster-templates).
These are copies of Omni's backup objects, not standalone Talos snapshot
files; copying them to a PVC alone does not configure Omni to restore from
the NAS. Keep the Omni cluster configuration and recovery credentials
available separately, and verify how to restore the copied objects to an
Omni-accessible backup store before relying on them for disaster recovery.
