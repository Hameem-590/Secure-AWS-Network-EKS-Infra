output "vpc_id" {
  value = aws_vpc.this.id
}

output "vpc_cidr" {
  value = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "private_subnet_cidrs" {
  value = aws_subnet.private[*].cidr_block
}

output "database_subnet_ids" {
  value = aws_subnet.database[*].id
}

output "database_subnet_cidrs" {
  value = aws_subnet.database[*].cidr_block
}

output "private_route_table_ids" {
  value = aws_route_table.private[*].id
}

output "database_route_table_ids" {
  value = aws_route_table.database[*].id
}

output "public_route_table_ids" {
  value = aws_route_table.public[*].id
}

output "nat_public_ips" {
  value = aws_eip.nat[*].public_ip
}
