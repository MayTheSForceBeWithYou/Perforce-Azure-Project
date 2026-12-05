# Private DNS: every VM registers <name>.p4lab.internal automatically, so configs refer to
# vm-p4-01.p4lab.internal instead of an IP address that changes every session.

resource "azurerm_private_dns_zone" "lab" {
  name                = "p4lab.internal"
  resource_group_name = azurerm_resource_group.core.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "lab" {
  name                 = "link-vnet-p4lab-${var.environment}"
  private_dns_zone_id  = azurerm_private_dns_zone.lab.id
  virtual_network_id   = data.azurerm_virtual_network.lab.id
  registration_enabled = true
  tags                 = local.tags
}
