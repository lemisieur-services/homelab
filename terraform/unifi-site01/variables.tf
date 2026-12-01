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