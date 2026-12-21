# Namespace compute quotas

The `resource-quotas` Argo CD Application manages provisional CPU and memory
quotas for certmanager, headlamp, homepage, isponsorblocktv, and uptimekuma.
Critical infrastructure, scheduled automation, and currently unused namespaces
are excluded pending a separate assessment.

These values use current metrics samples, not historical peaks: no historical
metrics service was available when they were chosen. Each namespace has a
LimitRange to supply missing requests and limits to new containers. Existing
explicit values take precedence. The defaults are 100m CPU and 256Mi memory
requested, with limits of 1 CPU and 1Gi memory per container. The quota allows
two default-sized containers, or three in homepage for its two replicas and a
rolling-update surge. The requests quota allows 1 CPU and 1Gi per namespace.

LimitRanges only affect newly admitted pods; existing pods are not retroactively
limited. New limits can throttle CPU or cause memory-related termination, and
quota exhaustion can block new pods or rollouts. Before merging, review each
workload's peaks and expected scaling, including any explicit limits. After
syncing, check quota usage, pod events, rollout health, and OOM kills. Adjust
the manifests before adding replicas or containers. Collect historical metrics
and revisit these provisional values before expanding coverage.

```sh
kubectl get resourcequota,limitrange -A
kubectl describe resourcequota -n homepage compute
kubectl get events -A --field-selector reason=FailedCreate
kubectl top pods -A --containers
```

The Argo CD Application follows `main` and syncs automatically after the
manifests are merged. Deleting its quota or LimitRange manifests from Git will
prune the corresponding resources.
