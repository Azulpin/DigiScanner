variable "aws_region" {
  description = "Región de AWS"
  type        = string
  default     = "eu-west-1"
}

variable "project_name" {
  description = "Nombre del proyecto"
  type        = string
  default     = "digiscanner"
}

variable "environment" {
  description = "Nombre del entorno"
  type        = string
  default     = "prod"
}

variable "cluster_name" {
  description = "Nombre del clúster EKS"
  type        = string
  default     = "techwave-digiscanner-eks"
}