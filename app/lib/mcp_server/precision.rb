module McpServer
  # The single place that decides how precisely a value is serialized.
  #
  # Raw float arithmetic leaks digits that carry no information (170.6000...02
  # watts, 99.80449960264723 percent). Worse than the wasted bytes: when the
  # same sensor comes back rounded from one tool and unrounded from another, a
  # client cannot tell whether a value was rounded at all, and therefore cannot
  # decide whether further arithmetic on it is valid.
  #
  # So precision is keyed by the sensor's unit and by nothing else - not by the
  # tool, not by the sensor's own calculation. `list_sensors` publishes this
  # table in its `conventions` block, so a client knows the precision it is
  # getting instead of guessing.
  #
  # The decimals of a domain unit come from Sensor::Units#base_precision, the
  # precision in the base unit that a chart receives as well. Not from its
  # #precision, which serves a localized display string, so it is a function of
  # the SCALED value (a watt gets a decimal only once it is a kW) and for money
  # even of the value's size. The decimals must be a function of the unit
  # alone - that is what keeps one array from mixing Integer and Float.
  module Precision
    module_function

    # Decimals per unit. The unit is the MCP unit (see Tools::Base#mcp_unit),
    # so a summed watt sensor is rounded as the energy it has become.
    #
    # Sensor::Units has no entry for the units aggregation introduces, so they
    # are named here. Energy totals in Wh are dominated by measurement error
    # long before the first decimal.
    DECIMALS = {
      **Sensor::Units.names.index_with { Sensor::Units[it].base_precision }.compact,
      watt_hour: 0,
      watt_per_kwp: 1,
      watt_hour_per_kwp: 0,
      gram_per_hour: 0,
    }.freeze
    public_constant :DECIMALS

    # The rounded value, with its JSON type determined by the unit alone: a
    # 0-decimal unit yields an Integer, any other a Float. That is what keeps
    # one array from mixing -26861 and -16783.0, and it drops the ".0" that
    # carries no information.
    #
    # Non-numeric values (booleans, strings, nil) and units without an entry
    # pass through untouched.
    def round(value, unit)
      return value unless value.is_a?(Numeric)

      decimals = DECIMALS[unit&.to_sym]
      return value if decimals.nil?

      decimals.zero? ? value.round : value.to_f.round(decimals)
    end
  end
end
