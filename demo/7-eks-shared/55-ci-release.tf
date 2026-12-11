# ci-release: the build step of the agent-forge release Workflow (argocd-env-projects charts/ci, namespace
# agent-release). That step builds the tagged commit of main with a privileged dind sidecar, so a Dockerfile RUN can
# gain root on the node. Its nodes therefore run only that step: the taint opspresso.com/ci-release is tolerated by
# it alone, and the release steps that hold a credential (publish to prod ECR, the GitOps deploy key, the GitHub App)
# run elsewhere. It is not ci-docker: pull request code gains node root there, and a node that ran it must not build a
# release image. It reuses the delivery-build NodeClass for its large Docker disk. Releases run one at a time (Argo
# mutex), so one node serves them and a second permits replacement. Nodes exist only while a release builds. Spot
# only: a Spot reclaim stops the step, and Argo runs it again on another node.

resource "kubernetes_manifest" "ci_release_node_pool" {
  manifest = {
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata   = { name = "ci-release" }
    spec = {
      template = {
        spec = {
          nodeClassRef = { group = "eks.amazonaws.com", kind = "NodeClass", name = kubernetes_manifest.delivery_build_node_class.manifest.metadata.name }
          taints       = [{ key = "opspresso.com/ci-release", value = "true", effect = "NoSchedule" }]
          requirements = concat(local.node_requirements, [
            { key = "kubernetes.io/arch", operator = "In", values = ["arm64"] },
            { key = "karpenter.sh/capacity-type", operator = "In", values = ["spot"] },
            { key = "eks.amazonaws.com/instance-category", operator = "In", values = ["m", "r"] },
            { key = "eks.amazonaws.com/instance-cpu", operator = "In", values = ["8"] },
          ])
          expireAfter = "336h"
          # The build Pod carries karpenter.sh/do-not-disrupt; a drain waits for the step's 60-minute deadline.
          terminationGracePeriod = "65m"
        }
      }
      disruption = {
        consolidationPolicy = "WhenEmpty"
        consolidateAfter    = "10m"
        budgets             = [{ nodes = "1" }]
      }
      limits = { cpu = "16", memory = "128Gi" }
    }
  }
}
