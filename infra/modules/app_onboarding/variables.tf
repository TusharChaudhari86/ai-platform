variable "manifest_dir" {
  description = "Folder with one YAML manifest per application (absolute path, or relative to where Terraform runs)."
  type        = string
}

variable "platform_api_identifier_uri" {
  description = "Identifier URI of the platform API the apps are granted roles on."
  type        = string
}

variable "owner_object_ids" {
  description = "Object IDs that own registrations the platform creates for test fixtures."
  type        = list(string)
  default     = []
}
