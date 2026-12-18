module Sensor
  module Chart
    module Concerns
      # A chart of the electricity price shows it in the hundredth part of the
      # currency, like "ct/kWh", where that part has a common symbol
      # (Currency.subunit_symbol), else in the currency.
      module PricePerKwh
        # The least span of the axis, as a share of the dearest price, so a
        # small change, like a few tenths of a cent within the last hour,
        # does not look like a jump
        MIN_SPAN_SHARE = 0.1
        private_constant :MIN_SPAN_SHARE

        # A hundredth of a cent, which the precision of a price keeps: two
        # decimals of a cent, or four of the currency
        def decimals
          precision = Sensor::Units[:money_per_kwh].exact_precision
          subunit ? precision - 2 : precision
        end

        def unit = subunit ? "#{subunit}/kWh" : "#{Currency.symbol}/kWh"

        private

        # The symbol of the hundredth part of the currency, nil without one
        def subunit = Currency.subunit_symbol

        # A price of the currency in the unit of the chart
        def in_unit(price)
          return if price.nil?

          (subunit ? Currency.to_subunit(price) : price).round(decimals)
        end

        # The ends of an axis around the prices, not from zero, so the cheap
        # and the dear quarter hours stand out. `top` and `bottom` are the
        # room above and below them, as shares of the span of the prices.
        # Prices closer together than MIN_SPAN_SHARE stand in the middle of
        # that span. Without two different prices, the grace of Chart.js
        # gives the room.
        def price_limits(prices, top:, bottom:, grace: '10%')
          prices = prices&.compact
          return { grace: } if prices.blank? || prices.min == prices.max

          low, high = prices.minmax
          least_span = [low.abs, high.abs].max * MIN_SPAN_SHARE
          padding = [least_span - (high - low), 0].max / 2.0
          low -= padding
          high += padding
          span = high - low
          { min: low - (span * bottom), max: high + (span * top) }
        end
      end
    end
  end
end
