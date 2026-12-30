module Sensor
  module Query
    module Helpers
      module Influx
        # FinanceBase sensors (grid_costs, savings, ...) carry no calculate
        # block: they turn power into money using the prices valid for the
        # timeframe, so the generic Ruby calculation in Sensor::Query::Base
        # skips them.
        #
        # Both the hourly totals and the chart series need those values per data
        # point, so the calculation lives here -- included by the queries rather
        # than re-implemented by every finance chart.
        #
        # With a tariff of tiers (#6250), each kWh costs the amount of its tier,
        # with the difference of the tier of the grid fee (see PriceTiers). A
        # point of a chart gets the prices of its date and the amount of its
        # bucket (see #point_time). The hourly totals split the timeframe at
        # the tier boundaries and price each tier on its own (see
        # #tier_energy). A timeframe over a change of the prices is priced in
        # parts (see #priced_range and Influx::PricePeriods).
        #
        # A dynamic price (see PriceDynamic) has an amount for each quarter
        # hour. A point of a chart gets the amount of its bucket, the mean of
        # the amounts of its quarter hours if the bucket is longer (see
        # #point_amount). The hourly totals calculate the sensor for each
        # quarter hour at its amounts, with the energy of the quarter hour from
        # its 15-minute mean (see #dynamic_value).
        module FinanceCalculation
          protected

          # FinanceBase sensors need a Ruby calculation even though they have no
          # calculate block.
          def should_calculate_sensor?(sensor_name)
            super || finance_sensor?(Sensor::Registry[sensor_name])
          end

          # Only sensors without a calculate block need the price-based
          # calculation; total_costs is a FinanceBase sensor that carries one
          # and is summed from its dependencies like any other -- base fee
          # included, because grid_costs, which it sums, already contains it.
          def calculated_value(sensor, dependency_values, sensor_names_with_data)
            return super if sensor.calculated?
            return base_fee_credit(sensor.name) if BaseFee::CREDITS.include?(sensor.name)

            value = dynamic_value(sensor, dependency_values) || tiered_value(sensor, dependency_values) || sensor.calculate_with_prices(**dependency_values, prices:)
            sensor.with_base_fee(value, base_fee)
          end

          private

          # The base fee that belongs to a single data point. Read from the
          # declarations alone, like #prices: a query whose sensors carry no
          # fee - a feed-in chart, say - never touches the price table for it.
          def base_fee
            (@base_fee ||= {})[priced_range] ||=
              finance_sensors.any?(&:carries_base_fee?) ? base_fee_for(priced_range) : 0
          end

          # The amount of a credit that belongs to a single data point, which its
          # base fee is already lower by (see BaseFee::CREDITS)
          def base_fee_credit(name)
            (@base_fee_credits ||= {})[[name, priced_range]] ||= base_fee_credit_for(name, priced_range)
          end

          # The time range whose prices apply: the timeframe, or a part of it
          # between two changes of the prices (see Influx::Total). It answers
          # #beginning, #ending and #date like a timeframe.
          def priced_range = timeframe

          # The fee in the unit of the values the query hands to the sensors.
          # This one integrates power into energy for the whole timeframe, so
          # the fee is the amount for that timeframe; Series works on power and
          # overrides with a rate.
          def base_fee_for(timeframe)
            BaseFee.for(timeframe)
          end

          # In the unit of the fee as well
          def base_fee_credit_for(name, timeframe)
            BaseFee.new(timeframe).credit(name)
          end

          # Loaded once per date, and only the price types the involved
          # sensors actually declare: a pure grid_costs query has no business
          # reading the feed-in price. A point of a chart takes the prices of
          # its date, with the amount of its bucket: the mean of the quarter hours of
          # a dynamic price, the amount of the tier of its time otherwise (see
          # Price::Schedule#mean_price).
          def prices
            time = point_time
            return fixed_prices unless time

            (@point_prices ||= {})[time] ||= begin
              fixed = fixed_prices_on(time.to_date)
              tariff ? fixed.to_h { |name, _| [name, tariff.mean_price(name, time - point_offset, time + point_offset)] } : fixed
            end
          end

          def fixed_prices = fixed_prices_on(priced_range.date.to_date)

          def fixed_prices_on(date)
            (@fixed_prices ||= {})[date] ||=
              finance_sensors
                .flat_map(&:required_prices)
                .uniq
                .index_with { |name| Price.at(name:, date:) }
          end

          # The time whose prices apply to the current point of a series, nil
          # for a single value or a point of a whole day (see
          # Sensor::Query::Base)
          def point_time
            return unless @point_time.is_a?(Time)

            @point_time - point_offset
          end

          def point_offset = 0

          # { aggregation => { sensor_name => Wh } } of tier 2 and up of the
          # prices with tiers in the timeframe (see Price::Schedule#stored_ranges),
          # nil for a single price. Influx::Total overrides it.
          def tier_energy = nil

          # The tariff with its tiers and its dynamic prices, nil while no
          # price has tiers and none is dynamic
          def tariff
            return @tariff if defined?(@tariff)

            @tariff = (Price::Schedule.new if Price.tiers_in_use? || Price.dynamic_in_use?)
          end

          # The Influx::QuarterShapes of the timeframe while a price is dynamic in
          # it, nil otherwise. Influx::Total overrides it.
          def quarter_shapes = nil

          # The sum of the sensor for each quarter hour of the priced range at the
          # amounts of that quarter hour, while a price of the sensor is dynamic
          # there. The energy of each dependency spreads over the quarter hours by
          # its shape (see Price::QuarterMoney). Nil without a dynamic price, and if
          # a quarter hour has no value, like one without an amount.
          def dynamic_value(sensor, dependency_values)
            shapes = quarter_shapes
            return unless shapes

            from = priced_range.beginning
            to = [priced_range.ending, Time.current].min
            dates = (from.in_time_zone.to_date..(to - 1).in_time_zone.to_date).to_a
            return unless tariff.dynamic_within?(sensor.required_prices, dates)

            money = shapes.split(dependency_values, from, to).map { |quarter, values| sensor.calculate_with_prices(**values, prices: sensor.required_prices.index_with { tariff.billed_price_at(it, Time.zone.at(quarter)) }) }
            money.sum(0.0) if money.none?(&:nil?)
          end

          # The sum of the money of each tier, every tier at its amount. Tier 1
          # of the electricity price is the total minus its tier 2 and up. A tier
          # of the grid fee adds the difference of its amount to its tier 1 (see
          # FinanceBase.electricity_cost). Nil without tiers, and for a sensor
          # without the electricity price, whose value the tiers do not change,
          # like the daily sums (see FinanceBase#electricity_cost_sql).
          def tiered_value(sensor, dependency_values)
            return unless sensor.needs_price?(:electricity)

            tiers = tier_energy
            return if tiers.blank?

            # The date of an hourly timeframe is a time. A Date compares with
            # a time at midnight UTC, so the local date names the price.
            amounts = tariff.tier_amounts(priced_range.date.to_date).transform_values { it || [] }
            electricity, grid_fee = tiers.partition { |aggregation, _| price_of(aggregation).first == :electricity }.map(&:to_h)
            parts = electricity_parts(sensor, electricity, dependency_values, amounts[:electricity]) +
                    grid_fee_parts(sensor, grid_fee, dependency_values, amounts)
            parts.sum if parts.any?
          end

          # The money of each tier of the electricity price
          def electricity_parts(sensor, tiers, dependency_values, amounts)
            tier_values(tiers, dependency_values).filter_map do |aggregation, values|
              tier = aggregation == :rest ? 1 : price_of(aggregation).last
              sensor.calculate_with_prices(**values, prices: fixed_prices.merge(electricity: amounts[tier - 1] || amounts.first))
            end
          end

          # The money that each tier of the grid fee adds: its energy at the
          # electricity price with the difference of the tier, minus the same
          # energy at the electricity price alone
          def grid_fee_parts(sensor, tiers, dependency_values, amounts)
            base = amounts[:electricity].first
            grid_fee = amounts[:grid_fee]
            return [] unless base && grid_fee.first

            tiers.filter_map do |aggregation, energy|
              amount = grid_fee[price_of(aggregation).last - 1]
              next unless amount

              values = values_of_tier(energy, dependency_values)
              with = sensor.calculate_with_prices(**values, prices: fixed_prices.merge(electricity: base + amount - grid_fee.first))
              without = sensor.calculate_with_prices(**values, prices: fixed_prices.merge(electricity: base))
              with - without if with && without
            end
          end

          # [name, tier] of the aggregation of a stored tier
          def price_of(aggregation) = Sensor::SummaryTiers::STORED_TIERS.key(aggregation)

          # The dependency values of each tier of the electricity price: the
          # energy of the tier for a sensor with tier values, the whole value
          # for tier 1 otherwise. Tier 1 has the key :rest.
          def tier_values(tiers, dependency_values)
            first = dependency_values.to_h do |name, value|
              [name, value && (value - tiers.values.sum { it[name] || 0 })]
            end

            { rest: first, **tiers.transform_values { values_of_tier(it, dependency_values) } }
          end

          def values_of_tier(energy, dependency_values)
            dependency_values.to_h { |name, value| [name, value && (energy[name] || 0)] }
          end

          def finance_sensors
            required_sensor_names.filter_map do |name|
              sensor = Sensor::Registry[name]
              sensor if finance_sensor?(sensor)
            end
          end

          def finance_sensor?(sensor)
            sensor.is_a?(Sensor::Definitions::FinanceBase)
          end
        end
      end
    end
  end
end
