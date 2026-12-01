# UniFi networks

Define networks as a map under `networks` in `subnets.yaml`. Each map key is
the stable OpenTofu resource key; changing it makes OpenTofu treat the entry as
a different resource. `name` is required; the network purpose is configured as
`corporate` in [main.tf](../main.tf). The configuration supports the LAN,
DHCP, IPv6, and firewall-zone fields listed there. See the
[provider documentation](https://registry.terraform.io/providers/filipowm/unifi/1.1.0/docs/resources/network)
for field meanings, defaults, and supported values. Do not put credentials in
this YAML file.

Import an existing network before applying its definition:

```sh
tofu import 'unifi_network.networks["management"]' '<network-id>'
```

Review the plan carefully before applying: provider defaults or settings not
shown in the original output may still cause updates. Removing an entry plans
to destroy the network.

## Firewall zones

In `zones.yaml`, list network map keys from `subnets.yaml` under a zone's
`networks`. OpenTofu resolves them to network IDs. A network listed there must
not also have a `firewall_zone_id` in `subnets.yaml`: manage its membership
from only one side. Each zone's list represents its complete membership, so
include all networks that should remain in the zone and review changes before
applying.

Import existing zones before applying their definitions, for example:

```sh
tofu import 'unifi_firewall_zone.this["internal"]' '<zone-id>'
```
