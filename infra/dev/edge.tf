# Public entry point: CloudFront (HTTPS/WSS) -> ALB (HTTP, CloudFront only) -> ECS task.
#
# Traffic path and what each hop enforces:
#   client --https--> CloudFront --http + X-Origin-Verify--> ALB --http:8080--> task
#   - The ALB security group accepts only CloudFront's origin-facing IP ranges.
#   - The ALB listener forwards only requests carrying the secret header, so a
#     third party cannot reach the app through their own CloudFront distribution.
#   - The task security group accepts 8080 only from the ALB security group.

locals {
  origin_verify_header = "X-Origin-Verify"
}

# An ALB needs subnets in at least two availability zones.
resource "aws_subnet" "alb_b" {
  vpc_id               = aws_vpc.way.id
  cidr_block           = "10.40.2.0/24"
  availability_zone_id = "apne2-az3"
  tags                 = { Name = "way-dev-alb-public-b" }
}

resource "aws_route_table_association" "alb_b" {
  subnet_id      = aws_subnet.alb_b.id
  route_table_id = aws_route_table.public.id
}

resource "random_password" "origin_verify" {
  length  = 48
  special = false
}

data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

resource "aws_security_group" "alb" {
  name        = "way-dev-alb"
  description = "WAY ALB, reachable from CloudFront only"
  vpc_id      = aws_vpc.way.id
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_cloudfront" {
  security_group_id = aws_security_group.alb.id
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_ecs" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.ecs.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_ingress_rule" "ecs_from_alb" {
  security_group_id            = aws_security_group.ecs.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_lb" "way" {
  name                       = "way-dev"
  load_balancer_type         = "application"
  internal                   = false
  security_groups            = [aws_security_group.alb.id]
  subnets                    = [aws_subnet.ecs.id, aws_subnet.alb_b.id]
  drop_invalid_header_fields = true

  depends_on = [
    aws_route_table_association.ecs,
    aws_route_table_association.alb_b,
  ]
}

resource "aws_lb_target_group" "way" {
  name                 = "way-dev"
  port                 = 8080
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = aws_vpc.way.id
  deregistration_delay = 30

  # The app has no actuator endpoint yet, so this is a liveness check: any
  # answer below 500 means Tomcat is serving. Unknown paths return 404.
  health_check {
    path                = "/"
    matcher             = "200-499"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.way.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Forbidden"
      status_code  = "403"
    }
  }
}

# Defense in depth: the app already disables these paths through
# SPRINGDOC_* variables, and this rule answers 404 even if someone re-enables them.
resource "aws_lb_listener_rule" "block_api_docs" {
  count = var.expose_api_docs ? 0 : 1

  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Not Found"
      status_code  = "404"
    }
  }

  condition {
    path_pattern {
      values = ["/v3/api-docs", "/v3/api-docs/*", "/swagger-ui.html", "/swagger-ui/*"]
    }
  }
}

resource "aws_lb_listener_rule" "forward_from_cloudfront" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 20

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.way.arn
  }

  condition {
    http_header {
      http_header_name = local.origin_verify_header
      values           = [random_password.origin_verify.result]
    }
  }
}

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_viewer" {
  name = "Managed-AllViewer"
}

resource "aws_cloudfront_distribution" "way" {
  enabled         = true
  comment         = "way-dev"
  is_ipv6_enabled = true
  http_version    = "http2"
  price_class     = "PriceClass_200"

  origin {
    origin_id   = "way-alb"
    domain_name = aws_lb.way.dns_name

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "http-only"
      origin_ssl_protocols   = ["TLSv1.2"]
      origin_read_timeout    = 60
    }

    custom_header {
      name  = local.origin_verify_header
      value = random_password.origin_verify.result
    }
  }

  # API and WebSocket traffic: no caching, every header, cookie and query string
  # reaches the app (VIN header, access_token cookie, Upgrade handshake).
  default_cache_behavior {
    target_origin_id         = "way-alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id

    dynamic "function_association" {
      for_each = aws_cloudfront_function.api_docs_auth

      content {
        event_type   = "viewer-request"
        function_arn = function_association.value.arn
      }
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

output "api_base_url" {
  value = "https://${aws_cloudfront_distribution.way.domain_name}"
}
