class RetentionJob < ApplicationJob
  # The log says how many, never who. One rule that fails must not keep the others from running, so its error comes last.
  def perform
    failed = nil
    done = Retention::RULES.filter_map do |name, rule|
      "#{name} #{rule.call}"
    rescue => error
      failed ||= error
      "#{name} failed"
    end
    logger.info "Retention: #{done.join ", "}"
    raise failed if failed
  end
end
