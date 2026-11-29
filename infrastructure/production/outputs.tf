output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_ids" {
  value = [aws_subnet.public_a.id, aws_subnet.public_c.id]
}

output "frontend_subnet_ids" {
  value = [aws_subnet.frontend_a.id, aws_subnet.frontend_c.id]
}

output "backend_subnet_ids" {
  value = [aws_subnet.backend_a.id, aws_subnet.backend_c.id]
}

output "db_subnet_ids" {
  value = [aws_subnet.db_a.id, aws_subnet.db_c.id]
}

output "alb_dns_name" {
  value = aws_lb.main.dns_name
}

output "application_url" {
  value = "http://${aws_lb.main.dns_name}"
}

output "frontend_target_group_arn" {
  value = aws_lb_target_group.frontend.arn
}

output "backend_target_group_arn" {
  value = aws_lb_target_group.backend.arn
}

output "frontend_instance_ids" {
  value = aws_instance.frontend[*].id
}

output "backend_instance_ids" {
  value = aws_instance.backend[*].id
}

output "db_endpoint" {
  value = aws_db_instance.main.endpoint
}

output "nat_gateway_ids" {
  value = [aws_nat_gateway.a.id, aws_nat_gateway.c.id]
}
