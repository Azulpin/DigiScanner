variable "project_name" {
  description = "Nombre del proyecto"
  type        = string
}

variable "environment" {
  description = "Entorno de despliegue (dev, staging, prod)"
  type        = string
}

variable "cluster_name" {
  description = "Nombre del clúster EKS para etiquetado de subredes"
  type        = string
}

variable "vpc_cidr" {
  description = "Bloque CIDR principal de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "Zonas de disponibilidad para alta disponibilidad"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "CIDRs para subredes públicas (Balanceadores de carga y NAT)"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "CIDRs para subredes privadas (Nodos de trabajo EKS)"
  type        = list(string)
}