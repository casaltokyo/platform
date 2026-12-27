class ProposalJob < ApplicationJob
  # One at a time: an answer can take minutes, and the mail needs a worker meanwhile.
  limits_concurrency key: "all", duration: Claimable::ABANDONED_AFTER

  def perform(proposal) = proposal.carry_out
end
