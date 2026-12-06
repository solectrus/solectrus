module Sensor
  module Query
    module Helpers
      module Influx
        # The money of an hourly timeframe that covers a change of the prices:
        # a new price entry, or the amounts of another month. Prices change at
        # midnight, so the timeframe splits into periods of whole or partial
        # days with one set of prices each. Each period reads the energy of
        # its sensors and of its tiers in one program of RangeIntegrals, with
        # the edges split exactly. The calculation of the query then runs once
        # for each period with its prices (see FinanceCalculation#priced_range),
        # and each money sensor is the sum of its periods.
        #
        # A timeframe within one set of prices, the common case, reads and
        # calculates nothing more. Influx::Total prepends it.
        module PricePeriods
          # A part of the timeframe with one set of prices. It answers like a
          # timeframe (see FinanceCalculation#priced_range).
          Period = ::Data.define(:beginning, :ending) do
            def date = beginning.to_date
          end
          private_constant :Period

          def call(additional_attributes = {})
            super.tap { reprice(it) if price_periods.many? }
          end

          private

          # The payload before the calculation, which writes into it
          def fetch_raw_data
            super.tap { @payload = it[:payload].dup }
          end

          def priced_range = @period || super

          def tier_energy = @period ? @period_tier_energy : super

          def reprice(data)
            energy = period_energy
            parts = price_periods.each_with_index.map { |period, index| calculate_period(period, index, energy) }

            required_sensor_names.select { Sensor::Registry[it].unit == :money }.each do |name|
              values = parts.filter_map { it.raw_data[name] }
              data.store_sensor_value(name, values.sum) if values.any?
            end
          ensure
            @period = nil
          end

          # The data of one period: its energy in place of the energy of the
          # timeframe, calculated with its prices
          def calculate_period(period, index, energy)
            @period = period
            @period_tier_energy = energy.filter_map do |(key, aggregation), values|
              [aggregation, Sensor::SummaryTiers.without_excluded(values)] if key == index && aggregation != :sum
            end.to_h.presence

            payload = @payload.merge(energy.fetch([index, :sum], {}).slice(*@payload.keys))
            Sensor::Data::Single.new(payload, timeframe:).tap do |part|
              ensure_sensor_accessors(part)
              process_calculated_sensors(part)
            end
          end

          # { [period index, :sum or aggregation] => { sensor_name => Wh } }
          def period_energy
            ranges = {}
            price_periods.each_with_index do |period, index|
              ranges[[index, :sum]] = [[period.beginning, period.ending]]
              tariff&.stored_ranges(period.beginning, period.ending)&.each { |aggregation, list| ranges[[index, aggregation]] = list }
            end

            names = sum_sensor_names | (tariff ? tier_sensor_names : [])
            RangeIntegrals.new(names, ranges, within: price_periods.first.beginning..price_periods.last.ending).call
          end

          def sum_sensor_names
            sensor_requests.filter_map { |name, _, base_aggregation| name if base_aggregation == :sum && !sensor_is_calculated?(name) }
          end

          # The timeframe split at each midnight where the prices change
          def price_periods
            @price_periods ||= begin
              from = timeframe.beginning
              stop = [timeframe.ending, Time.current].min
              days = finance_sensors.any? ? (from.to_date..stop.to_date) : []
              cuts = days.each_cons(2).filter_map { |day, next_day| next_day.in_time_zone if price_key(day) != price_key(next_day) }.select { it < stop }
              [from, *cuts].zip([*cuts, stop]).map { Period.new(*it) }
            end
          end

          # The prices of a day: the amounts of the prices that the finance
          # sensors read, with the tiers of the tariff and its dynamic prices
          def price_key(date)
            [fixed_prices_on(date), tariff&.tier_amounts(date), tariff&.spot_terms_on(date)]
          end
        end
      end
    end
  end
end
