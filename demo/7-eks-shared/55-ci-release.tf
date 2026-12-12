# ci-release: the repository code steps of namespace agent-release (argocd-env-projects charts/ci): the build of the
# agent-forge release and the update of the Sandbox pins. The build builds the tagged commit of main with a privileged
# dind sidecar, so a Dockerfile RUN can gain root on the node. Its nodes therefore run only those steps and one step with
# a credential: the propose step of the Sandbox pins (the GitHub App key), which mounts the claims that the update step
# wrote and so must not mount them on core-2c. It runs on a new node of its own, like each repository code step, and
# policy agent-release-pods admits that account only there. The other credential steps (the release gate, the pins
# fetch, the commit status, and later the publish to prod ECR and the GitOps deploy key) run on core-2c. It is not
# ci-docker: pull request code gains node root there, and a node that ran it must not build a release image. It reuses
# the delivery-build NodeClass for its large Docker disk. Spot first, on-demand when Spot has no capacity: the claims of
# these Workflows bind in zone 2c, so a 2c Spot shortage must not block a build. A Spot reclaim stops the step, and Argo
# runs it again on another node.
#
# One Pod per node in its life: the Pods select node label node-restriction.kubernetes.io/ci-release-run
# equal to their own Pod name, and the requirement below (Exists) makes Karpenter start a new node with that value. A
# kubelet cannot write a node-restriction.kubernetes.io label (NodeRestriction), so node root after one Pod cannot draw
# the next run, or a retry, to its node. Policy agent-release-pods (argocd-env-projects charts/ci) requires the selector.
# A used node never matches another Pod, so it goes as soon as it is empty. Two nodes at most; a run waits while a used
# node drains.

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
            { key = "karpenter.sh/capacity-type", operator = "In", values = ["spot", "on-demand"] },
            { key = "eks.amazonaws.com/instance-category", operator = "In", values = ["m", "r"] },
            { key = "eks.amazonaws.com/instance-cpu", operator = "In", values = ["8"] },
            { key = "node-restriction.kubernetes.io/ci-release-run", operator = "Exists" },
          ])
          expireAfter = "336h"
          # The build Pod carries karpenter.sh/do-not-disrupt; a drain waits for the step's 60-minute deadline.
          terminationGracePeriod = "65m"
        }
      }
      disruption = {
        consolidationPolicy = "WhenEmpty"
        consolidateAfter    = "0s"
        budgets             = [{ nodes = "1" }]
      }
      limits = { cpu = "16", memory = "128Gi" }
    }
  }
}
