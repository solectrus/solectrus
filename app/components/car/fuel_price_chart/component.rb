# The prices of a fuel in a timeframe, as a stepped line in a modal: the
# weekly prices of the fuel of the combustion car (see
# Cars::FuelPricesController), and the prices of the fuel of the fossil
# heating that the heat pump compares with (see
# Heatpump::SavingsController#fuel_prices). A single line marks its lowest
# and its highest price, like the temperature of the outlook. With more
# lines, the marks would cover each other, so the lowest and the highest
# price of all stand above the chart. The modal shows no average: the
# comparison weighs the prices by the distance or the heat, and a plain
# average beside it would confuse. The axis shows the timeframe, so the
# modal does not name it.
class Car::FuelPriceChart::Component < ViewComponent::Base
  include Car::ComparisonFormat

  # The decimals of a price, of the currency or of its subunit, above the
  # chart and in its marks, axis and tooltip
  PRECISION = 2
  private_constant :PRECISION

  # The title of the modal names the fuel if each car has the same
  def self.title(comparison)
    fuel_types = comparison.cars.map(&:fuel_type).uniq
    I18n.t(fuel_types.one? ? "car_comparison.fuel_prices_of.#{fuel_types.sole}" : 'car_comparison.fuel_prices')
  end

  # The chart of the fuels of the cars of a comparison (see Car::Comparison)
  def self.for(comparison)
    lines = comparison.fuel_series.transform_keys { Car.human_enum_name(:fuel_type, it) }
    new(lines:, extremes: comparison.fuel_price_extremes, days: comparison.dates.count)
  end

  # `lines` are { label => [[date, price], ...] }, a line for each fuel.
  # `extremes` are the lowest and the highest price, each [date, price],
  # nil without a price. `days` is the length of the timeframe, which
  # chooses the format of the dates. A price has `unit` after it. With a
  # `subunit` like "ct", the prices in the currency show in that hundredth
  # part of it, like the price of gas. The subunit comes first, because
  # the prices depend on it.
  def initialize(lines:, extremes:, days:, unit: 'l', subunit: nil)
    super()
    @subunit = subunit
    @lines = lines.transform_values { shown(it) }
    @extremes = (shown(extremes) if extremes)
    @days = days
    @unit = unit
  end

  attr_reader :unit, :subunit

  # [[label, value, date], ...]: the lowest and the highest price above the
  # chart, each with the date of its week or month. If the chart marks them,
  # they are for a screen reader alone, which reads no chart. Up to a
  # quarter has the day, a longer timeframe the month. Two prices that look
  # the same stand as one (see Car::ComparisonFormat#shown_prices).
  def figures
    return [] unless @extremes

    lowest, highest = @extremes
    return [[t('.price'), price(lowest.last), nil]] if one_price?

    { lowest:, highest: }.map { |key, (date, value)| [t(".#{key}"), price(value), l(date, format: t(@days > 92 ? '.month_format' : '.day_format'))] }
  end

  def chart_data
    { lines: @lines.map { |label, points| { label:, points: points.map { |date, value| { x: date.iso8601, y: value } } } }, marks: marks? }
  end

  private

  # Whether the line marks its lowest and its highest price: a single line
  # with two prices that look different
  def marks? = @extremes.present? && @lines.one? && !one_price?

  def one_price?
    lowest, highest = @extremes
    shown_prices(lowest.last, highest.last, precision: PRECISION).one?
  end

  # [[date, price], ...] in the unit that shows
  def shown(points) = subunit ? points.map { |date, price| [date, Currency.to_subunit(price)] } : points

  def price(value)
    amount = subunit ? "#{helpers.number_with_precision(value, precision: PRECISION)} #{subunit}" : currency(value, precision: PRECISION)
    "#{amount}/#{unit}"
  end
end
