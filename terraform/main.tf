terraform {
  required_version = ">= 1.7"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 3.100" }
    azuread = { source = "hashicorp/azuread", version = "~> 2.47" }
  }
}

provider "azurerm" {
  features {}
}

provider "azuread" {}

variable "location" {
  default = "swedencentral"
}

# Groups synchronized from the on-premises Active Directory (they must exist in Entra ID)
data "azuread_group" "reader" {
  display_name = "GG-Azure-Reader"
}

data "azuread_group" "contributor" {
  display_name = "GG-Azure-Contributor"
}

# A resource group costs nothing; it is only the scope where the roles apply
resource "azurerm_resource_group" "lab" {
  name     = "rg-lab-identity"
  location = var.location
}

resource "azurerm_role_assignment" "reader" {
  scope                = azurerm_resource_group.lab.id
  role_definition_name = "Reader"
  principal_id         = data.azuread_group.reader.object_id
  principal_type       = "Group"
}

resource "azurerm_role_assignment" "contributor" {
  scope                = azurerm_resource_group.lab.id
  role_definition_name = "Contributor"
  principal_id         = data.azuread_group.contributor.object_id
  principal_type       = "Group"
}

output "role_assignments" {
  value = {
    reader      = data.azuread_group.reader.display_name
    contributor = data.azuread_group.contributor.display_name
    scope       = azurerm_resource_group.lab.id
  }
}
