# Homelab

This repository contains the configurations I use to manage my personal homelab. It is shared publicly for reference and inspiration — feel free to browse, but please read the disclaimer below before using anything here.

## Table of Contents

- [Homelab](#homelab)
  - [Table of Contents](#table-of-contents)
  - [Disclaimer](#disclaimer)
  - [Overview](#overview)
  - [Directory Structure](#directory-structure)
  - [Workload replicas](#workload-replicas)
  - [License](#license)

## Disclaimer

> **This repository is provided as-is, without any warranty or guarantee of any kind.**
>
> The configurations and scripts here are what I personally use to manage my own homelab. They are shared for reference only. I make no claims that they will work in your environment, and I am not responsible for any issues that may arise from using them. Use at your own risk.

## Overview

This is my personal homelab repository. It houses all the Kubernetes manifests, network configurations, and tooling I use to run and automate my homelab environment. The setup is built around ArgoCD for GitOps-style deployments and Traefik as the ingress controller.

## Directory Structure

- **k8s/**: Kubernetes manifests for all services deployed in the homelab.
  - **argocd/**: ArgoCD Application definitions for GitOps deployments.
  - **homepage/**: Configuration for the homelab dashboard.
  - **traefik/**: Traefik ingress controller configuration and TLS certificates.
  - **eso/**: External Secrets Operator configuration (secrets sourced from Azure Key Vault).
  - **longhorn/**: Longhorn distributed storage configuration.
  - **etcd-backup/**: Daily copies of Omni etcd backups from Backblaze B2 to NAS storage.
  - **oauth2-proxy/**: OAuth2 Proxy for authentication.
  - **onepassword-connect/**: Service-only 1Password Connect deployment and SecretStore.
  - **uptimekuma/**: Uptime Kuma monitoring configuration.
  - **monitoring/**: Prometheus, Grafana (Pocket ID sign-in), Alertmanager, Loki and Alloy.
  - **isponsorblocktv/**: iSponsorBlockTV deployment, persistent storage, and TV pairing instructions.
  - **certmanager/**: Homelab Cert Manager deployment, PVC-backed data, and Traefik ingress (clm.lab.lemisieur.com).
  - **seerr/**: Overseerr/Jellyseerr configuration.
  - **renovate/**: Renovate bot configuration for automated dependency updates.
  - **gh-arc/**: GitHub Actions Runner Controller configuration.
  - **headlamp/**: Headlamp ingress and deployment prerequisites.
- **terraform/dns/**: Terraform configuration for Technitium DNS zones and records.

## Workload replicas

Traefik, oauth2-proxy, 1Password Connect, and Homepage are configured with two
replicas and prefer different nodes. This is a scheduling preference, not a
guarantee; Traefik, Connect, and Homepage also require nodes labeled
`node.kubernetes.io/class: proxy`. Verify capacity, readiness, and placement
after Argo CD syncs, for example with `kubectl get pods -A -o wide`.

The following need further changes or assessment before adding replicas:

- Grafana, Headlamp, Pocket ID, Uptime Kuma, Homelab Cert Manager, and
  iSponsorBlockTV use single-node ReadWriteOnce storage; shared storage alone
  would not establish safe concurrent writes. iSponsorBlockTV also runs a
  worker against paired TVs.
- Loki uses local filesystem storage, and Garage uses a single-node layout and
  replication factor of one; both need an application-specific storage and
  replication design.
- Alloy currently collects all cluster logs and events from one process;
  additional uncoordinated replicas would duplicate ingestion.
- Controllers and other chart-managed components require component-specific
  leader election, sharding, or HA assessment. In particular, Argo CD's Dex
  uses in-memory state, and its Redis and application controller have separate
  HA requirements. Renovate is a scheduled job, not a long-running Deployment.

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.
