# 7-eks-shared

여러 opspresso 서비스가 함께 쓰는 `eks-demo`(terraform-env-demo `demo/5-eks`)의 전용 리소스를 둔다.

| 파일 | 내용 |
| --- | --- |
| `20-pod-roles.tf`, `policies/<key>.json`, `policies/trust/pod-identity.json` | Pod Identity 역할 `pod-role--<key>`와 정책. 키 목록은 `03-locals.tf`의 `pod_identities` |
| `30-pod-identity.tf` | 위 역할과 ServiceAccount를 잇는 `eks-demo` association |
| `40-github-roles.tf`, `policies/github-*.json`, `policies/trust/github-*.json` | opspresso 저장소 CI가 assume하는 GitHub Actions 역할 |
| `50-workspaces.tf`, `51-rovr-sandboxes.tf`, `52-delivery-build.tf`, `53-ci-sandboxes.tf`, `54-ci-docker.tf`, `55-ci-release.tf` | 워크로드별 NodeClass·NodePool. 공통 값은 `03-locals.tf`의 `node_class_spec`·`node_requirements` |
| `60-agent-release-secrets.tf`, `policies/agent-release-secrets.json`, `policies/trust/agent-release-secrets.json` | namespace `agent-release`의 SecretStore가 assume하는 역할 `agent-release-secrets` |
| `61-agent-release-github-app.tf`, `policies/agent-release-github-app.json` | `agent-release`의 SecretStore `agent-release-github-app`이 assume하는 역할 `agent-release-github-app`(trust는 위와 같음) |

역할 이름은 다른 root와 서비스가 이름으로 참조한다(예: `pod-role--agent-runway`, `pod-role--delivery-target`). 이름을 바꾸지 않는다.
이 root는 AWS와 Kubernetes provider를 함께 쓰므로 plan에도 `eks-demo` API 접근 권한이 필요하다.

## Node pool

opspresso 서비스 전용 NodeClass·NodePool을 둔다.
기본 노드(`general`, `general-amd64`, `core-*`)와 GitHub Actions runner pool은 terraform-env-demo `demo/6-eks-node`가 관리한다.
두 root는 같은 구조를 쓴다. 파일은 워크로드마다 `NN-<워크로드>.tf` 하나이고, NodeClass(`<워크로드>_node_class`)와 NodePool(`<워크로드>_node_pool`)을 이 순서로 둔다.
NodePool은 NodeClass·taint·구매 방식·architecture가 다르거나 다른 저장소가 pool 이름을 쓸 때만 나눈다.

| NodePool | 사용처 |
| --- | --- |
| `workspaces` | Agent Forge Sandbox Job(Workspace) |
| `rovr-sandboxes` | rovr sub-agent run |
| `delivery-amd64`, `delivery-arm64` | Agent Runway Release의 컨테이너 build(`linux/amd64`, `linux/arm64`) |
| `ci-sandboxes` | agent-forge CI의 Kubernetes 검사가 만드는 Sandbox Job |
| `ci-docker` | agent-forge CI의 `runtime` step(privileged dind로 Docker 검사) |
| `ci-release` | agent-forge 릴리즈의 `build` step(privileged dind로 release image build)과 Sandbox pin의 `update` step |

Workspace pool은 기존 Auto Mode node 역할과 private subnet·EKS primary security group을 재사용한다.
`workspaces` NodeClass는 암호화된 160Gi ephemeral disk, `DefaultDeny`와 network policy event log를 사용한다.
`workspaces` NodeClass는 커널 값 `user.max_user_namespaces=128`도 설정한다. Agent Forge 0.83.0 이상은 Sandbox Pod를
`hostUsers: false`로 실행하므로 Pod마다 user namespace가 하나 필요하다. 이 값을 먼저 적용한 뒤 Forge를 올린다. Bottlerocket 기본값 0에서는 이 Pod가 `no space left on device`로
시작하지 않는다. 이 NodeClass를 함께 쓰는 rovr 실행 Pod를 포함해 컨테이너 안의 workload는 seccomp `RuntimeDefault` 때문에
user namespace를 직접 만들 수 없다.
전용 taint와 `karpenter.sh/nodepool=workspaces`로 앱·DB와 실행 Pod를 분리하고, pool의 총 한도는
`workspace_max_pods=32`에서는 CPU 48개·메모리 384Gi다. 4-CPU 노드당 1-CPU/2Gi 실행 Pod
3개와 kubelet·DaemonSet 여유를 계산하고 교체용 노드 1개를 허용한다. 노드는 수요가 있을 때만
생성한다. namespace quota와 worker 동시성은 `argocd-env-apps`가 소유하며 같은 용량으로 맞춘다.
노드의 이미지 캐시는 kubelet이 관리하며 Workspace마다 DinD 이미지 사본을 저장하지 않는다.
`argocd-env-addons`의 EKS network policy controller를 먼저 준비한다.

