output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_id" {
  value = aws_subnet.public_a.id
}

output "private_app_subnet_id" {
  value = aws_subnet.app_a.id
}

output "db_subnet_ids" {
  value = [aws_subnet.db_a.id, aws_subnet.db_c.id]
}

output "frontend_public_ip" {
  value = aws_instance.frontend.public_ip
}

output "frontend_url" {
  value = "http://${aws_instance.frontend.public_ip}"
}

output "backend_private_ip" {
  value = aws_instance.backend.private_ip
}

output "db_endpoint" {
  value = aws_db_instance.main.endpoint
}

output "frontend_instance_id" {
  value = aws_instance.frontend.id
}

output "backend_instance_id" {
  value = aws_instance.backend.id
}

output "nat_gateway_id" {
  value = aws_nat_gateway.main.id
}
