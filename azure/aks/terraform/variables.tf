variable "name_prefix" {
  description = "Unique lab prefix, separate from VM, SQL and other CI environments."
  type        = string
  default     = "portfolio-aks-ado"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,29}$", var.name_prefix))
    error_message = "Use 3-30 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "location" {
  description = "Azure region; confirm available AKS versions, VM sizes and quota before deployment."
  type        = string
  default     = "uksouth"
}

variable "node_vm_size" {
  description = "System node VM size; validate regional availability and AKS requirements."
  type        = string
  default     = "Standard_D2s_v5"
}

variable "node_count" {
  description = "Number of system nodes for the short-lived development lab."
  type        = number
  default     = 1

  validation {
    condition     = var.node_count >= 1 && var.node_count <= 3 && floor(var.node_count) == var.node_count
    error_message = "Choose an integer from 1 to 3."
  }
}

variable "admin_group_object_ids" {
  description = "Existing Microsoft Entra group object IDs authorised to administer the lab cluster."
  type        = list(string)
}
