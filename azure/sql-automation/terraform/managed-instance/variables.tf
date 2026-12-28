variable "subscription_id" {
  type = string
}

variable "location" {
  type    = string
  default = "ukwest"
  validation {
    condition     = contains(["ukwest", "uksouth"], var.location)
    error_message = "Choose ukwest or uksouth for the SQL MI lab."
  }
}

variable "lab_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{1,12}$", var.lab_id))
    error_message = "Use a numeric Azure DevOps build ID."
  }
}

variable "entra_admin_object_id" {
  type = string
}

variable "entra_admin_login" {
  type = string
}
