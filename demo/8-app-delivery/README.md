# 8-app-delivery

다른 계정의 machine target이 쓰는 계정 공용 리소스입니다. 2026-12-15에 EKS `eks-demo`와 VPC를 삭제하면서 push 역할과 RDS·Valkey 네트워크 리소스를 destroy했습니다. 그 계약은 `agent-platform/docs/APP_DELIVERY.md`와 `agent-platform/docs/DELIVERY_RESOURCES.md`에 있었습니다.

| 리소스 | 용도 |
| --- | --- |
| ECR registry policy | `target_account_ids`(다른 계정 eb Target)의 instance 역할 `runway-*-app`에 `projects/*` 이미지 pull을 허용합니다. 계정에 하나뿐인 정책이므로 다른 registry 권한도 이 리소스에 추가합니다 |
| Route53 NS 레코드(`rovr.dev`) | `target_domains`의 앱 도메인(다른 AWS 계정이나 Azure 구독의 machine target)을 그 zone으로 위임합니다. name server는 그 zone을 만든 root의 output입니다(terraform-env-two `two/3-domain`, terraform-env-dev `dev/3-domain`, terraform-env-azure `dmz/3-domain`). 하위 zone을 지우기 전에 이 레코드를 먼저 지웁니다 |

Service-linked role `AWSServiceRoleForRDS`·`AWSServiceRoleForElastiCache`는 계정 공용이라 destroy하지 않고 state에서만 제거했습니다. 이 root는 더 이상 관리하지 않습니다.

## 적용

```bash
terraform init
terraform plan
terraform apply
```
