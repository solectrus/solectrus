class Sensor::Units::Percent < Sensor::Units::Base
  def label(**)
    '%'
  end

  # Beyond a tenth, a percentage carries no meaning
  def base_precision
    1
  end
end
