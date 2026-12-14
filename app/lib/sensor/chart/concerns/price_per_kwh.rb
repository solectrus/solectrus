module Sensor
  module Chart
    module Concerns
      # A chart of the electricity price shows it in the hundredth part of the
      # currency, like "ct/kWh", where that part has a common symbol
      # (Currency.subunit_symbol), else in the currency.
      module PricePerKwh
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

          (subunit ? price * Currency::SUBUNITS : price).round(decimals)
        end

        # The ends of an axis around the prices, not from zero, so the cheap
        # and the dear quarter hours stand out. `top` and `bottom` are the
        # room above and below them, as shares of the span of the prices.
        # Without two different prices, the grace of Chart.js gives the room.
        def price_limits(prices, top:, bottom:, grace: '10%')
          prices = prices&.compact
          return { grace: } if prices.blank? || prices.min == prices.max

          span = prices.max - prices.min
          { min: prices.min - (span * bottom), max: prices.max + (span * top) }
        end
      end
    end
  end
end
