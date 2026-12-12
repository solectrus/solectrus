class Sensor::Units::MoneyPerKwh < Sensor::Units::Base
  def label(**)
    "#{Currency.symbol}/kWh"
  end

  # Prices are quoted to a hundredth of a cent
  def precision(_printed_value, **)
    4
  end

  def exact_precision
    4
  end

  # A price of 0.3271 to two decimals would not be rounded but lost
  def base_precision
    4
  end
end
