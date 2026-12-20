terraform {
  required_version = ">= 1.13.0"

  backend "s3" {
    bucket                      = "terraform-states"
    key                         = "unifi/unifi-01.tfstate"
    use_lockfile                = true
    use_path_style              = true
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
  }

  required_providers {
    unifi = {
      source  = "registry.terraform.io/filipowm/unifi"
      version = "1.1.0"
    }
    unifi-community = {
      source  = "registry.terraform.io/ubiquiti-community/unifi"
      version = "0.65.0"
    }
  }
}

provider "unifi" {

  api_url = var.api_url
  api_key = var.api_key
}

provider "unifi-community" {
  api_url = var.api_url
  api_key = var.api_key
}

locals {
  networks                  = yamldecode(file("${path.module}/network/subnets.yaml")).networks
  zones                     = yamldecode(file("${path.module}/network/zones.yaml")).zones
  traffic_route_definitions = yamldecode(file("${path.module}/network/traffic-routes.yaml")).traffic_routes
  traffic_routes = merge(
    { for key, route in local.traffic_route_definitions : key => route if try(route.source_networks, null) == null },
    {
      for expanded in flatten([
        for key, route in local.traffic_route_definitions : [
          for source_network in try(route.source_networks, []) : {
            key = "${key}-${source_network}"
            route = merge(route, {
              description = "${route.description}-${source_network}"
              source      = { networks = [source_network] }
            })
          }
        ]
      ]) : expanded.key => expanded.route
    }
  )
}

resource "unifi_network" "networks" {
  for_each = local.networks

  name                          = each.value.name
  purpose                       = "corporate"
  site                          = try(each.value.site, null)
  subnet                        = try(each.value.subnet, null)
  vlan_id                       = try(each.value.vlan_id, null)
  enabled                       = try(each.value.enabled, null)
  network_group                 = "LAN"
  firewall_zone_id              = try(each.value.firewall_zone_id, null)
  network_isolation_enabled     = try(each.value.network_isolation_enabled, null)
  internet_access_enabled       = try(each.value.internet_access_enabled, null)
  igmp_snooping                 = try(each.value.igmp_snooping, null)
  multicast_dns                 = try(each.value.multicast_dns, null)
  upnp_lan_enabled              = try(each.value.upnp_lan_enabled, null)
  domain_name                   = try(each.value.domain_name, null)
  dhcp_enabled                  = try(each.value.dhcp_enabled, null)
  dhcp_start                    = try(each.value.dhcp_start, null)
  dhcp_stop                     = try(each.value.dhcp_stop, null)
  dhcp_dns                      = try(each.value.dhcp_dns, null)
  dhcp_lease                    = 86400
  dhcp_guarding                 = try(each.value.dhcp_guarding, null)
  dhcp_guarding_trusted_servers = try(each.value.dhcp_guarding_trusted_servers, null)
  dhcp_relay_enabled            = try(each.value.dhcp_relay_enabled, null)
  dhcpd_boot_enabled            = try(each.value.dhcpd_boot_enabled, null)
  dhcpd_boot_filename           = try(each.value.dhcpd_boot_filename, null)
  dhcpd_boot_server             = try(each.value.dhcpd_boot_server, null)
  dhcpd_gateway_enabled         = try(each.value.dhcpd_gateway_enabled, null)
  dhcpd_gateway                 = try(each.value.dhcpd_gateway, null)
  ipv6_interface_type           = try(each.value.ipv6_interface_type, null)
  ipv6_pd_interface             = try(each.value.ipv6_pd_interface, null)
  ipv6_pd_prefixid              = try(each.value.ipv6_pd_prefixid, null)
  ipv6_pd_start                 = try(each.value.ipv6_pd_start, null)
  ipv6_pd_stop                  = try(each.value.ipv6_pd_stop, null)
  ipv6_static_subnet            = try(each.value.ipv6_static_subnet, null)
  ipv6_ra_enable                = try(each.value.ipv6_ra_enable, null)
  ipv6_ra_preferred_lifetime    = try(each.value.ipv6_ra_preferred_lifetime, null)
  ipv6_ra_valid_lifetime        = 0
  ipv6_ra_priority              = try(each.value.ipv6_ra_priority, null)
  dhcp_v6_enabled               = try(each.value.dhcp_v6_enabled, null)
  dhcp_v6_start                 = try(each.value.dhcp_v6_start, null)
  dhcp_v6_stop                  = try(each.value.dhcp_v6_stop, null)
  dhcp_v6_dns                   = try(each.value.dhcp_v6_dns, null)
  dhcp_v6_dns_auto              = try(each.value.dhcp_v6_dns_auto, null)
  dhcp_v6_lease                 = try(each.value.dhcp_v6_lease, null)
}

resource "unifi_firewall_zone" "this" {
  for_each = local.zones

  name = each.value.name
  networks = try(each.value.networks, null) == null ? null : [
    for network in each.value.networks : unifi_network.networks[network].id
  ]

  lifecycle {
    precondition {
      condition = alltrue([
        for network in coalesce(try(each.value.networks, null), []) :
        try(local.networks[network].firewall_zone_id, null) == null
      ])
      error_message = "Networks listed in a zone must not also specify firewall_zone_id in subnets.yaml."
    }
  }
}

resource "unifi_traffic_route" "this" {
  provider = unifi-community
  for_each = local.traffic_routes

  description         = try(each.value.description, null)
  enabled             = try(each.value.enabled, null)
  kill_switch_enabled = try(each.value.kill_switch_enabled, null)
  network_id = try(each.value.network, null) == null ? try(each.value.network_id, null) : lookup(
    local.traffic_route_network_ids, each.value.network, null
  )
  next_hop    = try(each.value.next_hop, null)
  site        = try(each.value.site, null)
  destination = try(each.value.destination, null)
  source = try(each.value.source, null) == null ? null : {
    clients = try(each.value.source.clients, null)
    networks = try(each.value.source.networks, null) == null ? null : [
      for network in each.value.source.networks : { id = unifi_network.networks[network].id }
    ]
  }

  lifecycle {
    precondition {
      condition = alltrue([
        for route in values(local.traffic_route_definitions) :
        try(route.source_networks, null) == null || (
          try(route.source, null) == null && try(route.import_id, null) == null
        )
      ])
      error_message = "Routes with source_networks must not specify source or import_id."
    }

    precondition {
      condition     = try(each.value.network, null) == null || try(each.value.network_id, null) == null
      error_message = "Specify either network or network_id for a traffic route, not both."
    }

    precondition {
      condition     = try(each.value.network, null) == null ? true : contains(keys(local.traffic_route_network_ids), each.value.network)
      error_message = "The traffic route network must be a key in local.traffic_route_network_ids."
    }
  }
}

import {
  for_each = {
    for key, route in local.traffic_routes : key => route
    if var.import_traffic_routes && try(route.import_id, null) != null
  }

  to = unifi_traffic_route.this[each.key]
  id = each.value.import_id
}