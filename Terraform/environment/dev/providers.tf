terraform {
  backend "s3" {
    bucket         = "backend-bucket-tf-1234"
    dynamodb_table = "state-lock"
    key            = "global/mystatefile/terraform.tfstate"
    region         = "eu-north-1"
  }
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.65.0"
    }
    tls = {
      source = "hashicorp/tls"
    }
  }
}


provider "aws" {
  region = "eu-north-1"
}

provider "tls" {
  
}

