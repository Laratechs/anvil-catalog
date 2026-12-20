# The Laratechs Anvil catalog: what a service and each cloud are made of.
# Anvil servers run a tagged revision of this repository (README.md).
catalog {
  contract = 4
  # Contract 4 adds anvil.stopped and the address status key, which
  # deployment "gcpvm" uses.
  requires_anvil = ">= 0.4.0"
}
