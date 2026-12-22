# Kubernetes

This directory contains the Kubernetes configurations for my homelab.
Argo CD manages deployments, with Traefik providing ingress. These manifests
are specific to my cluster and infrastructure; review their assumptions about
storage, networking, secrets, and node labels before applying them elsewhere.

Some service directories have their own README with setup steps or
service-specific warnings:

- [Argo CD](argocd/README.md)
- [etcd backups](etcd-backup/README.md)
- [Garage](garage/README.md)
- [Headlamp](headlamp/README.md)
- [iSponsorBlockTV](isponsorblocktv/README.md)
- [Longhorn](longhorn/README.md)
- [OAuth2 Proxy](oauth2-proxy/README.md)
- [Pocket ID](pocketid/README.md)
- [Resource quotas](resource-quotas/README.md)
- [Storage](storage/README.md)
- [Uptime Kuma](uptimekuma/README.md)

## Workload replicas and availability

Traefik, OAuth2 Proxy, 1Password Connect, and Homepage are configured with two
replicas and prefer different nodes. This is a scheduling preference, not a
guarantee; Traefik, Connect, and Homepage also require nodes labeled
`node.kubernetes.io/class: proxy`. Verify capacity, readiness, and placement
after Argo CD syncs, for example with `kubectl get pods -A -o wide`.

The following need further changes or assessment before adding replicas:

- Headlamp, Pocket ID, Uptime Kuma, Homelab Cert Manager, and iSponsorBlockTV
  use single-node ReadWriteOnce storage; shared storage alone would not
  establish safe concurrent writes. iSponsorBlockTV also runs a worker against
  paired TVs.
- Garage uses a single-node layout and replication factor of one; it needs an
  application-specific storage and replication design.
- Controllers and other chart-managed components require component-specific
  leader election, sharding, or HA assessment. In particular, Argo CD's Dex
  uses in-memory state, and its Redis and application controller have separate
  HA requirements. Renovate is a scheduled job, not a long-running Deployment.
