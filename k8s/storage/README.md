# NAS storage

The `nas-backup` StorageClass dynamically creates a directory per PVC on
`nas-01.lab.lemisieur.com:/backup_k8s_storage` using NFSv4.1 and the
`csi-driver-nfs` Argo CD Application. It is not the default StorageClass.
Use `storageClassName: nas-backup` and `accessModes: [ReadWriteMany]` in a
PVC to share it between pods, including pods on different nodes.

The NAS must allow NFSv4.1 access from the nodes and allow the CSI controller
to create directories in the export. Ensure DNS resolves the NAS from both
controller and node pods, and that NFS permissions, UID/GID mappings, and
root-squash settings allow the intended workloads to write. Do not disable
root squash without assessing the security implications.

Each PVC's requested capacity is not enforced as a directory quota by the NFS
CSI driver; configure quotas on the NAS if needed. The `Retain` reclaim
policy leaves the PV and its directory behind after a PVC is deleted. Clean
them up manually only after confirming the data is no longer needed.

The StorageClass and CSI driver are synced by separate Argo CD Applications.
Ensure the `csi-driver-nfs` Application has been installed and its controller
and node pods are ready before using the class. If the Applications in
`k8s/argocd/apps` are not already managed by Argo CD, apply
`k8s/argocd/apps/csi-driver-nfs.yaml` manually.

Verify provisioning with a test RWX PVC, then mount it in two pods scheduled
on different nodes and check that each can read a file written by the other.
Delete the test PVC and manually clean up its retained PV and NAS directory.
