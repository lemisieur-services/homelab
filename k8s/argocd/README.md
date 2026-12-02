# Argo CD

The `argocd` Application manages the installation using Helm chart
10.20.2 (Argo CD v3.6.3). The existing installation was applied as Kubernetes
manifests; no Helm release was found. Helm is used only to render manifests,
not to create a Helm release.

Automatic sync is enabled without pruning or self-healing. Before changing the
chart version or configuration, back up the Argo CD configuration and secrets
securely and review the complete diff, including CRDs, RBAC, services, and
workload changes. Upgrades can restart workloads and cause an interruption.

The chart manages `argocd-cm`, including the existing Dex configuration. Dex
references the `client-id` and `client-secret` keys in the `argocd-dex-oidc`
Kubernetes Secret, which must have the label
`app.kubernetes.io/part-of: argocd`. The chart does not manage this Secret.
Its ExternalSecret reads the `username` and `password` fields, respectively,
of the `argocd-dex-oidc` item in the 1Password `lab-k8s` vault through the
`onepassword-labk8s` ClusterSecretStore.

Before deploying the client ID reference, add the **existing** Pocket ID
client ID to the item's username field and the existing client secret to its
password field. Back up the Kubernetes Secret securely first; backups of the
previous `argocd-cm` also contain the client secret and must be treated as
sensitive. ESO will overwrite the Secret's data with the 1Password values.
The `argocd` and `argocd-config` Applications sync independently, so prepare
the Secret before merging the client ID reference. Pause `argocd-config`
reconciliation to prevent its self-healing from reverting the ExternalSecret,
apply it, and verify both target keys exist:

```sh
kubectl -n argocd annotate application argocd-config argocd.argoproj.io/skip-reconcile=true --overwrite
kubectl apply -f k8s/argocd/config/dex-oidc-secret.yaml
kubectl -n argocd wait --for=condition=Ready externalsecret/argocd-dex-oidc --timeout=2m
kubectl -n argocd get secret argocd-dex-oidc -o go-template='{{if and (index .data "client-id") (index .data "client-secret")}}Both keys present{{else}}Missing key{{end}}{{"\n"}}'
```

Confirm the values in 1Password match the existing Pocket ID credentials. If
either key is missing or ESO reports an error, do not merge the client ID
reference. After merging, resume reconciliation with:

```sh
kubectl -n argocd annotate application argocd-config argocd.argoproj.io/skip-reconcile-
```

Keep Kubernetes access and an authenticated session available, and test Pocket
ID sign-in in a fresh browser session.

The target uses `creationPolicy: Owner`: deleting or pruning the ExternalSecret
can also delete the Secret and disrupt sign-in. Restore the Secret from the
secure backup if rollback is needed. When rotating the credential, coordinate
the Pocket ID and 1Password updates and verify sign-in after ESO refreshes it.

The existing `argocd-config` Application automatically syncs the
command-parameter, RBAC, and SSH known-hosts ConfigMaps from `config`, rather
than using chart defaults, which differ from the live settings. The RBAC policy
contains an email address; this repository is public.

The custom CA is synced by External Secrets from the `root.crt` attachment
of the 1Password item `sslcert-rootca` through the `onepassword-labk8s`
ClusterSecretStore. For the initial migration, apply the ExternalSecret before
pushing the mount changes, then check that it is ready and its target key exists:

```sh
kubectl apply -f k8s/argocd/config/root-ca.yaml
kubectl -n argocd wait --for=condition=Ready externalsecret/custom-ca-certs --timeout=2m
kubectl -n argocd get secret custom-ca-certs -o go-template='{{if index .data "root-certs.crt"}}CA key present{{else}}CA key missing{{end}}{{"\n"}}'
```

The `argocd` and `argocd-config` Applications sync independently; a rollout
before the Secret exists cannot start the replacement pods, and pruning removes
the old ConfigMap. Keep Kubernetes access and an authenticated session
available, and verify both rollouts and a fresh sign-in. After rotating the CA,
restart the Dex and server pods because their `subPath` mounts do not update
in place.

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

Dex uses the image version supplied by the Argo CD chart, so chart upgrades
may also upgrade Dex. Its connector failure behavior remains fail-fast via
`DEX_CONTINUE_ON_CONNECTOR_FAILURE=false`.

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
Client-side apply migration is enabled by default, following the
[v3.2 to v3.3 upgrade guide](https://argo-cd.readthedocs.io/en/stable/operator-manual/upgrading/3.2-3.3/).
Review subsequent CRD syncs for field-manager conflicts.
