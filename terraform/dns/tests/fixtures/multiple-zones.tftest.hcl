mock_provider "technitium" {}
mock_provider "technitium-forwarder" {}

variables {
  technitium_server_url = "https://dns.example.com"
  technitium_api_token  = "test-token"
}

run "multiple_zones_in_one_file" {
  command = plan

  assert {
    condition = (
      toset(keys(technitium_dns_zone.forwarders)) == toset([
        "one.example.com", "two.example.com", "single.example.com"
      ]) &&
      toset(keys(technitium_dns_record_fwd.forwarders)) == toset([
        "one.example.com", "two.example.com", "single.example.com"
      ])
    )
    error_message = "Both multi-zone and single-zone files must create the expected managed forwarders."
  }

  assert {
    condition = (
      technitium_dns_record_fwd.forwarders["one.example.com"].forwarder == "192.0.2.1" &&
      technitium_dns_record_fwd.forwarders["one.example.com"].protocol == "Udp" &&
      technitium_dns_record_fwd.forwarders["two.example.com"].forwarder == "192.0.2.2" &&
      technitium_dns_record_fwd.forwarders["two.example.com"].protocol == "Tcp" &&
      technitium_dns_record_fwd.forwarders["single.example.com"].forwarder == "192.0.2.5"
    )
    error_message = "Each forwarder must use its own upstream and protocol."
  }

  assert {
    condition = (
      technitium_zone.zones["primary.example.com"].type == "Primary" &&
      technitium_record.records["primary.example.com/web"].value == "192.0.2.4"
    )
    error_message = "Other zone types and records in a list must retain their normal resource keys."
  }
}
