module Sensor
  # The money of a day with a dynamic price (see PriceDynamic). A dynamic
  # day has 96 amounts, so the summary cannot store the energy per amount, as
  # it does for the price tiers (see Sensor::SummaryTiers). The build
  # calculates the money of each sensor whose energy the dynamic price
  # applies to, and the summary stores it as an aggregation of its own:
  # sum_dynamic for the electricity price, sum_feed_in_dynamic for the
  # feed-in price.
  #
  # The money is the energy of each quarter hour times its amount (see
  # Price::QuarterMoney), in the unit of the energy times the amount: Wh times
  # money per kWh. So the formula of the finance sensors divides by 1000, as
  # it does for the energy (see Sensor::Definitions::FinanceBase).
  #
  # The money comes from the corrected daily sum of each sensor. The
  # 15-minute means give the shape of the day alone (see
  # Sensor::Query::Helpers::Influx::QuarterShapes).
  #
  # A quarter hour without an amount takes the mean of its day (see
  # Price::SpotPrices#billed). A day without any amount gets no money, and
  # the build does not try again. A later build of the day picks up amounts
  # that came later.
  class SummaryDynamic
    # The aggregation of the money of each price that can be dynamic
    AGGREGATIONS = { electricity: :sum_dynamic, feed_in: :sum_feed_in_dynamic }.freeze
    public_constant :AGGREGATIONS

    # Whether the aggregation holds the money of a dynamic price
    def self.aggregation?(aggregation) = AGGREGATIONS.value?(aggregation.to_sym)

    # The aggregations of the prices with a dynamic entry. The build and the
    # queries read these alone, so a fixed tariff keeps its queries.
    def self.in_use
      AGGREGATIONS.select { |name, _| Price.dynamic_in_use?(name) }
    end

    # The sensors whose money the summary stores for a price: the ones that
    # the finance sensors price with it (see
    # Sensor::Definitions::FinanceBase#electricity_sensors and
    # #feed_in_sensors)
    def self.sensor_names(name)
      name.to_sym == :electricity ? Sensor::SummaryBuilder.tier_sensor_names : Sensor::SummaryBuilder.feed_in_sensor_names
    end

    # [[field, aggregation], ...] of the money that a query with the prices
    # and the fields reads. Only while a price is dynamic somewhere, so the
    # queries of a fixed tariff stay as they were.
    def self.columns(prices, fields)
      in_use.slice(*prices).flat_map do |name, aggregation|
        (fields.to_a & sensor_names(name)).map { [it, aggregation] }
      end
    end

    # `dates` of the build, `schedule` the Price::Schedule. The names of the
    # dynamic prices of each day come from the schedule.
    def initialize(dates, schedule:)
      @spot_prices = schedule.spot_prices
      @plans = schedule.dynamic_plans(dates)
      @shapes = Concurrent::Delay.new { fetch }
    end

    # { Date => [name, ...] } of the days with a dynamic price
    attr_reader :plans

    # Starts the queries in the background, beside the other queries of the
    # build
    def start
      Concurrent::Future.execute { @shapes.value! } if plans.any?
      self
    end

    # { [sensor_name, aggregation] => money } of a day from its corrected
    # daily sums ({ [sensor_name, :sum] => Wh }). While a price is dynamic,
    # a day without it gets nil for each of its values, which removes the
    # values of an earlier build (see Sensor::Summarizer::Writer). Today ends
    # now, so its current quarter hour weighs only its minutes so far, as in
    # the hourly totals.
    def values(date, sums)
      result = self.class.in_use.flat_map { |name, aggregation| self.class.sensor_names(name).map { [it, aggregation] } }.index_with(nil)
      names = plans[date]
      return result unless names

      shapes = @shapes.value!
      from = date.in_time_zone
      to = [date.next_day.in_time_zone, Time.current].min
      names.each do |name|
        aggregation = AGGREGATIONS[name.to_sym]
        amounts = spot_prices.billed(name, date)
        self.class.sensor_names(name).each do |sensor_name|
          result[[sensor_name, aggregation]] = shapes.money(sensor_name, sums[[sensor_name, :sum]], from, to) { amounts[it] }
        end
      end
      result
    end

    private

    attr_reader :spot_prices

    # The shapes of the sensors of the dynamic prices of the days, and their
    # amounts
    def fetch
      names = plans.values.flatten.uniq
      spot_prices.preload(names, plans.keys)

      sensor_names = names.flat_map { self.class.sensor_names(it) }.uniq
      ranges = Sensor::Query::Helpers::Influx::FluxProgram.day_ranges(plans.keys)
      Sensor::Query::Helpers::Influx::QuarterShapes.new(sensor_names, ranges).call
    end
  end
end
