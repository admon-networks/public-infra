# blog は infra/blog スタックへ移管（レコード自体は削除しない）
removed {
  from = aws_route53_record.a_blog

  lifecycle {
    destroy = false
  }
}

# admon-networks.com と www は、停止中の Lightsail を向いていたため削除した。

# admon-networks.com と www の A／AAAA は、infra/blog/apex-redirect.tf で管理している（ブログへ 301 転送）。
# トップページ（ポートフォリオ）を作るときに、そちらを置き換える。
