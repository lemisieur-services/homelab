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
      version = "0.70.2"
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
  firewall_definitions      = yamldecode(file("${path.module}/network/firewall.yaml"))
  firewall_policy_defaults = {
    action                  = "ALLOW"
    enabled                 = true
    create_allow_respond    = true
    connection_state_type   = "ALL"
    ip_version              = "BOTH"
    logging                 = false
    match_opposite_protocol = false
    protocol                = "all"
  }
  firewall_endpoint_defaults = {
    matching_target         = "ANY"
    port_matching_type      = "ANY"
    match_opposite_ips      = false
    match_opposite_networks = false
    match_opposite_ports    = false
  }
  firewall_source_defaults = merge(local.firewall_endpoint_defaults, {
    match_mac = false
  })
  firewall_policies = {
    for key, policy in local.firewall_definitions.firewall_policies : key => merge(
      local.firewall_policy_defaults,
      { name = key },
      policy,
      {
        source      = merge(local.firewall_source_defaults, policy.source)
        destination = merge(local.firewall_endpoint_defaults, policy.destination)
        schedule = try(policy.schedule, null) == null ? { mode = "ALWAYS" } : merge(
          { mode = "ALWAYS" },
          policy.schedule,
        )
      },
    )
  }
  firewall_groups = local.firewall_definitions.firewall_groups
  firewall_zone_names = merge(
    { for key, zone in local.zones : key => zone.name },
    {
      external = "External"
      vpn      = "Vpn"
    }
  )
  firewall_policy_zone_keys = toset(flatten([
    for policy in values(local.firewall_policies) : [
      policy.source.zone,
      policy.destination.zone,
    ]
  ]))
  firewall_ipsec_policies = {
    for key, policy in local.firewall_policies : key => policy
    if try(policy.match_ip_sec_type, null) != null
  }
  firewall_community_policies = {
    for key, policy in local.firewall_policies : key => policy
    if try(policy.match_ip_sec_type, null) == null
  }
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

data "unifi_firewall_zone" "firewall" {
  provider = unifi-community
  for_each = local.firewall_policy_zone_keys

  name = local.firewall_zone_names[each.key]
}

resource "unifi_firewall_group" "this" {
  for_each = local.firewall_groups

  name    = try(each.value.name, each.key)
  type    = each.value.type
  members = each.value.members
}

resource "unifi_firewall_zone_policy" "ipsec" {
  for_each = local.firewall_ipsec_policies

  name                      = each.value.name
  action                    = each.value.action
  enabled                   = each.value.enabled
  auto_allow_return_traffic = each.value.create_allow_respond
  connection_state_type     = each.value.connection_state_type
  connection_states = length(try(each.value.connection_states, [])) == 0 ? null : (
    each.value.connection_states
  )
  description             = try(each.value.description, null)
  ip_version              = each.value.ip_version
  logging                 = each.value.logging
  match_ip_sec_type       = each.value.match_ip_sec_type
  match_opposite_protocol = each.value.match_opposite_protocol
  protocol                = each.value.protocol
  source = {
    zone_id                 = data.unifi_firewall_zone.firewall[each.value.source.zone].id
    client_macs             = try(each.value.source.client_macs, null)
    ip_group_id             = try(each.value.source.ip_group, null) == null ? null : unifi_firewall_group.this[each.value.source.ip_group].id
    ips                     = try(each.value.source.ips, null)
    mac                     = try(each.value.source.mac, null)
    macs                    = try(each.value.source.macs, null)
    match_opposite_ips      = each.value.source.match_opposite_ips
    match_opposite_networks = each.value.source.match_opposite_networks
    match_opposite_ports    = each.value.source.match_opposite_ports
    network_ids             = try(each.value.source.network_ids, null)
    port                    = try(tonumber(each.value.source.port), null)
    port_group_id           = try(each.value.source.port_group, null) == null ? null : unifi_firewall_group.this[each.value.source.port_group].id
  }
  destination = {
    zone_id                 = data.unifi_firewall_zone.firewall[each.value.destination.zone].id
    app_category_ids        = try(each.value.destination.app_category_ids, null)
    app_ids                 = try(each.value.destination.app_ids, null)
    ip_group_id             = try(each.value.destination.ip_group, null) == null ? null : unifi_firewall_group.this[each.value.destination.ip_group].id
    ips                     = try(each.value.destination.ips, null)
    match_opposite_ips      = each.value.destination.match_opposite_ips
    match_opposite_networks = each.value.destination.match_opposite_networks
    match_opposite_ports    = each.value.destination.match_opposite_ports
    network_ids             = try(each.value.destination.network_ids, null)
    port                    = try(tonumber(each.value.destination.port), null)
    port_group_id           = try(each.value.destination.port_group, null) == null ? null : unifi_firewall_group.this[each.value.destination.port_group].id
    regions                 = try(each.value.destination.regions, null)
    web_domains             = try(each.value.destination.web_domains, null)
  }
  schedule = {
    mode           = each.value.schedule.mode
    date           = try(each.value.schedule.date, null)
    date_start     = try(each.value.schedule.date_start, null)
    date_end       = try(each.value.schedule.date_end, null)
    repeat_on_days = length(try(each.value.schedule.repeat_on_days, [])) == 0 ? null : each.value.schedule.repeat_on_days
    time_all_day   = try(each.value.schedule.time_all_day, null)
    time_from      = try(each.value.schedule.time_range_start, null)
    time_to        = try(each.value.schedule.time_range_end, null)
  }

  lifecycle {
    # The API reports empty lists; the provider rejects explicitly configured empty lists.
    ignore_changes = [
      connection_states,
      schedule.repeat_on_days,
    ]
  }
}

