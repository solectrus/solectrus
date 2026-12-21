# The insights of the grid import (Insights::Component) in two groups: the
# energy with its share of each price tier, then the costs with the price
# paid per kWh. The energy of each tier in kWh, which only a bill needs, stays
# in the tooltip (GridImport::Tiers::Component), and the lowest day is close
# to zero in most summers, so both are left out here.
#
# `total` is the first row (Insights::Total::Component). The mean and the
# highest day, which leads to `max_path`, need the permission of the trends
# (`permitted`).
class Insights::GridImport::Component < ViewComponent::Base
  # A tier of the tariff with its share of the energy
  Tier = Data.define(:name, :percent, :css)
  public_constant :Tier

  # The part of the bar without a color of the tariff form: the days without
  # tiers, or a fourth name after a change of the tariff
  OTHER_COLOR = 'bg-fill-strong'.freeze
  private_constant :OTHER_COLOR

  def initialize(insights:, total:, permitted:, max_path: nil)
    super()
    @insights = insights
    @total = total
    @permitted = permitted
    @max_path = max_path
  end

  attr_reader :insights, :total, :max_path

  delegate :data, :timeframe, to: :insights

  def permitted? = @permitted

  # The tiers of one price, as for a consumer: two prices would split the
  # same energy twice. The shares add up to 100 as shown.
  def tiers
    @tiers ||= begin
      rows = Price::TierEnergy.of_consumer(timeframe, :grid_import_power).rows || []
      sum = rows.sum(&:last)
      sum.positive? ? build_tiers(rows, sum) : []
    end
  end

  def segments = tiers.map { Ui::ShareBar::Component::Segment.new(value: it.percent, css: it.css) }

  def breakdown = @breakdown ||= GridCosts::Breakdown::Component.new(data:)

  # The costs in one row, without a base fee and a bonus to split off
  def costs? = insights.related_sensor_name.present?

  def rate
    return @rate if defined?(@rate)

    value = GridImport::Rate::Component.value_for(data:, timeframe:)
    @rate = (GridImport::Rate::Component.new(value:, timeframe:, variant: :sheet) if value)
  end

  private

  # The largest share takes the rest of the rounding, so a tiny one never
  # falls below zero
  def build_tiers(rows, sum)
    shares = rows.map { |_, energy| energy * 100 / sum }
    percents = RoundedSum.new(shares, rest: shares.index(shares.max), unit: :percent, precision: 0).parts
    names = rows.map(&:first)
    names.zip(percents, colors(names)).map { |name, percent, css| Tier.new(name: name || t('splitter.without_tiers'), percent: percent.to_i, css:) }
  end

  # The colors of the tariff form. Tier 1 comes last of the tiers (see
  # Price::TierEnergy), and the days without tiers have no color of a tier.
  def colors(names)
    rest = names.compact.size - 1
    names.each_with_index.map do |name, index|
      next OTHER_COLOR unless name

      Price::Tiers::Component::COLORS[index == rest ? 1 : index + 2] || OTHER_COLOR
    end
  end
end
