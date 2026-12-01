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
  }
}

provider "unifi" {

  api_url = var.api_url
  api_key = var.api_key
}

locals {
  networks = yamldecode(file("${path.module}/network/subnets.yaml")).networks
  zones    = yamldecode(file("${path.module}/network/zones.yaml")).zones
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