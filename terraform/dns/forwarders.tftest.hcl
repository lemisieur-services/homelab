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
      technitium_dns_record_fwd.forwarders["whatsmyip.com"].forwarder == "192.168.7.1" &&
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

  assert {
    condition = alltrue([
      for domain in [
        "easip-client-vl.xcal.tv",
        "api.player.xcal.tv",
        "api2.prod.player.xcal.tv",
        "analytics.xcal.tv",
        "easws-vl.gslb2.comcast.com",
        "collector.pabs.comcast.com",
        "xtvapi.cloudtv.comcast.net",
        "xfinityapi-production.r53.aae.comcast.net",
        "xfinityapi-tango-production-active.r53.aae.comcast.net",
        "xfinityapi-tango-production-aws-us-east-2-active.r53.aae.comcast.net",
        "xfinityapi-tango-production-aws-us-east-2-green.r53.aae.comcast.net",
        "mds.vl.comcast.net",
        "merlin-playtimeservice-prod.codebig2.net",
        "cdn.quebecorhub.com",
        "edge.myriad-gn-xcr.xcr.comcast.net",
        "prod.bestie.comcast.com",
        "bestie.p.use1.janus.comcast.com",
        "p.us-east-1.janus.comcast.com",
        "pa.us-east-1.janus.comcast.com",
        "tr.vl-tve-linear-red-hd.cdnsrv.videotron.ca",
        "tr.vl-cdvr-hahd.cdnsrv.videotron.ca",
        "vl-mq-cdnec001.vl-tve-linear-mdhd-mdhd-hd.cdnsrv.videotron.ca",
      ] :
      technitium_dns_zone.forwarders[domain].type == "Forwarder" &&
      technitium_dns_record_fwd.forwarders[domain].forwarder == "192.168.7.1" &&
      technitium_dns_record_fwd.forwarders[domain].protocol == "Udp"
    ])
    error_message = "Videotron-related FQDNs must use managed UDP forwarder zones."
  }

  assert {
    condition = alltrue(flatten([
      for stream in ["mdhd-mdhd", "hahd-hahd"] : [
        for number in range(1, 51) :
        technitium_dns_zone.forwarders[format("vl-qn-cdnec%03d.vl-tve-linear-%s-hd.cdnsrv.videotron.ca", number, stream)].type == "Forwarder" &&
        technitium_dns_record_fwd.forwarders[format("vl-qn-cdnec%03d.vl-tve-linear-%s-hd.cdnsrv.videotron.ca", number, stream)].forwarder == "192.168.7.1" &&
        technitium_dns_record_fwd.forwarders[format("vl-qn-cdnec%03d.vl-tve-linear-%s-hd.cdnsrv.videotron.ca", number, stream)].protocol == "Udp"
      ]
    ]))
    error_message = "Videotron CDN hosts 001 through 050 must use managed UDP forwarder zones."
  }
}
