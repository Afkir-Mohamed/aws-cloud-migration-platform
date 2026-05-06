# prod environment - larger instances, more nodes, multi-AZ
environment        = "prod"
aws_region         = "eu-west-1"
project_name       = "migration-platform"
node_instance_type = "t3.large"
node_desired_size  = 3
node_min_size      = 2
node_max_size      = 6
