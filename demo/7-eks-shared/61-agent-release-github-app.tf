# The private key of the GitHub App for namespace agent-release (argocd-env-projects charts/ci), the only secret that
# this role reads: /agent-release/github-app-key in Secrets Manager (the six characters that Secrets Manager appends
# to the ARN, and nothing else). Only SecretStore agent-release-github-app assumes it, from the External Secrets
# controller's role (pod-role--external-secrets, terraform-env-demo demo/4-role, which must allow sts:AssumeRole on
# it), with the same trust as agent-release-secrets. A role of its own keeps the App key out of the store that reads the
# checkout key: each SecretStore of agent-release reads one secret.
# Admission policy agent-release-secret-stores (argocd-env-projects charts/ci) admits this role only in SecretStore
# agent-release-github-app of agent-release, and no ClusterSecretStore or other store that names it.
resource "aws_iam_role" "agent_release_github_app" {
  name = "agent-release-github-app"
  assume_role_policy = templatefile("${path.module}/policies/trust/agent-release-secrets.json", {
    external_secrets_role_arn = "arn:aws:iam::${local.account_id}:role/pod-role--external-secrets"
  })

  tags = {
    Name = "agent-release-github-app"
  }
}

resource "aws_iam_role_policy" "agent_release_github_app" {
  name   = "agent-release-github-app"
  role   = aws_iam_role.agent_release_github_app.id
  policy = file("${path.module}/policies/agent-release-github-app.json")
}
