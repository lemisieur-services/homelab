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
    condition = toset(keys(unifi_traffic_route.this)) == toset(concat(
      ["trusted-wireguard", "iot-untrusted-wireguard"],
      [for network in ["management", "data", "services", "proxy", "guest"] : "other-wireguard-${network}"],
      flatten([
        for service in ["disneyplus", "primevideo", "youtube", "netflix", "appletvplus", "applemusic", "videotron"] : [
          for network in ["trusted", "iot-untrusted"] : "${service}-${network}"
        ]
      ])
    ))
    error_message = "Expected one WireGuard route per network and separate streaming routes for trusted and iot-untrusted."
  }

  assert {
    condition = alltrue([
      for network, key in {
        trusted       = "trusted-wireguard"
        iot-untrusted = "iot-untrusted-wireguard"
        management    = "other-wireguard-management"
        data          = "other-wireguard-data"
        services      = "other-wireguard-services"
        proxy         = "other-wireguard-proxy"
        guest         = "other-wireguard-guest"
      } :
      unifi_traffic_route.this[key].enabled &&
      unifi_traffic_route.this[key].destination == null &&
      length(unifi_traffic_route.this[key].source.networks) == 1 &&
      unifi_traffic_route.this[key].source.networks[0].id == unifi_network.networks[network].id &&
      unifi_traffic_route.this[key].network_id == local.traffic_route_network_ids[network == "trusted" ? "ext-wg-01" : network == "iot-untrusted" ? "ext-wg-02" : "ext-wg-03"] &&
      unifi_traffic_route.this[key].kill_switch_enabled
    ])
    error_message = "Each configured WireGuard source network must have an enabled all-destinations route with its kill switch enabled."
  }

  assert {
    condition = alltrue([
      for key, route in unifi_traffic_route.this :
      !route.enabled || contains(concat(
        ["trusted-wireguard", "iot-untrusted-wireguard"],
        [for network in ["management", "data", "services", "proxy", "guest"] : "other-wireguard-${network}"],
        flatten([
          for service in ["disneyplus", "primevideo", "youtube", "netflix", "appletvplus", "applemusic", "videotron"] : [
            for network in ["trusted", "iot-untrusted"] : "${service}-${network}"
          ]
        ])
      ), key)
    ])
    error_message = "Only configured service routes may override the WireGuard routes."
  }

  assert {
    condition = alltrue(flatten([
      for service in ["disneyplus", "primevideo", "youtube", "netflix", "appletvplus", "applemusic", "videotron"] : [
        for network in ["trusted", "iot-untrusted"] :
        length(unifi_traffic_route.this["${service}-${network}"].source.networks) == 1 &&
        unifi_traffic_route.this["${service}-${network}"].source.networks[0].id == unifi_network.networks[network].id &&
        unifi_traffic_route.this["${service}-${network}"].source.clients == null &&
        unifi_traffic_route.this["${service}-${network}"].destination.domain == tolist(local.traffic_route_definitions[service].destination.domain) &&
        unifi_traffic_route.this["${service}-${network}"].network_id == local.traffic_route_network_ids[local.traffic_route_definitions[service].network]
      ]
    ]))
    error_message = "Each service route must preserve its destination and outgoing network and match only its source network."
  }

  assert {
    condition = alltrue([
      for network in ["trusted", "iot-untrusted"] :
      alltrue([
        for domain in [
          "20f83058f-frontier.primevideo.com",
          "atv-ps.primevideo.com",
          "na.primevideo.com",
          "www.primevideo.com",
        ] : contains(unifi_traffic_route.this["primevideo-${network}"].destination.domain, domain)
      ])
    ])
    error_message = "Prime Video traffic routes must include the observed Prime Video subdomains."
  }

  assert {
    condition = alltrue([
      for network in ["trusted", "iot-untrusted"] :
      unifi_traffic_route.this["youtube-${network}"].enabled &&
      !unifi_traffic_route.this["youtube-${network}"].kill_switch_enabled &&
      unifi_traffic_route.this["youtube-${network}"].network_id == local.traffic_route_network_ids["wan1"] &&
      length(unifi_traffic_route.this["youtube-${network}"].source.networks) == 1 &&
      unifi_traffic_route.this["youtube-${network}"].source.networks[0].id == unifi_network.networks[network].id &&
      unifi_traffic_route.this["youtube-${network}"].destination.domain == tolist(local.traffic_route_definitions.youtube.destination.domain)
    ])
    error_message = "YouTube must route through WAN1 for trusted and iot-untrusted clients."
  }

  assert {
    condition = alltrue([
      for network in ["trusted", "iot-untrusted"] :
      unifi_traffic_route.this["videotron-${network}"].enabled &&
      !unifi_traffic_route.this["videotron-${network}"].kill_switch_enabled &&
      unifi_traffic_route.this["videotron-${network}"].network_id == local.traffic_route_network_ids["lab02-udmfiber-01"] &&
      unifi_traffic_route.this["videotron-${network}"].destination.domain == tolist(local.traffic_route_definitions.videotron.destination.domain)
    ])
    error_message = "Videotron traffic must route through lab02-udmfiber-01 for trusted and iot-untrusted clients."
  }

  assert {
    condition = alltrue([
      for network in ["trusted", "iot-untrusted"] :
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "collector.pabs.comcast.com") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "xtvapi.cloudtv.comcast.net") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "xfinityapi-production.r53.aae.comcast.net") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "xfinityapi-tango-production-active.r53.aae.comcast.net") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "xfinityapi-tango-production-aws-us-east-2-active.r53.aae.comcast.net") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "xfinityapi-tango-production-aws-us-east-2-green.r53.aae.comcast.net") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "mds.vl.comcast.net") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "merlin-playtimeservice-prod.codebig2.net") &&
      contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, "cdn.quebecorhub.com") &&
      alltrue(flatten([
        for stream in ["mdhd-mdhd", "hahd-hahd"] : [
          for number in range(1, 51) :
          contains(unifi_traffic_route.this["videotron-${network}"].destination.domain, format("vl-qn-cdnec%03d.vl-tve-linear-%s-hd.cdnsrv.videotron.ca", number, stream))
        ]
      ]))
    ])
    error_message = "Videotron traffic routes must include the Comcast collector and CDN hosts 001 through 050."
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
