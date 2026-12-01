# Argo CD

The `argocd` Application adopts the existing installation using Helm chart
9.3.7 (Argo CD v3.2.6). The existing installation was applied as Kubernetes
manifests; no Helm release was found. Helm is used only to render manifests,
not to create a Helm release.

Automatic sync is disabled. Adding the Application does not itself change the
installation. Before the first manual sync, back up the Argo CD configuration
and secrets securely and review the complete diff, including CRDs, RBAC,
services, and workload changes. Chart adoption can restart workloads and cause
an interruption even though the images are pinned to their current versions.
Do not sync until the differences are understood and acceptable.

The chart manages `argocd-cm`, including the existing Dex configuration. Dex
references the `client-secret` key in the `argocd-dex-oidc` Kubernetes Secret,
which must exist with the label `app.kubernetes.io/part-of: argocd` before
syncing. The secret is not managed by the chart and must be backed up securely.
Until the Application is synced, the existing `argocd-cm` still contains the
client secret directly; treat any backups of it as sensitive.

The existing `argocd-config` Application automatically syncs the
command-parameter, RBAC, SSH known-hosts, and custom CA ConfigMaps from
`config`. These are defined directly rather than using chart defaults, which
differ from the live settings. The CA certificate and RBAC policy contain an
email address; this repository is public. After rotating the CA, restart the
Dex and server pods because their `subPath` mounts do not update in place.

The TLS and notifications ConfigMaps and secrets remain externally managed.
The chart always renders the GPG ConfigMap, so its existing data is preserved
through `RespectIgnoreDifferences`. The existing Redis secret is also
required.

The existing workload selectors differ from the chart's immutable selectors.
They are preserved on sync; do not remove the selector ignore rules without a
separate migration plan. Reassess the chart values, external configuration, and
diff before each future upgrade.

CRDs use server-side apply to avoid the Kubernetes annotation size limit.
Client-side apply migration is disabled with `ClientSideApplyMigration=false`,
the option recognized by the v3.2.6 controller, because its preliminary apply
can hit the same limit.