rovr sandbox pool(`rovr-sandboxes`)은 `workspaces` NodeClass를 재사용하고 taint `rovr.dev/sandbox`로
rovr 실행 Pod만 받는다. 실행 Pod는 2 CPU·4Gi를 요청하므로 8-CPU m·r 노드(32Gi 이상)에 3개씩 배치한다.
한도는 `rovr_sandbox_max_pods=6`에서 노드 3대(CPU 24개·메모리 192Gi)이며 교체용 노드 1대를 포함한다.
이 값은 `argocd-env-apps`의 `env/eks-demo.yaml` `rovr.sandbox.max_runs`와 같게 유지한다.
실행 Pod는 `karpenter.sh/do-not-disrupt`를 달고, 노드 drain은 rovr sandbox 마감(90분)까지 기다린다. Spot 회수는 2분 예고 뒤 실행 중인 run을 중단시킨다.

`delivery-amd64`·`delivery-arm64` pool은 Agent Runway Release의 컨테이너 image를 그 architecture에서 native로 build한다(argocd-env-projects `charts/delivery`
`files/app-build-v2.yaml`). `build` step은 nodeSelector `karpenter.sh/nodepool: delivery-<arch>`로 이 pool만 쓴다.
taint `agentops.clush.net/delivery-build`는 `app-build-v2`의 step만 허용하고, build가 없으면 pool은 비어 있다(`WhenEmpty` 10분).
두 pool은 NodeClass `delivery-build`를 쓴다. 기본 NodeClass와 같은 node 역할·subnet·security group을 쓰고, ephemeral disk만 200Gi(`delivery_build_ephemeral_storage_gib`)다.
kaniko가 Dockerfile의 `RUN`을 build 컨테이너 안에서 실행하므로 build 파일과 layer snapshot이 노드 디스크에 쌓인다. 큰 build(예: Elasticsearch)는 30~60Gi를 쓰고, step의 디스크 요청은 20Gi, 한도는 150Gi다.
`delivery-arm64`는 8-CPU m·r 노드(32Gi 이상)이고 한도는 노드 4대(CPU 32개·메모리 256Gi)다. `delivery-amd64`는 4·8-CPU m·c·r 노드이고 한도는 CPU 16개·메모리 128Gi다.
build Pod는 `karpenter.sh/do-not-disrupt`를 달고, 노드 drain은 build step 마감(2시간)과 정리 시간을 더한 130분까지 기다린다.
Spot만 쓰므로 Spot 회수는 실행 중인 build를 중단시키고, step은 다른 노드에서 처음부터 다시 실행한다.

`ci-sandboxes` pool은 agent-forge CI(argocd-env-projects `charts/ci`)의 Kubernetes 검사가 namespace `agent-ci-forge`에 만드는 Sandbox Job을 받는다.
이 Job은 PR 코드로 만든 Sandbox image를 실행하므로 사용자 Sandbox와 같은 노드에 두지 않는다. `workspaces` NodeClass를 재사용해
`hostUsers: false`와 `DefaultDeny`를 그대로 쓴다. taint는 `workspaces`와 같은 `agent-forge/workspace`다. Agent Forge가 이 toleration을 항상
붙이므로 다른 key를 쓸 수 없다. CI Job은 nodeSelector `karpenter.sh/nodepool: ci-sandboxes`로 이 pool을, 운영 Sandbox는
`FORGE_KUBE_NODE_POOL=workspaces`(argocd-env-apps)로 `workspaces` pool을 고른다.
검사 Sandbox는 1 CPU를 요청하므로 4-CPU m·r 노드에 3개씩 배치한다. 한도는 `ci_sandbox_max_pods=3`에서 노드 2대(CPU 8개·메모리 64Gi)이며 교체용 노드 1대를 포함한다.
이 값은 `charts/ci`의 `agent-ci-forge` 상한 quota와 같게 유지한다. 검사가 없으면 pool은 비어 있다(`WhenEmpty` 5분).

