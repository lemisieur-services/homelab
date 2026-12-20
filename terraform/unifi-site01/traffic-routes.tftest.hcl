mock_provider "unifi" {}
mock_provider "unifi-community" {}

variables {
  api_url               = "https://unifi.example.com"
  api_key               = "test-key"
  import_traffic_routes = false
}

run "traffic_routes" {
  command = apply

  assert {
    condition     = toset(keys(unifi_traffic_route.this)) == toset(keys(local.traffic_routes))
    error_message = "Each YAML route must have a corresponding traffic route."
  }

  assert {
    condition = alltrue([
      for key, route in local.traffic_routes :
      unifi_traffic_route.this[key].description == try(route.description, null) &&
      (try(route.enabled, null) == null ? true : unifi_traffic_route.this[key].enabled == route.enabled) &&
      (try(route.kill_switch_enabled, null) == null ? true : unifi_traffic_route.this[key].kill_switch_enabled == route.kill_switch_enabled) &&
      (try(route.network, null) == null ? true : unifi_traffic_route.this[key].network_id == local.traffic_route_network_ids[route.network]) &&
      (try(route.network_id, null) == null ? true : unifi_traffic_route.this[key].network_id == route.network_id) &&
      (try(route.site, null) == null ? true : unifi_traffic_route.this[key].site == route.site) &&
      unifi_traffic_route.this[key].next_hop == try(route.next_hop, null)
    ])
    error_message = "Traffic route settings must match their YAML definitions."
  }

  assert {
    condition = alltrue([
      for key, route in local.traffic_routes :
      try(route.destination, null) == null ? unifi_traffic_route.this[key].destination == null : (
        try(unifi_traffic_route.this[key].destination.domain, null) == try(tolist(route.destination.domain), null) &&
        try(unifi_traffic_route.this[key].destination.region, null) == try(tolist(route.destination.region), null) &&
        length(try(unifi_traffic_route.this[key].destination.ip, null) == null ? [] : unifi_traffic_route.this[key].destination.ip) == length(try(route.destination.ip, null) == null ? [] : route.destination.ip) &&
        alltrue([
          for index, ip in try(route.destination.ip, null) == null ? [] : route.destination.ip :
          unifi_traffic_route.this[key].destination.ip[index].address == ip.address &&
          unifi_traffic_route.this[key].destination.ip[index].ports == try(tolist(ip.ports), null)
        ])
      )
    ])
    error_message = "Destination filters must match their YAML definitions."
  }

  assert {
    condition = alltrue([
      for key, route in local.traffic_routes :
      try(route.source, null) == null ? unifi_traffic_route.this[key].source == null : (
        try(unifi_traffic_route.this[key].source.clients, null) == try(tolist(route.source.clients), null) &&
        (try(route.source.networks, null) == null ? unifi_traffic_route.this[key].source.networks == null : length(unifi_traffic_route.this[key].source.networks) == length(route.source.networks) && alltrue([
          for index, network in route.source.networks :
          unifi_traffic_route.this[key].source.networks[index].id == unifi_network.networks[network].id
        ]))
      )
    ])
    error_message = "Source filters must preserve clients and resolve network keys to IDs."
  }
}