resource "unifi_firewall_policy" "community" {
  provider = unifi-community
  for_each = local.firewall_community_policies

  name                    = each.value.name
  action                  = each.value.action
  enabled                 = each.value.enabled
  create_allow_respond    = each.value.create_allow_respond
  connection_state_type   = each.value.connection_state_type
  connection_states       = length(try(each.value.connection_states, [])) == 0 ? null : each.value.connection_states
  description             = try(each.value.description, null)
  ip_version              = each.value.ip_version
  logging                 = each.value.logging
  match_opposite_protocol = each.value.match_opposite_protocol
  protocol                = each.value.protocol
  source = {
    zone_id                 = data.unifi_firewall_zone.firewall[each.value.source.zone].id
    matching_target         = each.value.source.matching_target
    client_macs             = try(each.value.source.client_macs, null)
    ip_group_id             = try(each.value.source.ip_group, null) == null ? null : unifi_firewall_group.this[each.value.source.ip_group].id
    ips                     = try(each.value.source.ips, null)
    mac                     = try(each.value.source.mac, null)
    macs                    = try(each.value.source.macs, null)
    match_mac               = each.value.source.match_mac
    network_ids             = try(each.value.source.network_ids, null)
    port                    = try(each.value.source.port, null)
    port_group_id           = try(each.value.source.port_group, null) == null ? null : unifi_firewall_group.this[each.value.source.port_group].id
    port_matching_type      = each.value.source.port_matching_type
    match_opposite_ips      = each.value.source.match_opposite_ips
    match_opposite_networks = each.value.source.match_opposite_networks
    match_opposite_ports    = each.value.source.match_opposite_ports
  }
  destination = {
    zone_id                 = data.unifi_firewall_zone.firewall[each.value.destination.zone].id
    matching_target         = each.value.destination.matching_target
    app_category_ids        = try(each.value.destination.app_category_ids, null)
    app_ids                 = try(each.value.destination.app_ids, null)
    ip_group_id             = try(each.value.destination.ip_group, null) == null ? null : unifi_firewall_group.this[each.value.destination.ip_group].id
    ips                     = try(each.value.destination.ips, null)
    network_ids             = try(each.value.destination.network_ids, null)
    port                    = try(each.value.destination.port, null)
    port_group_id           = try(each.value.destination.port_group, null) == null ? null : unifi_firewall_group.this[each.value.destination.port_group].id
    port_matching_type      = each.value.destination.port_matching_type
    match_opposite_ips      = each.value.destination.match_opposite_ips
    match_opposite_networks = each.value.destination.match_opposite_networks
    match_opposite_ports    = each.value.destination.match_opposite_ports
    regions                 = try(each.value.destination.regions, null)
    web_domains             = try(each.value.destination.web_domains, null)
  }
  schedule = {
    mode           = each.value.schedule.mode
    date           = try(each.value.schedule.date, null)
    date_start     = try(each.value.schedule.date_start, null)
    date_end       = try(each.value.schedule.date_end, null)
    repeat_on_days = length(try(each.value.schedule.repeat_on_days, [])) == 0 ? null : each.value.schedule.repeat_on_days
    time = (
      try(each.value.schedule.time_all_day, null) == null &&
      try(each.value.schedule.time_range_start, null) == null &&
      try(each.value.schedule.time_range_end, null) == null
      ) ? null : {
      all_day = try(each.value.schedule.time_all_day, null)
      range = (
        try(each.value.schedule.time_range_start, null) == null &&
        try(each.value.schedule.time_range_end, null) == null
        ) ? null : {
        start = try(each.value.schedule.time_range_start, null)
        end   = try(each.value.schedule.time_range_end, null)
      }
    }
  }
}

import {
  for_each = {
    for key, group in local.firewall_groups : key => group
    if try(group.import_id, null) != null
  }

  to = unifi_firewall_group.this[each.key]
  id = "default:${each.value.import_id}"
}

import {
  for_each = {
    for key, policy in local.firewall_ipsec_policies : key => policy
    if try(policy.import_id, null) != null
  }

  to = unifi_firewall_zone_policy.ipsec[each.key]
  id = "default:${each.value.import_id}"
}

import {
  for_each = {
    for key, policy in local.firewall_community_policies : key => policy
    if try(policy.import_id, null) != null
  }

  to = unifi_firewall_policy.community[each.key]
  id = each.value.import_id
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