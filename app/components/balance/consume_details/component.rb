class Balance::ConsumeDetails::Component < ViewComponent::Base
  include GridCosts::Split

  def initialize(data:)
    super()
    @data = data
  end

  attr_accessor :data

  # The tooltip belongs to the key figure of the grid costs, so they come first
  # and keep their value. The opportunity costs take the rest of the total.
  def costs
    @costs ||=
      RoundedSum.new(
        [data.grid_costs, data.opportunity_costs],
        unit: :money,
        **shared_precision,
      )
  end

  # The grid costs split into base fee, bonus and energy costs
  def import_costs
    @import_costs ||= RoundedSum.new(grid_cost_parts, unit: :money, **shared_precision)
  end

  private

  # Both sums print the grid costs, so with the breakdown they share one
  # precision: the finest that any row needs. Without it, the single sum finds
  # its own.
  def shared_precision
    return {} unless breakdown?

    @shared_precision ||= {
      precision:
        RoundedSum.finest_formatter(
          [
            *grid_cost_parts,
            data.grid_costs,
            data.opportunity_costs,
            data.total_costs,
          ],
          unit: :money,
        ).precision,
    }
  end
end
