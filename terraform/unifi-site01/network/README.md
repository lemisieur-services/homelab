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

## Policy-based routes

Define traffic routes as a map under `traffic_routes` in
`traffic-routes.yaml`. Keys are stable OpenTofu resource keys. For example:

```yaml
traffic_routes:
  iot-updates:
    description: Route IoT updates through a VPN
    enabled: true
    kill_switch_enabled: true
    network: lab02-udmfiber-01
    destination:
      domain:
        - updates.example.com
    source:
      networks:
        - iot-untrusted
```

`source.networks` contains keys from `subnets.yaml`, not controller IDs.
Optionally specify `source.clients` as a list of objects with a `mac` field.
Omitting `source` matches all clients. `destination` supports exactly one
of `domain`, `region`, or `ip`; omit it to match all internet traffic.
IP destinations are objects with an `address` and optional `ports` list.
The optional `network` selects an outgoing network or VPN by a key in
`local.traffic_route_network_ids` in
[traffic-route-networks.tf](../traffic-route-networks.tf). Alternatively,
set `network_id` to a controller ID directly; do not specify both. If neither
is set, the provider defaults to the primary WAN. `next_hop` and
`site` are also optional. See the
[traffic route documentation](https://registry.terraform.io/providers/ubiquiti-community/unifi/0.65.0/docs/resources/traffic_route)
for details and defaults.

For one route per source network with shared destination and outgoing settings,
use `source_networks` instead of `source`. It creates a separate route for
each network key, with the key and description suffixed by `-<network>`.
Changing an existing route to this form destroys the original route and creates
the new ones. Do not specify `import_id` for routes created this way.

The configured all-destinations routes send `trusted` through `ext-wg-01`,
`iot-untrusted` through `ext-wg-02`, and the other listed networks through
`ext-wg-03`, with kill switches enabled. Enabled streaming-specific routes
send matching traffic from `trusted` and `iot-untrusted` through their
configured outgoing network instead. Add new networks to the appropriate
route when updating `subnets.yaml`.

Traffic routes use the community UniFi provider alongside the existing
provider, with the same controller URL and API key. To adopt an existing
route, add its controller ID as `import_id` to its YAML entry. OpenTofu
will include the import in the plan; review it and any proposed changes
before applying. Imports can be disabled with `import_traffic_routes`, but
doing so before adoption will plan to create duplicates. Alternatively,
import it manually:

```sh
tofu import 'unifi_traffic_route.this["iot-updates"]' '<route-id>'
```

Review the plan before applying, especially route targets, source filters,
enabled state and kill switch. Removing an entry destroys its managed route.

## Firewall policies and groups

Define reusable address and port groups in `firewall.yaml` under
`firewall_groups`, and zone-based rules under `firewall_policies`. Group types
are `address-group` and `port-group`. `source.zone` and `destination.zone` use
keys from `zones.yaml`; `external` and `vpn` refer to UniFi's built-in zones.
Endpoint selectors can use `ips`, raw `network_ids`, `client_macs`, `port`,
or `ip_group`/`port_group` references to keys in `firewall_groups`. Keep port
values as strings so comma-separated ports and ranges are preserved.

The map key is the stable OpenTofu resource key and is also the default name;
set `name` only when the controller name differs or collides with another
policy. Omitted policy values default to `ALLOW`, enabled, return traffic
enabled, protocol `all`, and the provider's standard `ALL`/`BOTH`/no-logging
settings. Endpoint target and port matching default to `ANY`; schedule mode
defaults to `ALWAYS`. Specify only values that differ from these defaults.

`import_id` holds the controller ID for each existing group or custom policy.
The configuration imports the 56 custom policies and six groups currently
referenced by them. UniFi's predefined and derived policies, including
generated return-traffic rules, remain controller-managed.

The core UniFi provider manages firewall groups and policies with a
`match_ip_sec_type`; the community provider manages the other policies so
comma-separated port selectors remain intact. Schedules retain the
controller's date and time fields even when `mode` is `ALWAYS`; do not remove
those values merely because they appear unused. `network_ids` are raw
controller IDs, not keys from `subnets.yaml`.

The core provider rejects explicitly configured empty `connection_states` and
schedule `repeat_on_days` lists, so those empty controller values are retained
without managing changes to them. The providers also do not expose policy
ordering or `report_flow` as configurable fields; these remain
controller-managed. Review the plan before applying, especially policy action,
zone direction, selectors, enabled state, return-traffic behavior and schedule.
Removing a policy destroys it; remove references before removing a group.
