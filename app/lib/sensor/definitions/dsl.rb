module Sensor
  module Definitions
    module Dsl # rubocop:disable Metrics/ModuleLength
      extend ActiveSupport::Concern

      META_DATA = Hash.new { |hash, key| hash[key] = {} }
      private_constant :META_DATA

      COLOR_DSL = Hash.new { |hash, key| hash[key] = Sensor::Definitions::Colors.new(META_DATA[key]) }
      private_constant :COLOR_DSL

      class_methods do # rubocop:disable Metrics/BlockLength
        def meta_data
          META_DATA[self]
        end

        def inherited_meta_data(key)
          ancestors.each do |ancestor|
            next unless ancestor.respond_to?(:meta_data)

            data = ancestor.meta_data
            return data[key] if data.key?(key)
          end

          nil
        end

        # Simple getters with nil default
        %i[unit value_range].each do |attr|
          define_method(attr) { meta_data[attr] }
        end

        # Boolean getters with false default
        %i[trendable more_is_better neutral].each do |attr|
          define_method(attr) { meta_data.fetch(attr, false) }
        end

        # Trend aggregation getter with :sum default
        def trend_aggregation
          meta_data.fetch(:trend_aggregation, :sum)
        end

        def value(**options)
          handle_value_range(options)

          %i[unit category nameable].each do |attr|
            meta_data[attr] = options[attr] unless options[attr].nil?
          end
        end

        # +state+ marks a sensor whose value holds until its next reading, at
        # any age, like the state of charge of a car. Some sources send only
        # a change, for example TeslaMate. So the latest value of a state
        # never goes stale (see Sensor::Query::Latest::MAX_AGE), and a chart
        # holds it between two readings.
        def state
          meta_data[:state] = true
        end

        def state?
          inherited_meta_data(:state) || false
        end

        # +readings+ states which values of InfluxDB are a reading at all: above
        # one bound and, if given, up to the other. Some sources send a placeholder while
        # they have no value, like 0 for the state of charge of a car that is
        # offline. Each query leaves such a value out before it aggregates
        # (see Sensor::Query::Helpers::Influx::SensorFilter), while `range:`
        # would only clamp it.
        def readings(above:, up_to: nil)
          meta_data[:reading_bounds] = [above, up_to]
        end

        def reading_bounds
          inherited_meta_data(:reading_bounds)
        end

        def color(background: nil, text: nil, border: nil, &)
          color_dsl.color(background:, text:, border:, &)
        end

        def gradient(from: nil, to: nil, start: nil, stop: nil, stops: nil)
          color_dsl.gradient(from:, to:, start:, stop:, stops:)
        end

        def icon(static_icon = nil, &)
          getter_or_setter(:icon, static_icon, &)
        end

        def permitted(value = nil, &)
          getter_or_setter(:permitted, value, default: true, &)
        end

        # A calculate block states the arithmetic. `range:` states what its
        # result may be. Both were declared side by side while only the block
        # was enforced, so every sensor whose arithmetic can leave the range
        # had to repeat the bound by hand - and a sensor that forgot published
        # a value it declares impossible. house_power_pv did: it subtracted its
        # grid half from its base sensor and reported a negative solar share.
        #
        # The result now passes through #clamp_value, so a declared range holds
        # for every sensor and needs saying once. Sensors without one are
        # untouched, and so is a nil or non-numeric result.
        #
        # The block still becomes a method of its own rather than a lambda
        # called from here: define_method is what gives its `return unless ...`
        # guards method semantics, and its keyword parameters are what raise on
        # a missing dependency instead of silently binding nil.
        def calculate(&)
          return meta_data[:calculate_block] unless block_given?

          meta_data[:calculate_block] = proc(&)

          define_method(:calculate_unclamped, &)
          private :calculate_unclamped

          define_method(:calculate) do |**kwargs|
            clamp_value(calculate_unclamped(**kwargs))
          end
        end

        # A chart of its own. `entries:` names the sensors a page offers
        # instead of this one: a combined chart like grid_power is picked as
        # its import half or its export half, and the URL carries that name.
        def chart(entries: nil, &block)
          raise ArgumentError, 'chart requires a block' unless block

          meta_data[:chart] = { block:, entries: }
        end

        # A sensor that exists only to drive a chart. It has no scalar value of
        # its own - the chart composes what it shows from other sensors - so
        # every reading of it is null, in every timeframe, forever.
        #
        # Declared rather than inferred, because the two ways it used to be
        # inferred both got it wrong. Guessing from an empty dependency list
        # missed heatpump_cop_scatter, which depends on three sensors and still
        # has no value of its own; guessing from `calculate { nil }` would read
        # an implementation detail as an intent. A consumer that has to tell a
        # user "there is nothing to ask here" needs the intent.
        def chart_only
          meta_data[:chart_only] = true

          # No inputs can produce a value for it, but it still has to answer
          # #calculate like any other derived sensor.
          calculate { |**| nil }
        end

        # The home pages that offer a chart of this sensor, in the order a
        # link prefers them: house_power is a system total on the power
        # balance and the subject of the house page, so a link goes to the
        # balance. A sensor without a declaration is on no page.
        #
        # A block states pages that depend on the settings. It runs on the
        # sensor and returns the same list.
        def home_pages(*keys, &block)
          meta_data[:home_pages] = block || keys
        end

        # A sensor that only the admin sees, because it holds personal data,
        # like the location of a car: a visitor gets no value of it, and the MCP server does
        # not offer it.
        def admin_only
          meta_data[:admin_only] = true
        end

        # A sensor of a sponsor feature. The name must be one of the policy,
        # but the sensor reads the grant itself (see Sensor::Config#granted?).
        def requires_permission(permission)
          raise ArgumentError, "Unknown sponsor feature: #{permission}" unless ApplicationPolicy.feature?(permission)

          meta_data[:permitted] = ->(*) { Sensor::Config.granted? }
        end

        # A `neutral` trend has no better or worse, like the distance, which
        # follows the need. Its change shows without a color, and its years
        # have no best one.
        #
        # A `weight` makes an average count each day by the sum of another
        # sensor that the summaries store, like the outdoor temperature by
        # the heat of the heat pump (see Sql::DslBuilder#trend).
        def trend(more_is_better: false, neutral: false, aggregation: :sum, weight: nil)
          raise ArgumentError, 'A weight needs the aggregation :avg' if weight && aggregation != :avg

          meta_data[:trendable] = true
          meta_data[:more_is_better] = more_is_better
          meta_data[:neutral] = neutral
          meta_data[:trend_aggregation] = aggregation
          meta_data[:trend_weight] = weight
        end

        # The sensor whose sum weights each day of the trend, nil for none
        def trend_weight
          meta_data[:trend_weight]
        end

        # Aggregations
        #
        # +top10+ enables the ranking. Whether it drops the periods its range
        # cuts into is not configured here: it follows from the aggregation
        # and from the sort direction, and Sensor::Query::Ranking decides it.
        #
        # +meter+ marks a meter, like an odometer, that is read far less
        # often than once a day. Its daily :sum is the increase of the
        # reading, from the last reading before each day boundary (see
        # Sensor::Query::Helpers::Influx::DailyDiffs).
        def aggregations(
          stored: nil,
          meta: nil,
          computed: nil,
          top10: false,
          meter: false
        )
          meta_data[:summary_aggregations] = Array(stored) if stored
          meta_data[:summary_meta_aggregations] = Array(meta) if meta
          meta_data[:allowed_aggregations] = Array(computed) if computed
          meta_data[:top10_enabled] = top10
          meta_data[:meter] = meter
        end

        def meter?
          meta_data.fetch(:meter, false)
        end

        def top10_permitted(&block)
          raise ArgumentError, 'top10_permitted requires a block' unless block

          meta_data[:top10_permitted] = block
        end

        def summary_aggregations(*values)
          getter_or_setter_array(:summary_aggregations, values, default: [])
        end

        # The version of what the summaries store for the sensor. A new
        # version rebuilds the summaries of each installation with the
        # sensor, and only of these (see Sensor::SummaryInvalidator).
        def summary_version(value = nil)
          getter_or_setter(:summary_version, value)
        end

        def allowed_aggregations(*values)
          if values.empty?
            return meta_data[:allowed_aggregations] || summary_aggregations
          end

          meta_data[:allowed_aggregations] = values.flatten
        end

        def summary_meta_aggregations(*values)
          if values.empty? && meta_data[:summary_meta_aggregations].present?
            return meta_data[:summary_meta_aggregations]
          end
          return values.flatten if values.any?

          calculated? ? [] : %i[sum avg min max]
        end

        def depends_on(*sensors, if: nil, &block)
          return resolved_dependencies if sensors.empty? && !block

          meta_data[:dependencies] = block || sensors.flatten
          meta_data[:dependency_condition] = binding.local_variable_get(:if)
        end

        def calculated?
          meta_data[:calculate_block].present?
        end

        private

        def color_dsl
          COLOR_DSL[self]
        end

        # Generic getter/setter for blocks or values
        def getter_or_setter(key, value = nil, default: nil, &)
          return meta_data.fetch(key, default) if value.nil? && !block_given?

          meta_data[key] = block_given? ? proc(&) : value
        end

        # Generic getter/setter for array values
        def getter_or_setter_array(key, values, default: [])
          return meta_data.fetch(key, default) if values.empty?

          meta_data[key] = values.flatten
        end

        # Resolve dependencies with conditional logic
        def resolved_dependencies
          deps = meta_data.fetch(:dependencies, [])
          cond = meta_data[:dependency_condition]
          return [] if deps.blank?
          return deps unless cond

          cond.call ? deps : []
        end

        def handle_value_range(options)
          range = options[:range]
          range = (0..100) if options[:unit] == :percent && range.nil?
          meta_data[:value_range] = range if range
        end
      end
    end
  end
end
