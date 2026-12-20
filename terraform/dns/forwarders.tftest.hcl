mock_provider "technitium" {}
mock_provider "technitium-forwarder" {}

variables {
  technitium_server_url = "https://dns.example.com"
  technitium_api_token  = "test-token"
}

run "forwarder_zone" {
  command = plan

  assert {
    condition     = technitium_dns_zone.forwarders["whatsmyip.com"].type == "Forwarder"
    error_message = "The forwarder must use a managed Forwarder zone."
  }

  assert {
    condition = (
      technitium_dns_record_fwd.forwarders["whatsmyip.com"].forwarder == "192.168.1.1" &&
      technitium_dns_record_fwd.forwarders["whatsmyip.com"].protocol == "Udp"
    )
    error_message = "The FWD record must use the configured upstream and protocol."
  }

  assert {
    condition = (
      contains(keys(technitium_zone.zones), "lab.lemisieur.com") &&
      !contains(keys(technitium_zone.zones), "whatsmyip.com")
    )
    error_message = "Existing zones must remain on the original provider."
  }
}
