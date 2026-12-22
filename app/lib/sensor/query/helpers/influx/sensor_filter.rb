module Sensor
  module Query
    module Helpers
      module Influx
        # The selection of sensors in a Flux program, and the way back from a
        # row to its sensor (see Base, DailyCurves, DailyDiffs and
        # ChargingSession::Detection)
        module SensorFilter
          # The Flux predicate that selects the given sensors, with the fields
          # of a measurement grouped. A sensor that declares its readings (see the
          # DSL `readings`) selects them alone, so a placeholder of the source
          # reaches no last() and no mean.
          def self.predicate(sensor_names)
            grouped =
              sensor_names.each_with_object(Hash.new { |h, k| h[k] = [] }) do |name, result|
                measurement = Sensor::Config.measurement(name)
                field = Sensor::Config.field(name)
                result[measurement] << condition(name, field) if measurement && field
              end

            return '(r) => false' if grouped.empty?

            conditions =
              grouped.map do |measurement, fields|
                %(r["_measurement"] == "#{measurement}" and (#{fields.join(' or ')}))
              end

            "(r) => #{conditions.join(' or ')}"
          end

          def self.condition(name, field)
            above, up_to = Sensor::Registry[name].reading_bounds
            parts = [
              %(r["_field"] == "#{field}"),
              (%(r["_value"] > #{above}) if above),
              (%(r["_value"] <= #{up_to}) if up_to),
            ].compact
            parts.one? ? parts.first : "(#{parts.join(' and ')})"
          end
          private_class_method :condition

          # { [measurement, field] => [sensor_name, ...] }, to find the sensors
          # of a row. Two sensors can read the same field.
          def self.lookup(sensor_names)
            sensor_names.group_by { [Sensor::Config.measurement(it), Sensor::Config.field(it)] }.tap { it.default = [].freeze }
          end
        end
      end
    end
  end
end
