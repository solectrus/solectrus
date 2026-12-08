module McpServer
  module Tools
    # Returns the latest live reading for each requested sensor (current power
    # flows, battery SOC, temperatures, ...), defaulting to all configured raw
    # sensors. A stale reading (older than Sensor::Query::Latest#max_age) or a sensor
    # without data yields a null value, distinct from a measured 0. A car
    # sensor is a state, which holds at any age (see the DSL `state`).
    class CurrentValues < Base
      tool_name 'get_current_values'
      title 'Get current sensor values'
      description <<~TEXT.strip
        The most recent live reading of each sensor right now: power flows in
        watts (solar production, grid import/export, house, heatpump, wallbox),
        battery state of charge, temperatures. With `sensors`, exactly those.
        To check only whether data is still arriving, get_system_info answers
        that in two fields.

        Without `sensors` you get every configured sensor that HAS a live
        reading. Money sensors, the _grid/_pv power splits and chart-only
        composites have none: they carry no "c" in their `tools`, stay out of
        the default set, and naming one is an error that says what to ask
        instead. `display_name` is there where the operator named the sensor
        themselves ("Geschirrspüler" for custom_power_06).

        Every entry carries `last_seen_at` (when that sensor last delivered
        anything, across its whole history) and `age_seconds` (how old this
        reading is) — for a reported value as much as for a null one:
          - A null value WITH a last_seen_at means the source delivered before
            and is not delivering now — offline, or writing only sporadically.
            Only a null last_seen_at means it never delivered at all.
          - "Live" only means "within 15 min" (a price: within its hour), so
            two entries can describe states minutes apart — compare their ages
            before comparing their values.
          - A car sensor keeps its last state at any age; check `age_seconds`.
            The top-level `time` is the newest of them, not an instant they
            share, and the same skew is why two sensors measuring the same
            thing can differ by a watt. Over a timeframe (get_totals) it
            averages out.

        A calculated sensor has no timestamp of its own and reports the newest
        one among its inputs. A measured 0 is a real value, distinct from null.

        Two derived sensors return null deliberately rather than report noise
        as a number — their source is not missing: self_consumption_quote below
        50 W of generation, and inverter_power_difference below 5 W or below
        1 % of generation.
      TEXT
      input_schema(
        properties: {
          sensors:
            sensors_property(
              'Optional list of sensor names. Defaults to every configured ' \
                'sensor that has a live reading.',
              required: false,
            ),
        },
      )
      read_only idempotent: false

      def self.perform(sensors: nil, **)
        definitions, unknown = resolve_sensors(sensors, allow_blank: true)

        if sensors.blank?
          # Default set: only sensors with a meaningful live reading. That
          # drops the _grid/_pv splits too, which is also what keeps this
          # response from roughly doubling on an instance with many consumers.
          definitions =
            definitions.select { McpServer::SupportedTools.supports?(it, :current) }
        else
          # Explicit request: reject sensors that have no live reading rather
          # than returning a null that reads as "source offline".
          enforce_supported!(definitions, :current, unknown)
        end

        data = Sensor::Query::Latest.new(definitions.map(&:name)).call
        last_seen = Freshness.resolve(definitions, data)
        now = Time.current

        # Return exactly the requested sensors (calculated sensors are derived
        # from their raw dependencies internally, but those dependencies are
        # not leaked into the response). A sensor without a fresh reading
        # yields a null value, distinct from a measured 0.
        values = definitions.map { value_for(it, data, last_seen, now, sensors) }

        { time: data.time&.iso8601, **unknown_sensors_note(unknown), values: }
      end

      # One sensor's entry: its value, the unit it carries and the freshness
      # metadata that makes a null unambiguous.
      def self.value_for(sensor, data, last_seen, now, requested)
        # The live query defines a (possibly nil-returning) accessor for every
        # requested sensor; guard anyway so a missing accessor reads as "no
        # value" rather than raising.
        value = data.respond_to?(sensor.name) ? data.public_send(sensor.name) : nil
        unit = mcp_unit(sensor)

        {
          name: sensor.name,
          **display_name(sensor, requested),
          value: Precision.round(value, unit),
          unit:,
          **Freshness.metadata(last_seen[sensor], now),
        }
      end
      private_class_method :value_for

      # An explicit request is short and usually meant for presentation, so
      # every entry keeps its label. The default set spans every configured
      # sensor, where a label the sensor's own name already gives away is pure
      # weight - "Erzeugung" adds nothing to inverter_power, and list_sensors
      # carries it for the client that wants it anyway.
      #
      # A name the OPERATOR set is the exception, and the same one list_sensors
      # makes: nothing about custom_power_06 reveals that it is the dishwasher.
      # Dropping those made the default call - the first one a client makes for
      # "what is happening right now" - answer in names the user never says.
      #
      # How many carry one is the operator's choice, not a handful by
      # construction: on an instance that has named its sensors it is around
      # half the set, and the response grows by that many fields. Worth it -
      # they are the half whose names the user actually speaks - but it is a
      # real cost, and the payload benchmark does not see it, because no name
      # is configured in the test environment.
      def self.display_name(sensor, requested)
        return {} if requested.blank? && !sensor.user_defined_name?

        { display_name: mcp_display_name(sensor) }
      end
      private_class_method :display_name
    end
  end
end
