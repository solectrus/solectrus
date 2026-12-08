# The factor and the surcharge of a dynamic price (see PriceDynamic), which
# turn a spot price into the rate of the bill, and the sensor of its spot
# prices. The rate is linear, so the money of an energy at the spot prices
# turns into the money at the rates the same way. The summaries store the
# money at the spot prices alone.
Price::SpotTerms =
  Data.define(:factor, :surcharge, :sensor) do
    # The money at the rates: the money at the spot prices times the factor,
    # plus the energy times the surcharge
    def money(spot_money, energy) = (spot_money * factor) + (energy * surcharge)

    # The rate per kWh of a spot price, nil without one
    def rate(spot) = spot && money(spot, 1)
  end
