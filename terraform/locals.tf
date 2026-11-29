locals {
  name = lower(terraform.workspace)
  type = substr(local.name, 0, 2) == "vm" ? "vm" : "device"
  host = local.type == "vm" ? data.netbox_virtual_machines.lookup[0].vms[0] : data.netbox_devices.lookup[0].devices[0]
  context        = jsondecode(local.host.local_context_data)
  bws_project_id = "15e59f8f-30ab-4415-bf66-b31c007af2e6"
  schematic_id   = "613e1592b2da41ae5e265e8789429f22e121aab91cb4deb6bc3c0b6262961245"

  cluster = {
    host                   = data.talos_machine_configuration.this.cluster_endpoint
    client_certificate     = base64decode(talos_cluster_kubeconfig.this.kubernetes_client_configuration.client_certificate)
    client_key             = base64decode(talos_cluster_kubeconfig.this.kubernetes_client_configuration.client_key)
    cluster_ca_certificate = base64decode(talos_cluster_kubeconfig.this.kubernetes_client_configuration.ca_certificate)
  }
}