# Monitoring

Three Argo CD Applications in the `monitoring` AppProject deploy to the
`monitoring` namespace:

| Application | Chart | What it runs |
| --- | --- | --- |
| `kube-prometheus-stack` | prometheus-community `kube-prometheus-stack` | Prometheus Operator, Prometheus, Alertmanager, Grafana, kube-state-metrics, node-exporter, default dashboards and alert rules |
| `loki` | grafana-community `loki` | Loki in monolithic mode, storing logs on a Longhorn volume |
| `alloy` | grafana `alloy` | One Alloy replica that ships every pod's logs and the Kubernetes events to Loki |

This folder holds the namespace, the ExternalSecrets and the Traefik routes,
and is synced by the `kube-prometheus-stack` Application.

| URL | Authentication |
| --- | --- |
| `https://grafana.k8s.lab.lemisieur.com` | Grafana's own Pocket ID (OIDC) login |
| `https://prometheus.k8s.lab.lemisieur.com` | `oauth2-signin` middleware |
| `https://alertmanager.k8s.lab.lemisieur.com` | `oauth2-signin` middleware |

## Prerequisites

1. In Pocket ID, create an OIDC client for Grafana:
   - Callback URL: `https://grafana.k8s.lab.lemisieur.com/login/generic_oauth`
   - PKCE enabled (Grafana sends a PKCE challenge).
   - Optionally restrict the client's allowed user groups. Every user
     the client lets in gets at least the Viewer role.
2. In Pocket ID, create the groups that map to Grafana roles. The **group
   name** (not the display name) is what appears in the `groups` claim:
   - `grafana_admins`: Grafana server admin and organisation Admin
   - `grafana_editors`: Editor
   - anyone else: Viewer

   The role is re-evaluated at every login, so changes in Pocket ID apply the
   next time the user signs in.
3. In the 1Password `lab-k8s` vault, which the `onepassword-labk8s`
   ClusterSecretStore reads, create:
   - `grafana-oauth`: the Pocket ID client ID in `username` and the client
     secret in `password`.
   - `grafana-admin`: a local admin user name in `username` and a long
     random password in `password`. The login form is hidden, so this
     account is a break-glass for the HTTP API only (see below).

   The existing `sslcert-rootca` item supplies the root CA that Grafana uses
   to trust `https://fed.lab.lemisieur.com`.
4. DNS and TLS are already covered by the `*.k8s.lab.lemisieur.com` wildcard
   record and the `k8s-lab-lemisieur-com` certificate.
5. The `argocd-config` Application creates the `monitoring` AppProject from
   `k8s/argocd/projects`. If the Applications in `k8s/argocd/apps` are not
   registered automatically, apply `kube-prometheus-stack.yaml` first (it
   creates the namespace and the Prometheus Operator CRDs), then `loki.yaml`
   and `alloy.yaml`. Until the namespace exists, the other two retry their
   syncs.

## Verification

```sh
kubectl -n monitoring get externalsecret,pvc,pods
kubectl -n argocd get applications kube-prometheus-stack loki alloy
```

All three ExternalSecrets should be `SecretSynced`. Then sign in to Grafana
in a private window through **Sign in with Pocket ID**, and check:

- **Dashboards > Kubernetes / Compute Resources / Cluster** shows data.
- **Explore > Loki** with `{namespace="monitoring"}` returns log lines.
- **Status > Target health** in Prometheus has no unexpected down targets.

If the login fails, check the Grafana log with
`kubectl -n monitoring logs deploy/kube-prometheus-stack-grafana -c grafana`.
`x509: certificate signed by unknown authority` means the root CA does not
validate the Pocket ID certificate. `invalid_client` means the client ID or
secret is wrong. Reloader restarts Grafana when `root-ca`, `grafana-oidc` or
`grafana-admin` change.

### Break-glass access

The local admin can still use the HTTP API with basic authentication, for
example to promote a user if nobody is in `grafana_admins`:

```sh
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
curl -u "$ADMIN_USER:$ADMIN_PASSWORD" http://localhost:3000/api/users
```

To bring back the login form temporarily, set
`grafana.grafana.ini.auth.disable_login_form` to `false`.

## Root CA

The `root-ca` ExternalSecret copies the `root.crt` attachment of the
1Password item `sslcert-rootca` into the namespace, as in the other
projects. Every component that makes its own TLS connections mounts it and
lists its folder in `SSL_CERT_DIR`, so the lab root CA is trusted in
addition to the image's public CA bundle:

| Component | Mount path | Used for |
| --- | --- | --- |
| Grafana | `/etc/grafana/root-ca` | Pocket ID login (also set as `tls_client_ca`), HTTPS datasources, plugins and contact points |
| Prometheus | `/etc/prometheus/secrets/root-ca` | HTTPS scrape targets |
| Alertmanager | `/etc/alertmanager/secrets/root-ca` | Notification webhooks |
| Loki | `/etc/loki/root-ca` | Object storage such as `s3.lab.lemisieur.com` |
| Alloy | `/etc/alloy/root-ca` | HTTPS endpoints in its pipeline |

A scrape config can also reference the file directly, for example
`tlsConfig.ca.secret: {name: root-ca, key: root.crt}` in a ServiceMonitor in
this namespace.

Go reads the CA once at startup. Reloader restarts Grafana, Loki and Alloy
when the Secret changes; Argo CD ignores the `STAKATER_*` variables it adds.
Prometheus and Alertmanager are managed by the Prometheus Operator, which
would undo Reloader's changes. After rotating the CA, delete their pods so
the StatefulSets recreate them:

```sh
kubectl -n monitoring delete pod \
  prometheus-kube-prometheus-stack-prometheus-0 \
  alertmanager-kube-prometheus-stack-alertmanager-0
```

