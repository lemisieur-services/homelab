variable "api_url" {
  description = "The API URL for the Unifi controller"
  type        = string
  sensitive   = true
}

variable "api_key" {
  description = "The API key for the Unifi controller"
  type        = string
  sensitive   = true
}

variable "import_traffic_routes" {
  description = "Whether to adopt traffic routes with an import_id."
  type        = bool
  default     = true
}