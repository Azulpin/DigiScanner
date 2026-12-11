output "cluster_name" {
  description = "Nombre del clúster EKS"
  value       = aws_eks_cluster.this.name
}

output "cluster_endpoint" {
  description = "URL del servidor API de Kubernetes"
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_certificate_authority_data" {
  description = "Certificado CA codificado en Base64 del clúster"
  value       = aws_eks_cluster.this.certificate_authority[0].data
}