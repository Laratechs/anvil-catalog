# The Laratechs Anvil catalog: what a service and each cloud are made of.
# Anvil servers run a tagged revision of this repository (README.md).
catalog {
  contract = 5
  # Contract 5 adds default_deployment, the service's implies and option
  # descriptions.
  requires_anvil = ">= 0.5.0"
  # Terraform 1.16 added destroy = false, which the github-repository
  # component uses.
  terraform_version = ">= 1.16"
  # What "anvil service create -deploy NAME" gets when the template implies
  # no deployment.
  default_deployment = "gcp"
}
