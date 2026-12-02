module Sensor
  module Query
    module Helpers
      module Influx
        # HousePower#calculate subtracts nothing for an empty bucket of an
        # excluded consumer, although house_power still holds its power. A
        # source that writes only on change leaves most short buckets empty
        # while the consumer runs, so house_power jumps back up between its
        # samples. Holding the last value up to HOLD fills these buckets
        # before the calculation, so house_power and the consumer agree.
        #
        # The query starts HOLD before the window, so a sample from there can
        # fill the first buckets. These earlier buckets go again afterwards.
        module ExcludedConsumerHold
          # Covers a source that repeats its value every 5 minutes, like the
          # Home Assistant integration.
          HOLD = 6.minutes
          private_constant :HOLD

          private

          def query_beginning
            hold_excluded? ? @timeframe.beginning - HOLD : @timeframe.beginning
          end

          def hold_excluded_values(raw_data)
            return unless hold_excluded?

            excluded_sensor_names.each do |name|
              values = raw_data.fetch([name, :avg, :avg], nil)
              hold_values(values) if values
            end

            raw_data.each_value { |values| values.reject! { |time, _| time <= @timeframe.beginning } }
          end

          # Mean values on Time keys, as Series delivers them for charts
          def hold_excluded?
            @aggregation == :avg && @timestamp_method == :to_time && excluded_sensor_names.any?
          end

          def excluded_sensor_names
            @excluded_sensor_names ||= Sensor::Config.house_power_excluded_sensors.map(&:name) & available_sensors
          end

          # Buckets that start after now stay empty
          def hold_values(values)
            last_time = last_value = nil

            values.keys.sort.each do |time|
              break if time - @interval >= Time.current

              if values[time]
                last_time = time
                last_value = values[time]
              elsif last_value && time - last_time <= HOLD
                values[time] = last_value
              end
            end
          end
        end
      end
    end
  end
end