## Talos control-plane metrics

Talos binds the controller manager, scheduler, kube-proxy and etcd metrics
endpoints to localhost, so their scraping is disabled in
`kube-prometheus-stack` to avoid permanently failing targets and alerts.
To monitor them, patch every control-plane node so they listen on the node
address. This exposes unauthenticated etcd and kube-proxy metrics on the
node network:

```yaml
cluster:
  controllerManager:
    extraArgs:
      bind-address: 0.0.0.0
  scheduler:
    extraArgs:
      bind-address: 0.0.0.0
  proxy:
    extraArgs:
      metrics-bind-address: 0.0.0.0:10249
  etcd:
    extraArgs:
      listen-metrics-urls: http://0.0.0.0:2381
```

Then set `kubeControllerManager`, `kubeScheduler`, `kubeProxy` and `kubeEtcd`
back to `enabled: true` in `k8s/argocd/apps/kube-prometheus-stack.yaml`.
The chart's etcd defaults already match the plain-HTTP listener on port 2381.

The namespace enforces the `privileged` Pod Security level because
node-exporter uses the host network, PID namespace and root filesystem.

## Storage and retention

| Volume | PVC | Size | Contents and retention |
| --- | --- | --- | --- |
| Loki | `storage-loki-0` | 5Gi | All log data (chunks, index, WAL, compactor state); 14 days |
| Grafana | `grafana-data` | 5Gi | Database (users, dashboards, preferences, alert state) and plugins |
| Prometheus | `prometheus-kube-prometheus-stack-prometheus-db-…-0` | 20Gi | 15 days or 18 GB, whichever comes first |
| Alertmanager | `alertmanager-kube-prometheus-stack-alertmanager-db-…-0` | 1Gi | 120 hours of silences and notification state |

All are on `local-ssd` (Longhorn, two replicas). A Longhorn volume is a
block device, so its size is a hard limit. The storage class's reclaim
policy is `Retain`.

**Loki** has no size-based retention: if the logs for 14 days don't fit in
5Gi, ingestion fails once the volume is full. The default
`KubePersistentVolumeFillingUp` alerts warn before that. Shorten
`loki.limits_config.retention_period` if needed. Its PVC comes from the
StatefulSet's volume claim template, so Argo CD never deletes it. To shrink
the volume, pause Argo CD reconciliation, stop and delete the StatefulSet and
its pod, then delete the `storage-loki-0` PVC. Resume reconciliation to create
a new PVC at the configured size. The new volume starts without the old logs;
the old PV and Longhorn volume remain because the reclaim policy is `Retain`
and must be cleaned up separately. To grow the volume later, edit the PVC
(the class allows expansion); the template's size is immutable, so changing it
in Git requires deleting the StatefulSet with `--cascade=orphan` first.

**Grafana** uses `grafana-data`, defined in this folder rather than by the
chart, with `Prune=false,Delete=false` so it survives both pruning and
deleting the Application. Its search index (`/var/lib/grafana-search`) is on
an `emptyDir` and is rebuilt at startup. Grafana uses the `Recreate`
strategy, so it is briefly down during upgrades.

Dashboards made in the UI live only in Grafana's volume. For dashboards
managed in Git, create a ConfigMap with the label `grafana_dashboard: "1"`
containing the dashboard JSON. The Grafana sidecar loads it. The initial
Git-managed dashboards are:

| Dashboard | Contents |
| --- | --- |
| `Homelab / Kubernetes` | Ready nodes, running pods, CPU and memory by namespace, and container restarts |
| `Homelab / Logs` | Loki log rate, filtered container logs, and Kubernetes events |
| `Homelab / Persistent Volumes` | PVC usage, used space, and available space |
| `Homelab / Traefik` | Request rates, errors, latency, and busiest services |
| `Homelab / Longhorn` | Volume health, disk usage, actual volume size per replica, throughput, and IOPS |

The metrics dashboards use the Prometheus datasource provisioned by
`kube-prometheus-stack`; the logs dashboard uses the Loki datasource.

## Alerts

Alertmanager has no receivers configured yet, so firing alerts are visible
only in the Alertmanager and Grafana UIs. Add a receiver, for example ntfy,
email or a webhook, under `alertmanager.config` in the Application values,
and keep its credentials in 1Password.

## Adding scrape targets

Prometheus selects every ServiceMonitor, PodMonitor, Probe, ScrapeConfig and
PrometheusRule in the cluster, regardless of labels. The ServiceMonitors in
this folder select Traefik's internal metrics service and Longhorn's manager
service across namespaces. Traefik's metrics service is enabled in its
Application; Longhorn already exposes its manager metrics. Keeping these
ServiceMonitors in the monitoring Application avoids making Traefik or
Longhorn depend on the Prometheus Operator CRDs during their own syncs.
Check **Status > Target health** in Prometheus for both targets after sync.
Other applications, such as Argo CD, can expose metrics by enabling their
charts' ServiceMonitor options.

## Logs

Alloy reads logs through the Kubernetes API (`pods/log`), so it needs no host
mounts. It labels streams with `namespace`, `pod`, `container`, `node` and
`app`. Kubernetes events are stored in the stream with
`job="loki.source.kubernetes_events"`. Talos system service logs are not
collected.

To move Loki's chunks to Garage, create a bucket and a key in the Garage
Application, provide the credentials through an ExternalSecret, and switch
`loki.storage.type` to `s3` with the endpoint
`http://garage.garage.svc.cluster.local:3900`, region `garage` and
`s3ForcePathStyle: true`. Add a schema entry with a future `from` date that
uses `object_store: s3`. The existing filesystem data remains readable until
it ages out.
