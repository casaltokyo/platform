module TakesNumbers
  extend ActiveSupport::Concern

  private

  # How many of each age and of each product: places[adult]=2.
  def numbers = %i[places products].to_h { [it, params[it].respond_to?(:to_unsafe_h) ? params[it].to_unsafe_h : {}] }
end
