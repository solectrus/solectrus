# @label GridCostsGraph
# @logical_path features/balance
# @display max_width 32rem
class GridCostsGraphComponentPreview < ViewComponent::Preview
  # @!group Overview

  # @label Default
  def default
    render GridCosts::Graph::Component.new(costs: 100, revenue: 30)
  end

  # @label Small Costs
  def small_costs
    render GridCosts::Graph::Component.new(costs: 10, revenue: 300)
  end

  # @!endgroup
end
