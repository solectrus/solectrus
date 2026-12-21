# The grid import of the timeframe by the tiers of the tariff, below the costs
# in the tooltip of the grid import (see Price::TierEnergy): a group for the
# electricity price and one for the grid fee, each with a title while both
# have tiers, as the two parts of a bill. The rows of a group take the digits
# of the total in the header, so they add up to it as shown. The insights show
# their total with fewer digits and give its `format`.
class GridImport::Tiers::Component < ViewComponent::Base
  def initialize(timeframe:, format: nil)
    super()
    @timeframe = timeframe
    @format = format
  end

  attr_reader :timeframe

  def render? = groups.any?

  # [[title, rows, energy], ...] of each price with tiers in the timeframe
  def groups
    @groups ||= begin
      list = PriceTiers::TIERED_NAMES.filter_map { group_of(it) }
      list.map { |name, rows, energy| [(Price.human_enum_name(:name, name) if list.many?), rows, energy] }
    end
  end

  private

  def group_of(name)
    rows = Price::TierEnergy.new(timeframe, price_name: name).rows
    return if rows.blank?

    parts = rows.map(&:last)
    energy = RoundedSum.new(parts, **(@format || { unit: :watt, context: :total, scaling: parts.sum, precision: 3 }))
    [name, rows, energy] if energy.sum.to_f.positive?
  end
end
