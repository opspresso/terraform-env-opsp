# Agent Documents 스토리지

이 root는 eks-demo의 Agent Documents가 서식 원본과 문서 버전을 보관하는 전용 S3 버킷을 관리한다. SSE-S3, 퍼블릭 접근 차단, HTTPS 전용 버킷 정책과 삭제 방지를 적용한다.

`terraform output -raw source_bucket`을 서비스의 `S3_BUCKET`으로 사용한다. eks-demo 삭제(2026-12-15)로 런타임 접근에 쓰던 `7-eks-shared`의 `agent-documents` Pod Identity 역할은 없다. 이미지 게시는 [8-agent-studio](../8-agent-studio)의 저장소별 ECR 릴리즈 역할로 관리한다.
