class Sensor::Units::Unitless < Sensor::Units::Base
  def precision(_printed_value, **)
    1
  end

  # A ratio like the COP needs a hundredth: 3.45
  def base_precision
    2
  end
end
