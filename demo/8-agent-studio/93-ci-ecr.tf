# Scratch images of agent* CI (argocd-env-projects charts/ci). The agent-forge verify Workflow pushes the command
# Sandbox image it built for one run, and its Kubernetes check pulls it on eks-demo nodes with the node role. Only the
# Pod Identity role pod-role--agent-ci-scratch-push (7-eks-shared) can push. Nothing here is a release.
resource "aws_ecr_repository" "ci_scratch" {
  for_each = toset(["agent-ci/agent-forge-sandbox"])

  name = each.key
  # Each run pushes its own tag (the Workflow name); a tag never moves to another image.
  image_tag_mutability = "IMMUTABLE"
  # The images are disposable, so the repository may be deleted with them.
  force_delete = true

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = each.key
  }
}

# A run uses its image within minutes. crane pushes a single image manifest, so the tag and the image expire together.
resource "aws_ecr_lifecycle_policy" "ci_scratch" {
  for_each = aws_ecr_repository.ci_scratch

  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Expire every image 3 days after its push"
      selection = {
        tagStatus   = "any"
        countType   = "sinceImagePushed"
        countUnit   = "days"
        countNumber = 3
      }
      action = { type = "expire" }
    }]
  })
}
