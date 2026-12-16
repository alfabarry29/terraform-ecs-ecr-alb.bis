# A record binds a separately authenticated review to this topology.
# Neither digest authenticates a reviewer or proves the underlying evidence.
module "review_context" {
  source = "./modules/review_context"
}
