locals {
  name_prefix = "${var.project_name}-${var.tags[\"Environment\"]}"
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)

  public_subnet_cidrs = [
    for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, var.public_subnet_newbits, i)
  ]

  private_subnet_cidrs = [
    for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, var.private_subnet_newbits, 100 + i)
  ]
}
