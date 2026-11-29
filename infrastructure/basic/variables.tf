variable "region" {
  description = "AWS region for the deployment"
  type        = string
  default     = "ap-southeast-2"
}

variable "project" {
  description = "Short project name used as a resource prefix"
  type        = string
  default     = "taskflow"
}

variable "vpc_cidr" {
  description = "CIDR block for the custom VPC"
  type        = string
  default     = "10.30.0.0/16"
}

variable "instance_type" {
  description = "EC2 instance type for the frontend and backend tiers"
  type        = string
  default     = "t3.micro"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "admin_cidr" {
  description = "Optional CIDR allowed to reach the frontend over SSH (left unused; SSM is used instead)"
  type        = string
  default     = "0.0.0.0/0"
}
