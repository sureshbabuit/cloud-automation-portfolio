variable "subscription_id" {
  type = string
}

variable "lab_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{1,12}$", var.lab_id))
    error_message = "Use the numeric Azure DevOps build ID."
  }
}

variable "entra_admin_object_id" {
  type = string
}

variable "entra_admin_login" {
  type = string
}
