# The API documentation is public on the internet, behind one shared password
# that CloudFront checks before a request reaches the load balancer.
locals {
  api_docs_username = "way"
}

# Created by hand in Parameter Store as SecureString, so `terraform destroy`
# leaves it alone and the team keeps the same password. To change it, edit the
# parameter and apply. The value still reaches Terraform state and the function
# code, so use one that protects nothing else.
data "aws_ssm_parameter" "api_docs_password" {
  count = var.expose_api_docs ? 1 : 0

  name = "/way/dev/api-docs-password"
}

resource "aws_cloudfront_function" "api_docs_auth" {
  count = var.expose_api_docs ? 1 : 0

  name    = "way-dev-api-docs-auth"
  runtime = "cloudfront-js-2.0"
  publish = true
  code = templatefile("${path.module}/api-docs-auth.js.tftpl", {
    expected_authorization = "Basic ${base64encode("${local.api_docs_username}:${data.aws_ssm_parameter.api_docs_password[0].value}")}"
  })

  # The distribution must let go of the function before it can be deleted.
  lifecycle {
    create_before_destroy = true
  }
}

output "api_docs_url" {
  value = var.expose_api_docs ? "https://${aws_cloudfront_distribution.way.domain_name}/swagger-ui.html" : null
}

output "api_docs_username" {
  value = local.api_docs_username
}

output "api_docs_password" {
  value     = one(data.aws_ssm_parameter.api_docs_password[*].value)
  sensitive = true
}
