# A month of summaries for the bonuses of the supplier (see Bonus), with the
# energy of each day, and bonuses without the checks of the form
module BonusHelper
  # `values` gives { field => Wh } of a day, for each day of the month
  def month_of_summaries(month, &)
    month.all_month.each { |date| create_summary(date:, values: yield(date).map { |field, value| [field, :sum, value] }) }
  end

  def create_bonus(category, period_start, amount, car: nil, period_end: period_start.end_of_month)
    Bonus.new(category:, period_start:, amount:, car:, period_end:).tap { it.save!(validate: false) }
  end
end

RSpec.configure { |config| config.include BonusHelper }
