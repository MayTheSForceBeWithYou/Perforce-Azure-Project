# Network foundation. It lives in the persist stack for two reasons:
#
#  1. The storage firewall needs a virtual network rule for the lab subnets. Storage IP rules
#     "have no effect on requests originating from the same Azure region as the storage
#     account" (azurerm docs), so a same-region VM can only be let in by a service endpoint
#     plus a VNet rule. The rule lives on the storage account, so the subnets it names must
#     exist whenever that account is updated, including between sessions.
#  2. Everything here is free: VNets, subnets, service endpoints, NSGs and ASGs cost nothing.
#     The things that bill (public IPs, NICs on running VMs) are in the core stack.
#
# Session teardown destroys core and leaves this skeleton in place. Full teardown removes it.

locals {
  address_space = "10.40.0.0/16"
  subnets = {
    p4    = { name = "snet-p4", prefix = "10.40.1.0/24" }
    build = { name = "snet-build", prefix = "10.40.2.0/24" }
  }
  service_endpoints = ["Microsoft.Storage", "Microsoft.KeyVault"]
}

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-p4lab-${var.environment}"
  resource_group_name = azurerm_resource_group.persist.name
  location            = azurerm_resource_group.persist.location
  address_space       = [local.address_space]
  tags                = local.tags
}

resource "azurerm_subnet" "this" {
  for_each             = local.subnets
  name                 = each.value.name
  resource_group_name  = azurerm_resource_group.persist.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = [each.value.prefix]

  # Private subnet: no implicit internet egress. Each VM gets a Standard public IP in the
  # core stack as its explicit outbound path (see reference/verified-facts.md).
  default_outbound_access_enabled = false

  # Service endpoints route traffic to Storage and Key Vault over the Azure backbone with the
  # subnet's identity attached, which is what lets those services' firewalls match a VNet rule.
  dynamic "service_endpoint" {
    for_each = toset(local.service_endpoints)
    content {
      service = service_endpoint.value
    }
  }
}

# ---- Application security groups: name roles, not IP addresses ---------------------------------

resource "azurerm_application_security_group" "this" {
  for_each            = toset(["p4", "jenkins", "agents"])
  name                = "asg-p4lab-${each.key}"
  resource_group_name = azurerm_resource_group.persist.name
  location            = azurerm_resource_group.persist.location
  tags                = local.tags
}

# ---- Network security groups ---------------------------------------------------------------------
# Default NSG rules allow all traffic inside the VNet (AllowVnetInBound, priority 65000).
# Each NSG below adds an explicit deny at 4000, so only the role-to-role flows listed above it
# are allowed. That makes the effective rules readable: try `az network nic list-effective-nsg`.

locals {
  asg = { for k, v in azurerm_application_security_group.this : k => v.id }

  nsg_rules = {
    p4 = [
      # SECURITY: public exposure, limited to your workstation's address.
      { name = "allow-ssh-from-workstation", priority = 100, port = "22", src_ip = var.workstation_ip, src_asgs = [], dst = "p4" },
      { name = "allow-p4-from-workstation", priority = 110, port = "1666", src_ip = var.workstation_ip, src_asgs = [], dst = "p4" },
      { name = "allow-p4-from-build", priority = 200, port = "1666", src_ip = null, src_asgs = ["jenkins", "agents"], dst = "p4" },
    ]
    build = [
      # SECURITY: public exposure, limited to your workstation's address. Jenkins' web UI
      # (8080) is never opened to the internet: you reach it through an SSH tunnel.
      { name = "allow-ssh-from-workstation", priority = 100, port = "22", src_ip = var.workstation_ip, src_asgs = [], dst = "jenkins" },
      { name = "allow-trigger-from-p4", priority = 200, port = "8080", src_ip = null, src_asgs = ["p4"], dst = "jenkins" },
      { name = "allow-agents-to-jenkins", priority = 210, port = "8080", src_ip = null, src_asgs = ["agents"], dst = "jenkins" },
      { name = "allow-ssh-jenkins-to-agents", priority = 220, port = "22", src_ip = null, src_asgs = ["jenkins"], dst = "agents" },
    ]
  }
}

resource "azurerm_network_security_group" "this" {
  for_each            = local.subnets
  name                = "nsg-p4lab-${each.key}"
  resource_group_name = azurerm_resource_group.persist.name
  location            = azurerm_resource_group.persist.location
  tags                = local.tags

  dynamic "security_rule" {
    for_each = local.nsg_rules[each.key]
    content {
      name                                       = security_rule.value.name
      priority                                   = security_rule.value.priority
      direction                                  = "Inbound"
      access                                     = "Allow"
      protocol                                   = "Tcp"
      source_port_range                          = "*"
      destination_port_range                     = security_rule.value.port
      source_address_prefix                      = security_rule.value.src_ip
      source_application_security_group_ids      = [for a in security_rule.value.src_asgs : local.asg[a]]
      destination_application_security_group_ids = [local.asg[security_rule.value.dst]]
    }
  }

  security_rule {
    name                       = "deny-other-vnet-inbound"
    priority                   = 4000
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "VirtualNetwork"
    destination_address_prefix = "VirtualNetwork"
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  for_each                  = local.subnets
  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.this[each.key].id
}
