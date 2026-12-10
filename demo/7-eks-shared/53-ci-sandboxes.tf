# ci-sandboxes: Sandbox Jobs of the agent-forge Kubernetes check (argocd-env-projects charts/ci, namespace agent-ci-forge).
# Separate so that CI Sandboxes, which run pull request code, never share a node with user Sandboxes on workspaces.
# It reuses the workspaces NodeClass: user namespaces (hostUsers: false), default-deny network policy and the
# encrypted ephemeral disk. The taint is the workspaces taint because Agent Forge always adds that toleration; the
# Jobs choose this pool with nodeSelector karpenter.sh/nodepool=ci-sandboxes, and production Sandboxes choose
# workspaces (argocd-env-apps FORGE_KUBE_NODE_POOL).

locals {
  # A 4-CPU node holds three 1-CPU check Sandboxes after kubelet and DaemonSets. One extra node permits replacement.
  ci_sandboxes_node_limit = ceil(var.ci_sandbox_max_pods / 3) + 1
}

resource "kubernetes_manifest" "ci_sandboxes_node_pool" {
  manifest = {
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata   = { name = "ci-sandboxes" }
    spec = {
      template = {
        spec = {
          nodeClassRef = { group = "eks.amazonaws.com", kind = "NodeClass", name = kubernetes_manifest.workspaces_node_class.manifest.metadata.name }
          taints       = [{ key = "agent-forge/workspace", value = "true", effect = "NoSchedule" }]
          requirements = concat(local.node_requirements, [
            { key = "kubernetes.io/arch", operator = "In", values = ["arm64"] },
            { key = "karpenter.sh/capacity-type", operator = "In", values = ["spot"] },
            { key = "eks.amazonaws.com/instance-category", operator = "In", values = ["m", "r"] },
            { key = "eks.amazonaws.com/instance-cpu", operator = "In", values = ["4"] },
          ])
          expireAfter            = "336h"
          terminationGracePeriod = "10m"
        }
      }
      disruption = {
        consolidationPolicy = "WhenEmpty"
        consolidateAfter    = "5m"
        budgets             = [{ nodes = "1" }]
      }
      limits = { cpu = tostring(local.ci_sandboxes_node_limit * 4), memory = "${local.ci_sandboxes_node_limit * 32}Gi" }
    }
  }
}
