terraform {
  backend "s3" {
    bucket       = "finsight-finops-tfstate-locking-file"
    key          = "finsight/app/terraform.tfstate"
    region       = "sa-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
