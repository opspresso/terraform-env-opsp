# ci-docker: the runtime step of the agent-forge CI Workflow (argocd-env-projects charts/ci, namespace agent-ci-docker).
# That step runs pull request code with a privileged dind sidecar, so its code can gain root on the node. A node of
# this pool therefore runs only those Pods: the taint opspresso.com/ci-docker is tolerated by that step alone, and the
# CI steps that hold a credential (publish, kubernetes) run elsewhere. It reuses the delivery-build NodeClass for its
# large Docker disk. Nodes exist only while runs are active. Spot only: a Spot reclaim stops the step, and Argo runs
# it again on another node.

locals {
  # An 8-CPU m node (32Gi; r 64Gi) holds three runtime Pods (check container + dind sidecar, 2.5 CPU / 9Gi requests)
  # after kubelet and DaemonSets. One extra node permits replacement.
  ci_docker_node_limit = ceil(var.ci_docker_max_runs / 3) + 1
}

resource "kubernetes_manifest" "ci_docker_node_pool" {
  manifest = {
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata   = { name = "ci-docker" }
    spec = {
      template = {
        spec = {
          nodeClassRef = { group = "eks.amazonaws.com", kind = "NodeClass", name = kubernetes_manifest.delivery_build_node_class.manifest.metadata.name }
          taints       = [{ key = "opspresso.com/ci-docker", value = "true", effect = "NoSchedule" }]
          requirements = concat(local.node_requirements, [
            { key = "kubernetes.io/arch", operator = "In", values = ["arm64"] },
            { key = "karpenter.sh/capacity-type", operator = "In", values = ["spot"] },
            { key = "eks.amazonaws.com/instance-category", operator = "In", values = ["m", "r"] },
            { key = "eks.amazonaws.com/instance-cpu", operator = "In", values = ["8"] },
          ])
          expireAfter = "336h"
          # Runtime Pods carry karpenter.sh/do-not-disrupt; a drain waits for the step's 45-minute deadline.
          terminationGracePeriod = "50m"
        }
      }
      disruption = {
        consolidationPolicy = "WhenEmpty"
        consolidateAfter    = "10m"
        budgets             = [{ nodes = "1" }]
      }
      limits = { cpu = tostring(local.ci_docker_node_limit * 8), memory = "${local.ci_docker_node_limit * 64}Gi" }
    }
  }
}
