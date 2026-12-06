# The money of an energy at a dynamic price (see PriceDynamic): the energy of
# each quarter hour times its amount, summed. The build of the summaries, the
# hourly totals and the charging sessions calculate it the same way.
#
# The energy is the one that the reader holds, like the corrected daily sum
# of a summary (see SummaryCorrector). The 15-minute means give only the
# shape of the energy over the quarter hours: they are scaled to the energy,
# and then each quarter hour gets its amount. An integral per quarter hour
# would split each segment between two samples at the boundary of a quarter
# hour wrongly, 96 times a day, and would not match the corrected energy.
#
# Where the shape adds up to zero, but the energy does not, the energy
# spreads evenly over the quarter hours with a mean, else over all quarter
# hours of the range. A quarter hour without an amount gives no money at all,
# never a part of it.
module Price::QuarterMoney
  # The energy times the amounts, in the unit of energy times amount. Nil
  # without an energy or with a quarter hour without an amount.
  #
  # `shape`: { quarter start => weight }, like the mean power,
  # `quarters`: the quarter hours of the range, the block gives the amount
  # of a quarter hour
  def self.call(energy, shape, quarters, &)
    return if energy.nil?

    split(energy, shape, quarters).sum(0.0) do |quarter, part|
      price = yield(quarter)
      return nil if price.nil?

      part * price
    end
  end

  # { quarter start => energy }: the energy over the quarter hours by the
  # shape
  def self.split(energy, shape, quarters)
    weights = weights_of(shape, quarters)
    total = weights.values.sum
    weights.transform_values { energy * it / total }
  end

  def self.weights_of(shape, quarters)
    positive = shape.select { |_, weight| weight.positive? }
    return positive if positive.any?
    return shape.transform_values { 1.0 } if shape.any?

    quarters.index_with(1.0)
  end
  private_class_method :weights_of
end
