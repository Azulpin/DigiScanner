terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "techwave-digiscanner-tfstate"
    key            = "prod/eks/terraform.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "techwave-digiscanner-tflock"
    encrypt        = true
  }
}

provider "aws" {
  region = var.aws_region
}