`ci-docker` pool은 agent-forge CI(argocd-env-projects `charts/ci`, namespace `agent-ci-docker`)의 `runtime` step만 받는다.
이 step은 PR 코드를 privileged dind sidecar와 함께 실행하므로, 그 코드는 노드의 root 권한을 얻을 수 있다. 그래서 이 pool의 노드에는 그 Pod만 둔다.
taint `opspresso.com/ci-docker`는 `runtime` step만 허용하고, 자격 증명을 가진 CI step(`publish`, `kubernetes`)은 다른 노드에서 실행한다.
GitHub Actions runner(terraform-env-demo `gha-runners`)와도 노드를 함께 쓰지 않는다.
NodeClass는 Docker image 저장소용 200Gi disk가 있는 `delivery-build`를 재사용한다. 노드 역할·subnet·security group은 다른 pool과 같다.
`runtime` Pod는 2.5 CPU·9Gi를 요청하므로 8-CPU m·r 노드에 3개씩 배치한다. 한도는 `ci_docker_max_runs=3`에서 노드 2대(CPU 16개·메모리 128Gi)이며 교체용 노드 1대를 포함한다.
Pod는 `karpenter.sh/do-not-disrupt`를 달고, 노드 drain은 step 마감(45분)과 정리 시간을 더한 50분까지 기다린다. 실행이 없으면 pool은 비어 있다(`WhenEmpty` 10분).

`ci-release` pool은 namespace `agent-release`(argocd-env-projects `charts/ci`)의 저장소 코드 step만 받는다. agent-forge 릴리즈의 `build`와 Sandbox pin의 `update`다.
- **격리 이유:** 이 step은 main의 태그 commit을 privileged dind sidecar로 build한다. Dockerfile의 `RUN`은 노드의 root 권한을 얻을 수 있다.
- **다른 노드에서 실행하는 step:** taint `opspresso.com/ci-release`는 저장소 코드 step만 허용한다. 자격 증명을 가진 릴리즈 step은 다른 노드에서 실행한다. 그 step은 prod ECR 게시, GitOps deploy key 사용, GitHub App 사용이다.
- **`ci-docker`를 쓰지 않는 이유:** 그 pool에서는 PR 코드가 노드 root를 얻을 수 있다. 그런 코드를 실행한 노드는 release image를 build하지 않는다.
- **NodeClass:** `delivery-build`를 재사용한다.
- **노드 하나에 저장소 코드 Pod 하나:** Pod는 node label `node-restriction.kubernetes.io/ci-release-run`을 자기 Pod 이름으로 고른다. NodePool은 이 label을 `Exists`로 요구하므로 Karpenter는 Pod마다 그 값을 가진 새 노드를 만든다.
  kubelet은 `node-restriction.kubernetes.io/` label을 쓸 수 없다(NodeRestriction). 그래서 한 Pod가 노드 root를 얻어도 다음 실행이나 재시도를 자기 노드로 부르지 못한다. argocd-env-projects policy `agent-release-pods`가 이 selector를 요구한다.
