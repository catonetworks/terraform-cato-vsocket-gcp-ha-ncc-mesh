mock_provider "cato" {
  override_during = plan
}
mock_provider "time" {}
mock_provider "google" {
  mock_data "google_client_config" {
    defaults = { project = "test-project" }
  }
}

variables {
  site_name        = "test-site"
  site_description = "Mock NCC site"
  site_location = {
    city         = "Moncks Corner"
    country_code = "US"
    state_code   = "US-SC"
    timezone     = "America/New_York"
  }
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
      google_compute_router_interface.secondary[0].redundant_interface == google_compute_router_interface.primary[0].name &&
      google_compute_router_interface.secondary[0].private_ip_address == "10.1.3.11" &&
      length(google_compute_router_peer.secondary) == 0 &&
      length(cato_bgp_peer.secondary) == 0
    )
    error_message = "NCC must plan paired Cloud Router interfaces and keep secondary vSocket peering opt-in."
  }
}

run "ha_bgp_with_secondary_peer" {
  command   = plan
  state_key = "ha-bgp-secondary-peer"

  variables {
    cloud_router_bgp_interface_ip_secondary = "10.1.3.12"
  }

  assert {
    condition = (
      google_compute_router_interface.secondary[0].private_ip_address == "10.1.3.12" &&
      google_compute_router_peer.secondary[0].interface == google_compute_router_interface.secondary[0].name &&
      google_compute_router_peer.secondary[0].peer_ip_address == "10.1.3.5" &&
      cato_bgp_peer.secondary[0].peer_ip == "10.1.3.12"
    )
    error_message = "An explicit secondary interface address must configure the matching secondary sessions on Google and Cato."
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
    load_balancer_ip          = "10.1.3.6"
    ncc_spoke_isolation       = true
    ncc_client_spokes = {
      app = {
        project_id      = "client-project"
        vpc_network_uri = "https://www.googleapis.com/compute/v1/projects/client-project/global/networks/client"
        export_ranges   = ["10.2.0.0/24"]
      }
    }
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

  assert {
    condition = (
      google_network_connectivity_hub.ncc_hub.preset_topology == "STAR" &&
      google_network_connectivity_spoke.ncc_security_spoke.group == "center" &&
      google_network_connectivity_spoke.router_appliance[0].group == "center" &&
      google_network_connectivity_spoke.ncc_client_spoke["app"].group == "edge" &&
      google_network_connectivity_policy_based_route.route_client_to_socket["10.2.0.0/24"].next_hop_ilb_ip == "10.1.3.6" &&
      contains(one(google_compute_router.lan_router[0].bgp).advertised_ip_ranges[*].range, "10.2.0.0/24")
    )
    error_message = "Single-socket NCC must preserve isolated spokes, client routing to the load balancer, and automatic BGP CIDR advertisements."
  }
}
