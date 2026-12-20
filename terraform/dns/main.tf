terraform {
  required_version = ">= 1.13.0"

  backend "s3" {
    bucket                      = "terraform-states"
    key                         = "dns/dns-01.tfstate"
    use_lockfile                = true
    use_path_style              = true
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
  }

  required_providers {
    technitium = {
      source  = "registry.terraform.io/bartei/technitium"
      version = "1.0.1"
    }
    technitium-forwarder = {
      source  = "registry.terraform.io/taner314/technitium"
      version = "0.1.0"
    }
  }
}

provider "technitium" {
  server_url = var.technitium_server_url
  api_token  = var.technitium_api_token
}

provider "technitium-forwarder" {
  host  = var.technitium_server_url
  token = var.technitium_api_token
}

locals {
  zone_files = fileset("${path.module}/zones", "*.yaml")
  zone_configs = {
    for file in local.zone_files :
    file => yamldecode(file("${path.module}/zones/${file}"))
  }
  zone_entries = flatten([
    for config in values(local.zone_configs) : try(concat(config, []), [config])
  ])

  zones = {
    for config in local.zone_entries : config.zone => config
    if try(config.manage_zone, true)
  }

  record_entries = flatten([
    for config in local.zone_entries : [
      for id, record in try(config.records, {}) : {
        key   = "${config.zone}/${id}"
        value = merge(record, { zone = config.zone })
      }
    ]
  ])
  records = {
    for record in local.record_entries : record.key => record.value
  }
}

resource "technitium_zone" "zones" {
  for_each = { for name, config in local.zones : name => config if config.type != "Forwarder" }

  name = each.value.zone
  type = each.value.type

  dynamic "dnssec" {
    for_each = each.value.type == "Primary" || try(each.value.dnssec, null) != null ? [1] : []

    content {
      enabled   = try(each.value.dnssec.enabled, true)
      algorithm = try(each.value.dnssec.algorithm, "ECDSA")
      curve     = try(each.value.dnssec.curve, "P256")
      nx_proof  = try(each.value.dnssec.nx_proof, "NSEC")
    }
  }
}

resource "technitium_dns_zone" "forwarders" {
  provider = technitium-forwarder
  for_each = { for name, config in local.zones : name => config if config.type == "Forwarder" }

  name = each.value.zone
  type = "Forwarder"
}

resource "technitium_dns_record_fwd" "forwarders" {
  provider = technitium-forwarder
  for_each = technitium_dns_zone.forwarders

  zone      = each.value.name
  name      = "@"
  forwarder = local.zones[each.key].forwarder
  protocol  = try(local.zones[each.key].protocol, "Udp")
}

resource "technitium_record" "records" {
  for_each = local.records

  zone      = each.value.zone
  name      = each.value.name
  type      = each.value.type
  value     = each.value.value
  ttl       = try(each.value.ttl, null)
  priority  = try(each.value.priority, null)
  weight    = try(each.value.weight, null)
  port      = try(each.value.port, null)
  caa_flags = try(each.value.caa_flags, null)
  caa_tag   = try(each.value.caa_tag, null)
  overwrite = false

  depends_on = [technitium_zone.zones, technitium_dns_zone.forwarders]
}