- **노드 수:** 쓴 노드는 다른 Pod에 맞지 않으므로 비면 바로 지운다(`WhenEmpty` 0초). 한도는 8-CPU m·r 노드 2대(CPU 16개·메모리 128Gi)다. 쓴 노드가 지워지는 동안 다른 실행이 겹치면 한쪽이 기다린다.
- **적용 순서:** 이 변경을 argocd-env-projects `charts/ci`의 selector보다 먼저 적용한다. 반대 순서이면 Karpenter가 노드를 만들지 못해 step이 `Pending`으로 남는다.
- **drain:** Pod는 `karpenter.sh/do-not-disrupt`를 단다. 노드 drain은 step 마감(60분)과 정리 시간을 더한 65분까지 기다린다.
- **capacity type:** Spot을 먼저 쓰고, Spot 용량이 없으면 on-demand를 쓴다. 이 Workflow의 claim은 zone 2c에 묶이므로(자격 증명 step이 NodePool `core-2c`에서 실행) 2c의 Spot 부족이 build를 막으면 안 된다.
- **Spot 회수:** 회수되면 Argo가 step을 다른 노드에서 다시 실행한다.

## agent-release 비밀값

namespace `agent-release`의 SecretStore는 역할 `agent-release-secrets`를 assume한다.
- **assume하는 주체:** External Secrets controller의 역할 `pod-role--external-secrets`(terraform-env-demo `demo/4-role`)다. 그 역할의 정책도 이 역할에 대한 `sts:AssumeRole`을 허용해야 한다.
- **읽을 수 있는 값:** Secrets Manager `/agent-release/checkout-agent-forge` 하나만 읽는다. agent-forge의 읽기 전용 checkout key다.
  ARN 끝에 Secrets Manager가 붙이는 6자만 허용한다. GitHub App key와 argocd-env-apps key는 그 값을 쓰는 step을 추가할 때 각각 별도 역할로 읽는다.
- **경로를 `/k8s/*` 밖에 두는 이유:** controller 역할은 ClusterSecretStore `secrets-manager`를 위해 `/k8s/*`·`/common/*`를 직접 읽는다. 그 store는 저장소 코드를 실행하는 namespace(`agent-ci`, `agent-ci-docker`)도 허용한다. 이 값은 그 store로 읽을 수 없어야 한다.
- **KMS:** 값은 기본 key `aws/secretsmanager`로 암호화한다. 그래서 역할에 KMS 권한이 필요 없다. 다른 key로 만들면 읽지 못한다.
- **trust의 한계:** trust는 SecretStore를 구분하지 못한다. 그 controller가 처리하는 SecretStore는 모두 이 역할을 지정할 수 있다.
  argocd-env-projects `charts/ci`의 admission policy `agent-release-secret-stores`가 이 역할을 지정하는 SecretStore를 `agent-release`에서만 허용하고, ClusterSecretStore는 거부한다.
- **역할 ARN:** output `agent_release_secrets_role_arn`이다. `charts/ci`가 이 값을 받는다.

GitHub App key는 역할 `agent-release-github-app`으로 따로 읽는다. SecretStore 하나가 비밀값 하나만 읽게 하기 위해서다.
- **assume하는 주체:** SecretStore `agent-release-github-app`(namespace `agent-release`)이 External Secrets controller의 역할로 assume한다. trust는 `agent-release-secrets`와 같다. terraform-env-demo `demo/4-role`의 정책도 이 역할에 대한 `sts:AssumeRole`을 허용해야 한다.
- **읽을 수 있는 값:** Secrets Manager `/agent-release/github-app-key` 하나만 읽는다. ARN 끝의 6자만 허용한다.
- **trust의 한계:** admission policy `agent-release-secret-stores`가 이 역할을 `agent-release`의 SecretStore `agent-release-github-app`에서만 허용한다.
- **역할 ARN:** output `agent_release_github_app_role_arn`이다. `charts/ci`의 `githubApp.secretsRoleArn`이 이 값을 받는다.

릴리즈 게시 역할은 Pod Identity `pod-role--agent-forge-release-push`다.
- **연결 대상:** `agent-release`/`ci-forge-release-publish`.
- **권한:** prod ECR 저장소 `agent-forge`에만 push·pull한다.
- **사용하는 step:** 저장소 코드를 실행하지 않는 `publish` step만 이 ServiceAccount를 쓴다.

공유 Agent PostgreSQL과 다른 중요 서비스는 terraform-env-demo `demo/6-eks-node`의 on-demand `core-2a`·`core-2c` NodePool에서 실행한다.
