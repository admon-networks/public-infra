# admon-networks.com（ルート）と www を、blog.admon-networks.com の同じパスへ 301 転送する
# AdSense の審査（ルートの応答と ads.txt）のため。ads.txt の本体はブログ側に置く
# ポートフォリオ（トップページ）を作るときに、このファイルを置き換える

locals {
  apex_domain = var.zone_name # admon-networks.com
  apex_hosts  = [local.apex_domain, "www.${local.apex_domain}"]

  # ホスト × レコードの種類（A／AAAA）の組み合わせ
  apex_records = {
    for pair in setproduct(local.apex_hosts, ["A", "AAAA"]) :
    "${pair[0]}_${pair[1]}" => { name = pair[0], type = pair[1] }
  }
}

# 証明書（CloudFront に付けるので us-east-1）
resource "aws_acm_certificate" "apex" {
  provider                  = aws.us_east_1
  domain_name               = local.apex_domain
  subject_alternative_names = ["www.${local.apex_domain}"]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# DNS 検証用のレコード（証明書の自動更新にも使うので、消さないこと）
resource "aws_route53_record" "apex_cert_validation" {
  provider = aws.dns

  for_each = {
    for dvo in aws_acm_certificate.apex.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  zone_id         = data.aws_route53_zone.main.zone_id
  name            = each.value.name
  type            = each.value.type
  ttl             = 60
  records         = [each.value.record]
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "apex" {
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.apex.arn
  validation_record_fqdns = [for r in aws_route53_record.apex_cert_validation : r.fqdn]
}

resource "aws_cloudfront_function" "apex_redirect" {
  name    = "blog-prod-cff-apex-redirect"
  runtime = "cloudfront-js-2.0"
  comment = "admon-networks.com から blog.admon-networks.com への 301 転送"
  publish = true
  code    = file("${path.module}/functions/apex-redirect.js")
}

resource "aws_cloudfront_distribution" "apex" {
  enabled         = true
  comment         = "admon-networks.com -> blog.admon-networks.com (301)"
  aliases         = local.apex_hosts
  is_ipv6_enabled = true
  http_version    = "http2and3"
  price_class     = "PriceClass_200"

  # 関数がすべてに転送を返すので、オリジンには届かない（指定が必須なのでブログのバケットを置く）
  origin {
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_id                = local.s3_origin_id
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  default_cache_behavior {
    target_origin_id       = local.s3_origin_id
    viewer_protocol_policy = "allow-all"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    cache_policy_id        = data.aws_cloudfront_cache_policy.caching_optimized.id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.apex_redirect.arn
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.apex.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}

# admon-networks.com と www の A／AAAA を、転送用の CloudFront に向ける
resource "aws_route53_record" "apex" {
  provider = aws.dns
  for_each = local.apex_records

  zone_id = data.aws_route53_zone.main.zone_id
  name    = each.value.name
  type    = each.value.type

  alias {
    name                   = aws_cloudfront_distribution.apex.domain_name
    zone_id                = aws_cloudfront_distribution.apex.hosted_zone_id
    evaluate_target_health = false
  }
}
