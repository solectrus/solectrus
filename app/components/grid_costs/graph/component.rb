class GridCosts::Graph::Component < ViewComponent::Base
  def initialize(costs:, revenue:)
    super()
    @costs = costs
    @revenue = revenue
  end

  attr_reader :costs, :revenue

  # A negative amount, like the costs at a negative price, has no bar. Its
  # value stands beside the empty bar instead.
  def max
    @max ||= [costs, revenue, 0].max
  end

  def costs_width
    width_of(costs)
  end

  def revenue_width
    width_of(revenue)
  end

  # Costs, revenue and their balance share one rounding, so they visibly add
  # up. The costs come first and keep their value, as in the other tooltips,
  # and the revenue takes the rest.
  def amounts
    @amounts ||= RoundedSum.new([-costs, revenue], unit: :money)
  end

  private

  def width_of(amount)
    return 0 unless max.positive? && amount.positive?

    (amount.fdiv(max) * 100).round
  end
end
