variable "cluster_name" {
  description = "Nombre del clúster EKS"
  type        = string
}

variable "kubernetes_version" {
  description = "Versión de Kubernetes"
  type        = string
  default     = "1.31"
}

variable "private_subnet_ids" {
  description = "Subredes privadas para los nodos de trabajo"
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "Subredes públicas para endpoints y balanceadores"
  type        = list(string)
}

variable "node_instance_types" {
  description = "Tipos de instancia EC2 para los nodos"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "desired_nodes" {
  description = "Número deseado de nodos"
  type        = number
  default     = 2
}

variable "min_nodes" {
  description = "Número mínimo de nodos"
  type        = number
  default     = 1
}

variable "max_nodes" {
  description = "Número máximo de nodos"
  type        = number
  default     = 4
}

variable "environment" {
  description = "Entorno de despliegue"
  type        = string
}