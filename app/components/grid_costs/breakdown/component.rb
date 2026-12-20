class GridCosts::Breakdown::Component < ViewComponent::Base
  include GridCosts::Split

  def initialize(data:)
    super()
    @data = data
  end

  attr_reader :data

  def costs
    @costs ||= RoundedSum.new(grid_cost_parts, unit: :money)
  end
end
