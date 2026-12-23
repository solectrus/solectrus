module Sensor
  module Query
    module Helpers
      module Influx
        # Calculates energy integrals (Wh values) directly from InfluxDB
        # Used for: Summarizer job and "hours" timeframes
        class Integral < Base
          protected

          def create_data_instance(raw_data, timeframe)
            Sensor::Data::Single.new(raw_data[:payload], timeframe:)
          end

          def build_flux_query
            <<~FLUX
              #{from_bucket}
              |> #{range(start: timeframe.beginning, stop: timeframe.ending)}
              |> #{filter}
              |> integral(unit: 1h)
            FLUX
          end

          private

          # The daily summaries hold the values also without the permission (see
          # Sensor::Config#sensors_for_build)
          def check_policy? = false

          def parse_flux_result(flux_result)
            result = {}

            flux_result.each do |record|
              # Integral values are single energy values in Wh
              sensors_by_measurement_and_field(record['_measurement'], record['_field']).each do |sensor|
                result[sensor] = record['_value']
              end
            end

            result
          end

          def validate_timeframe!
            return unless timeframe.now?

            raise ArgumentError, 'Timeframe must have a beginning and ending'
          end

          def validate_sensor_names!
            sensor_names.each do |sensor_name|
              next if Sensor::Registry[sensor_name].unit == :watt

              raise ArgumentError,
                    "Invalid sensor name: #{sensor_name}. Only sensors with unit :watt allowed."
            end
          end
        end
      end
    end
  end
end
