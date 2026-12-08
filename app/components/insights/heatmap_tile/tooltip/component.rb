class Insights::HeatmapTile::Tooltip::Component < ViewComponent::Base
  # The two parts of a grid balance. Each part takes the label of the sensor
  # that shows the same direction. Its color follows its sign in the balance,
  # so costs at a negative price show as a credit.
  GRID_FIELDS = {
    grid_revenue: :grid_export_power,
    grid_costs: :grid_import_power,
  }.freeze
  private_constant :GRID_FIELDS

  def initialize(value:, sensor:, date:, date_format: :default)
    super()
    @value = value
    @sensor = sensor
    @date = date
    @date_format = date_format
  end

  attr_reader :value, :sensor, :date, :date_format

  private

  def grid_power?
    sensor.name == :grid_power
  end

  def grid_balance
    grid_amounts.sum
  end

  # Revenue, costs and their balance share one rounding, so they visibly add
  # up. The costs come first and keep their value, as in the other tooltips,
  # and the revenue takes the rest.
  def grid_amounts
    @grid_amounts ||=
      RoundedSum.new(
        [value[:grid_costs] && -value[:grid_costs], value[:grid_revenue]],
        unit: :money,
      )
  end

  def grid_amount(field)
    field == :grid_costs ? grid_amounts.parts.first : grid_amounts.parts.last
  end
end
