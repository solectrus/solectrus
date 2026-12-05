# The energy of a consumer by its source, in its tooltip while the tariff has
# tiers: the PV share, then the grid share with its tiers of one price below
# it (see Price::TierEnergy.of_consumer).
# The rows take the digits of the total in the header, so they add up to it
# as shown, and the tiers add up to the grid share.
class EnergySources::Component < ViewComponent::Base
  def initialize(timeframe:, sensor_name:, total:)
    super()
    @timeframe = timeframe
    @sensor_name = sensor_name
    @total = total
  end

  attr_reader :sensor_name

  def render? = rows.present? && energy.sum.to_f.positive?

  def rows
    return @rows if defined?(@rows)

    @rows = Price::TierEnergy.of_consumer(@timeframe, sensor_name).sources(@total)
  end

  def energy
    @energy ||= begin
      parts = rows.map(&:last)
      RoundedSum.new(parts, unit: :watt, context: :total, scaling: parts.sum, precision: 3)
    end
  end

  # The rounded energy of the PV share, the first row
  def pv = energy.parts.first

  # The tiers of the grid share as [name, rounded energy], nil for the days
  # without tiers
  def tiers = rows.drop(1).map { |_, name, _| name }.zip(energy.parts.drop(1))

  def grid = tiers.sum(&:last)

  def tier_label(name) = name || t('splitter.without_tiers')
end
