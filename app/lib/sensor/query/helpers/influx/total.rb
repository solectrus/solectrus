module Sensor
  module Query
    module Helpers
      module Influx
        # Calculates statistics for hourly timeframes (P1H-P99H) directly from InfluxDB
        # Supports DSL configuration with different aggregations per sensor
        #
        # Compatible with Sensor::Query::Sql DSL - accepts optional base_aggregation parameter
        #
        # Usage:
        #   # Simple sum for power sensors (integral calculation)
        #   query = Sensor::Query::Helpers::Influx::Total.new(Timeframe.new('P24H')) do |q|
        #     q.sum :house_power              # Short syntax
        #     q.sum :grid_import_power, :sum  # Explicit syntax (SQL DSL compatible)
        #   end
        #   data = query.call
        #   data.house_power  # => 15000.0 (Wh)
        #
        #   # Multiple sensors with different aggregations
        #   query = Sensor::Query::Helpers::Influx::Total.new(Timeframe.new('P24H')) do |q|
        #     q.sum :house_power      # Integral for power sensors
        #     q.avg :case_temp        # Average for temperature
        #     q.max :battery_soc      # Maximum for battery SOC
        #   end
        #   data = query.call
        #   data.house_power  # => 15000.0
        #   data.case_temp    # => 23.5
        #   data.battery_soc  # => 95.0
        class Total < Base
          include FinanceCalculation
          prepend PricePeriods

          def initialize(timeframe, &block)
            unless block
              raise ArgumentError, 'Block required for DSL configuration'
            end

            # Validate timeframe
            validate_hourly_timeframe!(timeframe)

            # Build DSL configuration using helper
            sensor_requests = build_dsl_configuration(&block)

            # Automatically resolve dependencies for calculated sensors
            sensor_requests = resolve_dependencies(sensor_requests)

            # Initialize parent with extracted sensor names
            sensor_names = sensor_requests.map(&:first)
            super(sensor_names, timeframe)

            # Store configuration
            @sensor_requests = sensor_requests
          end

          attr_reader :sensor_requests

          protected

          def create_data_instance(raw_data, timeframe)
            Sensor::Data::Single.new(raw_data[:payload], timeframe:)
          end

          private

          # Build DSL configuration from block
          def build_dsl_configuration(&)
            builder = Influx::DslBuilder.new
            yield(builder)
            builder.sensor_requests
          end

          # Automatically resolve dependencies for calculated sensors
          # Uses DependencyResolver to get all required sensors in correct order
          def resolve_dependencies(sensor_requests)
            sensor_names = sensor_requests.map(&:first)

            # Use DependencyResolver to get all sensors including dependencies
            resolver = Sensor::DependencyResolver.new(sensor_names, context: query_type)
            all_sensor_names = resolver.resolve

            # Build aggregation map from original requests
            # sensor_requests format: [sensor_name, aggregation, base_aggregation]
            aggregation_map = sensor_requests.to_h { |req| [req.first, req[1]] }
            base_aggregation_map = sensor_requests.to_h { |req| [req.first, req[2]] }

            # Map all sensors to requests with appropriate aggregations
            all_sensor_names.map do |sensor_name|
              aggregation = aggregation_map[sensor_name] || :sum
              base_aggregation = base_aggregation_map[sensor_name] || aggregation
              [sensor_name, aggregation, base_aggregation]
            end
          end

          def validate_hourly_timeframe!(timeframe)
            return if timeframe&.hours?

            raise ArgumentError,
                  'Timeframe must be an hourly timeframe (P1H-P99H)'
          end

          # Group sensor requests by base aggregation type for efficient Flux queries
          # Only include sensors that are stored in InfluxDB (not calculated)
          # Sensors with same base_aggregation can be queried together
          def group_requests_by_aggregation
            @sensor_requests
              .reject { |sensor_name, _, _| sensor_is_calculated?(sensor_name) }
              .group_by { |_, _, base_agg| base_agg }
          end

          def sensor_is_calculated?(sensor_name)
            Sensor::Config.measurement(sensor_name).nil?
          end

          def build_flux_query
            # Group sensors by their aggregation type
            grouped = group_requests_by_aggregation

            # Return empty result if no InfluxDB sensors requested
            return empty_flux_query if grouped.empty?

            # Build individual queries for each aggregation type
            queries =
              grouped.map do |aggregation, requests|
                build_aggregation_query(aggregation, requests)
              end

            # Combine all queries with union
            return queries.first if queries.size == 1

            query_definitions =
              queries.each_with_index.map { |query, i| "query#{i} = #{query}" }
            query_names = Array.new(queries.size) { |i| "query#{i}" }

            <<~FLUX
              #{query_definitions.join("\n\n")}

              union(tables: [#{query_names.join(', ')}])
                |> group()
            FLUX
          end

          def empty_flux_query
            # Return a query that returns no results
            <<~FLUX
              #{from_bucket}
                |> range(start: #{timeframe.beginning.iso8601})
                |> filter(fn: (r) => false)
            FLUX
          end

          def build_aggregation_query(aggregation, requests)
            sensor_names = requests.map(&:first)
            flux_function = aggregation_flux_function(aggregation)

            <<~FLUX
              #{from_bucket}
                |> #{range(start: timeframe.beginning, stop: timeframe.ending)}
                |> #{filter(selected_sensors: sensor_names)}
                |> #{flux_function}
                |> set(key: "aggregation", value: "#{aggregation}")
            FLUX
          end

          AGGREGATION_FUNCTIONS = {
            sum: 'integral(unit: 1h)',
            avg: 'mean()',
            min: 'min()',
            max: 'max()',
          }.freeze
          private_constant :AGGREGATION_FUNCTIONS

          def aggregation_flux_function(aggregation)
            AGGREGATION_FUNCTIONS[aggregation]
          end

          # The energy of tier 2 and up of the prices with tiers in the
          # timeframe, by the aggregation of each tier, for the sensors that
          # the finance sensors read (see FinanceCalculation#tiered_value).
          # Tier 1 of each price is the rest of the total. The segments
          # around the boundaries of the tiers are split exactly (see
          # RangeIntegrals), so no part of them falls to tier 1 alone.
          # It needs nothing of the main query, so it runs beside it. Over a
          # change of the prices, each period reads its own (see PricePeriods).
          def fetch_raw_data
            @tier_energy = Concurrent::Future.execute { fetch_tier_energy } if tariff && finance_sensors.any? && price_periods.one?
            @quarter_shapes = Concurrent::Future.execute { fetch_quarter_shapes } if dynamic_timeframe?
            super
          end

          def tier_energy = @tier_energy&.value!

          def quarter_shapes = @quarter_shapes&.value!

          # Whether a price of the finance sensors is dynamic on a day of the
          # timeframe (see FinanceCalculation#dynamic_value)
          def dynamic_timeframe?
            return false unless tariff && finance_sensors.any?

            names = finance_sensors.flat_map(&:required_prices).uniq
            tariff.dynamic_within?(names, (timeframe.beginning.to_date..stop.to_date).to_a)
          end

          # The 15-minute means of the sensors that the finance sensors read
          def fetch_quarter_shapes
            names = finance_sensors.flat_map { dependencies_of(it) }.uniq.select { Sensor::Registry[it].unit == :watt }
            QuarterShapes.new(names, [[timeframe.beginning, stop]]).call
          end

          # The end of the timeframe, but not after now
          def stop = [timeframe.ending, Time.current].min

          def fetch_tier_energy
            ranges = tariff.stored_ranges(timeframe.beginning, stop)
            return if ranges.empty?

            RangeIntegrals
              .new(tier_sensor_names, ranges, within: timeframe.beginning..stop)
              .call
              .transform_values { Sensor::SummaryTiers.without_excluded(it) }
              .presence
          end

          # The power sensors of InfluxDB that the finance sensors with the
          # electricity price read, with the consumers excluded from the house
          def tier_sensor_names
            names = finance_sensors.select { it.needs_price?(:electricity) }.flat_map { dependencies_of(it) }.uniq.select { Sensor::Registry[it].unit == :watt && !sensor_is_calculated?(it) }
            names | Sensor::SummaryTiers.excluded_sensor_names(names)
          end

          def parse_flux_result(flux_result)
            result = {}

            flux_result.each do |record|
              sensors_by_measurement_and_field(record['_measurement'], record['_field']).each do |sensor|
                result[sensor] = record['_value']
              end
            end

            result
          end
        end
      end
    end
  end
end
