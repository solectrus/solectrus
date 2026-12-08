# Whether the chosen price sensor has prices for the period of the entry, as
# a badge (Ui::Badge) after the hint of the price sensor in the form: green
# for prices from the start to the end of the period, orange for a part of
# it, red for none of it, and gray for a period in the future, which is not
# checked, as its prices come later. A badge, so the gray one stands apart
# from the hint. The badge reads the first and the last price of the sensor
# alone, so it sees no gap within the period. A saved sensor that is no
# longer configured is red too and names its variable, which the save needs.
#
# The period runs from the date of the entry to the next entry of the name,
# or up to now. A period that the next entry ends names its last day, so the
# text does not read as up to now. The date and the sensor change in the form, so the
# controller judges the period there, from the first and the last price of
# each sensor (see Price::SensorCoverage).
#
#   = render Price::SensorStatus::Component.new(price:, coverage:)
class Price::SensorStatus::Component < ViewComponent::Base
  STATES = {
    covered: ['circle-check', :green],
    partial: ['triangle-exclamation', :orange],
    none: ['circle-exclamation', :red],
    future: ['hourglass-half', :gray],
    missing: ['circle-exclamation', :red],
  }.freeze
  private_constant :STATES

  def initialize(price:, coverage:)
    super()
    @price = price
    @coverage = coverage
  end

  attr_reader :price, :coverage

  def states = STATES

  # { number => { first:, last:, current:, from:, to: } }, with the dates of
  # the first and the last price as the text shows them
  def sensors
    coverage.transform_values do |c|
      c.to_h.merge(from: (l(c.first.to_date) if c.first), to: (l(c.last.to_date) if c.last))
    end
  end

  # [{ date:, end: }] of the other entries of the name, of which the next one
  # ends the period: its date, and the day before as the text shows it
  def starts
    Price.where(name: price.name).where.not(id: price.id).order(:starts_at).pluck(:starts_at).map do
      { date: it.iso8601, end: l(it.prev_day) }
    end
  end

  # { number => variable } of the price sensors that are not configured
  def variables
    (1..Sensor::Definitions::PriceSensorNumber::MAX).filter_map do |number|
      sensor = Price.price_sensor_of(price.name, number)
      [number, "INFLUX_SENSOR_#{sensor.upcase}"] unless Sensor::Config.configured?(sensor)
    end.to_h
  end

  def texts = %i[covered covered_until from until between none none_until future missing].index_with { t(".#{it}") }

  def today = Date.current.iso8601
end
