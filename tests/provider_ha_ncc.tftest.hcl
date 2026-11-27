mock_provider "cato" {}
mock_provider "time" {}
mock_provider "google" {
  mock_data "google_client_config" {
    defaults = { project = "test-project" }
  }
}

variables {
  site_name                             = "test-site"
  site_description                      = "Mock NCC site"
  region                                = "us-east1"
  primary_zone                          = "us-east1-a"
  secondary_zone                        = "us-east1-b"
  subnet_mgmt_cidr                      = "10.1.1.0/24"
  subnet_wan_cidr                       = "10.1.2.0/24"
  subnet_lan_cidr                       = "10.1.3.0/24"
  mgmt_network_ip_primary               = "10.1.1.4"
  wan_network_ip_primary                = "10.1.2.4"
  lan_network_ip_primary                = "10.1.3.4"
  mgmt_network_ip_secondary             = "10.1.1.5"
  wan_network_ip_secondary              = "10.1.2.5"
  lan_network_ip_secondary              = "10.1.3.5"
  enable_cloud_router                   = true
  enable_bgp                            = true
  cloud_router_bgp_interface_ip_primary = "10.1.3.10"
}

run "ha_bgp_with_default_secondary_address" {
  command   = plan
  state_key = "ha-bgp"

  assert {
    condition = (
      length(google_compute_router_peer.secondary) == 1 &&
      google_compute_router_interface.secondary[0].redundant_interface == google_compute_router_interface.primary[0].name &&
      google_compute_router_interface.secondary[0].private_ip_address == "10.1.3.11" &&
      cato_bgp_peer.secondary[0].peer_ip == "10.1.3.11"
    )
    error_message = "NCC must plan paired Cloud Router interfaces and the matching secondary Cato peer."
  }
}

run "single_socket_ncc" {
  command   = plan
  state_key = "single-socket"

  variables {
    ha                        = false
    mgmt_network_ip_secondary = null
    wan_network_ip_secondary  = null
    lan_network_ip_secondary  = null
  }

  assert {
    condition = (
      length(google_compute_router_interface.secondary) == 1 &&
      length(google_compute_router_peer.primary) == 1 &&
      length(google_compute_router_peer.secondary) == 0 &&
      length(cato_bgp_peer.secondary) == 0
    )
    error_message = "Single-socket NCC must retain the redundant interface and omit secondary vSocket peers."
  }
}

run "upgrade_existing_ha" {
  command   = plan
  state_key = "existing-ha"

  variables {
    assign_secondary_on_create = false
  }

  assert {
    condition     = length(cato_bgp_peer.secondary) == 1
    error_message = "An existing HA site can keep its Cloud Router mode and manage the NCC peers."
  }
}
