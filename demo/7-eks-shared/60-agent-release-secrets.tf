# The secrets of namespace agent-release (argocd-env-projects charts/ci): the GitHub App key, the read-only checkout
# key of agent-forge and the write key of argocd-env-apps, under /agent-release/ in Secrets Manager. The namespaced
# SecretStore of agent-release assumes this role from the External Secrets controller's role
# (pod-role--external-secrets, terraform-env-demo demo/4-role, which must allow sts:AssumeRole on it).
# The prefix is outside /k8s/* and /common/*, the paths that the controller's own role reads for ClusterSecretStore
# secrets-manager. That store admits agent-ci and agent-ci-docker, the namespaces that run repository code, so these
# secrets must not be readable through it.
# The trust cannot tell SecretStores apart: any SecretStore served by that controller may name this role. Argo CD
# creates the SecretStores of the CI namespaces, and charts/ci keeps the one that names this role in agent-release.
# The secrets use the default aws/secretsmanager key, so the role needs no KMS statement.
resource "aws_iam_role" "agent_release_secrets" {
  name = "agent-release-secrets"
  # EKS Pod Identity session tags are transitive, so the chained session carries them: sts:TagSession allows them.
  assume_role_policy = templatefile("${path.module}/policies/trust/agent-release-secrets.json", {
    external_secrets_role_arn = "arn:aws:iam::${local.account_id}:role/pod-role--external-secrets"
  })

  tags = {
    Name = "agent-release-secrets"
  }
}

resource "aws_iam_role_policy" "agent_release_secrets" {
  name   = "agent-release-secrets"
  role   = aws_iam_role.agent_release_secrets.id
  policy = file("${path.module}/policies/agent-release-secrets.json")
}
