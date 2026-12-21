# The grid import of the timeframe by the tiers of the tariff, below the costs
# in the tooltip of the grid import (see Price::TierEnergy): a group for the
# electricity price and one for the grid fee, as the two parts of a bill. While
# both have tiers, each has a title, which says that both split the same
# energy. The rows of a group take the digits of the total in the header, so
# they add up to it as shown.
class GridImport::Tiers::Component < ViewComponent::Base
  def initialize(timeframe:)
    super()
    @timeframe = timeframe
  end

  attr_reader :timeframe

  def render? = groups.any?

  # [[title, rows, energy], ...] of each price with tiers in the timeframe
  def groups
    @groups ||= begin
      list = PriceTiers::TIERED_NAMES.filter_map { group_of(it) }
      list.map { |name, rows, energy| [(t(".by_#{name}") if list.many?), rows, energy] }
    end
  end

  private

  def group_of(name)
    rows = Price::TierEnergy.new(timeframe, price_name: name).rows
    return if rows.blank?

    parts = rows.map(&:last)
    energy = RoundedSum.new(parts, unit: :watt, context: :total, scaling: parts.sum, precision: 3)
    [name, rows, energy] if energy.sum.to_f.positive?
  end
end
