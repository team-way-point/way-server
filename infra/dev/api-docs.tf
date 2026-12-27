# The API documentation is public on the internet, behind one shared password
# that CloudFront checks before a request reaches the load balancer.
locals {
  api_docs_username = "way"
}

# Ends up in Terraform state and in the function code, so it is generated here
# and used for nothing else.
resource "random_password" "api_docs" {
  count = var.expose_api_docs ? 1 : 0

  length  = 24
  special = false
}

resource "aws_cloudfront_function" "api_docs_auth" {
  count = var.expose_api_docs ? 1 : 0

  name    = "way-dev-api-docs-auth"
  runtime = "cloudfront-js-2.0"
  publish = true
  code = templatefile("${path.module}/api-docs-auth.js.tftpl", {
    expected_authorization = "Basic ${base64encode("${local.api_docs_username}:${random_password.api_docs[0].result}")}"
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
  value     = one(random_password.api_docs[*].result)
  sensitive = true
}
