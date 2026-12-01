# Argo CD

The `argocd` Application manages the installation using Helm chart
10.2.2 (Argo CD v3.4.6). The existing installation was applied as Kubernetes
manifests; no Helm release was found. Helm is used only to render manifests,
not to create a Helm release.

Automatic sync is enabled without pruning or self-healing. Before changing the
chart version or configuration, back up the Argo CD configuration and secrets
securely and review the complete diff, including CRDs, RBAC, services, and
workload changes. Upgrades can restart workloads and cause an interruption.

The chart manages `argocd-cm`, including the existing Dex configuration. Dex
references the `client-secret` key in the `argocd-dex-oidc` Kubernetes Secret,
which must exist with the label `app.kubernetes.io/part-of: argocd` before
syncing. The secret is not managed by the chart and must be backed up securely.
Backups of the previous `argocd-cm` contain the client secret and must also be
treated as sensitive.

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

The chart manages six ingress NetworkPolicies. Seven pre-existing, untracked
policies remain in the namespace, including the ApplicationSet controller
policy; Kubernetes combines overlapping policies additively. The cluster uses
Flannel without an identified NetworkPolicy enforcement plugin, so these
policies do not currently provide traffic isolation. Validate connectivity and
the combined rules before introducing an enforcement plugin or removing the
old policies. Automatic pruning is disabled, so disabling chart policies
later will not remove previously created policies automatically.

Dex is pinned to v2.45.1, the chart's default version. Its connector failure
behavior remains fail-fast via `DEX_CONTINUE_ON_CONNECTOR_FAILURE=false`.

After a Dex upgrade, check the Dex rollout and test Pocket ID sign-in in a
fresh browser session; pod readiness alone does not verify SSO. Keep an existing
authenticated session and Kubernetes access available. If sign-in fails, revert
the Dex change in Git and allow Argo CD to sync the previous image, then check
the rollout and sign-in again.

The existing workload selectors differ from the chart's immutable selectors.
They are preserved on sync; do not remove the selector ignore rules without a
separate migration plan. Reassess the chart values, external configuration, and
diff before each future upgrade.

CRDs use server-side apply to avoid the Kubernetes annotation size limit.
Client-side apply migration remains disabled with `ClientSideApplyMigration=false`
from the upgrade from v3.2.6 because its preliminary apply can hit the same
limit. Follow the
[v3.2 to v3.3 upgrade guide](https://argo-cd.readthedocs.io/en/stable/operator-manual/upgrading/3.2-3.3/)
and remove that option in a separate change after upgrading to restore
client-side apply migration; review the resulting sync for field-manager
conflicts.
