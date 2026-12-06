resource "aws_security_group" "db" {
    vpc_id = var.aws_vpc_id
    name = "db-sg"
    tags = {
        Name = "db-sg"
    }
}

resource "aws_vpc_security_group_ingress_rule" "db-sg-ingress-rule" {
    security_group_id = aws_security_group.db.id
    for_each = toset([
    "10.0.3.0/24",
    "10.0.4.0/24",
  ])
  cidr_ipv4 = each.value
  from_port = "5432"
  to_port = "5432"
  ip_protocol = "tcp"
}