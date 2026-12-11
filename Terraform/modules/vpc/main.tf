resource "aws_vpc" "main" {
  cidr_block       = "10.0.0.0/16"
  instance_tenancy = "default"

  tags = {
    Name = "main"
  }
}

resource "aws_subnet" "public_1"{
    vpc_id = aws_vpc.main.id
    cidr_block = "10.0.1.0/24"
    availability_zone = "eu-north-1a"
    tags = {
        Name = "main-public-subnet-1"
        "kubernetes.io/role/elb"                  = "1"
        "kubernetes.io/cluster/devops-eks-cluster" = "shared"
    }
}

resource "aws_subnet" "public_2" {
    vpc_id = aws_vpc.main.id
    cidr_block = "10.0.2.0/24"
    availability_zone = "eu-north-1b"
    tags = {
        Name = "main-public-subnet-2"
        "kubernetes.io/role/elb"                  = "1"
        "kubernetes.io/cluster/devops-eks-cluster" = "shared"
    }
}

resource "aws_subnet" "private_1" {
    vpc_id = aws_vpc.main.id
    cidr_block = "10.0.3.0/24"
    availability_zone = "eu-north-1a"
    tags = {
        Name = "main-private-subnet-1"
        "kubernetes.io/role/internal-elb"          = "1"
        "kubernetes.io/cluster/devops-eks-cluster" = "shared"
    }
}

resource "aws_subnet" "private_2" {
    vpc_id = aws_vpc.main.id
    cidr_block = "10.0.4.0/24"
    availability_zone = "eu-north-1b"
    tags = {
        Name = "main-private-subnet-2"
        "kubernetes.io/role/internal-elb"          = "1"
        "kubernetes.io/cluster/devops-eks-cluster" = "shared"
    }
}

resource "aws_internet_gateway" "main" {
    vpc_id = aws_vpc.main.id
    tags = {
        Name = "main-internet-gateway"
    }
}

resource "aws_route_table" "public" {
    vpc_id = aws_vpc.main.id
    route {
        cidr_block = "0.0.0.0/0"
        gateway_id = aws_internet_gateway.main.id
    }
    tags = {
        Name = "main-public-routing-table"
    }
}

resource "aws_route_table_association" "public_1"{
    subnet_id = aws_subnet.public_1.id
    route_table_id = aws_route_table.public.id
}


resource "aws_route_table_association" "public_2"{
    subnet_id = aws_subnet.public_2.id
    route_table_id = aws_route_table.public.id
}

resource "aws_eip" "nat" {
    domain = "vpc"
    tags = {
        Name = "main-elastic-ip"
    }
}

resource "aws_nat_gateway" "main" {
    allocation_id = aws_eip.nat.id
    subnet_id = aws_subnet.public_1.id
    tags = {
        Name = "main-NAT-gateway"
    }
    depends_on = [
        aws_internet_gateway.main
    ]
}

resource "aws_route_table" "private"{
    vpc_id = aws_vpc.main.id
    route {
        cidr_block = "0.0.0.0/0"
        nat_gateway_id = aws_nat_gateway.main.id
    }
    tags = {
        Name = "main-private-routing-table"
    }
}

resource "aws_route_table_association" "private_1" {
    route_table_id = aws_route_table.private.id
    subnet_id = aws_subnet.private_1.id
}

resource "aws_route_table_association" "private_2" {
    route_table_id = aws_route_table.private.id
    subnet_id = aws_subnet.private_2.id
}
