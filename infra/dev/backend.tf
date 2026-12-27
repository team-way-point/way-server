terraform {
  # The bucket is created outside this configuration (versioned, SSE-S3, public access blocked).
  # WayTerraform can only read and write this state object and its lock file.
  backend "s3" {
    bucket              = "way-tfstate-dev-627807502782"
    key                 = "way/dev/terraform.tfstate"
    region              = "ap-northeast-2"
    profile             = "way-tf"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["627807502782"]
  }
}
