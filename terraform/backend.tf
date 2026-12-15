terraform {
  backend "s3" {
    key          = "fase4/terraform.tfstate"
    region       = "us-east-2"
    use_lockfile = true
  }
}
