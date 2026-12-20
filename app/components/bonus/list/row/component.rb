# A bonus in the list (see Bonus::List::Component): a row of the grid on the
# desktop and a cell of a grouped list on a phone. On the desktop, a chevron
# beside the period, the category and the car narrows the list to the year, the
# category or the car of the row (see Bonus::Filter). It shows while the
# pointer rests on the row, and not for a value that the filter holds already.
class Bonus::List::Row::Component < ViewComponent::Base
  def initialize(bonus:, filter:, car_column:)
    super()
    @bonus = bonus
    @filter = filter
    @car_column = car_column
  end

  attr_reader :bonus, :filter

  def car_column? = @car_column

  # The form leads back to this list (see ListAddress)
  def edit_path = helpers.edit_settings_bonus_path(bonus, return_to: helpers.list_address)

  # The title of the form, which slides in on a phone
  def nav_title = t('settings.bonuses.edit')

  def category_name = Bonus.human_enum_name(:category, bonus.category)

  # The month of the bonus, the first and the last month of a longer period of
  # whole months, or else its first and its last day
  def period
    from = bonus.period_start
    to = bonus.period_end
    return l(from, format: :month) if bonus.whole_months? && from.end_of_month == to

    format = bonus.whole_months? ? '%b %Y' : :default
    [from, to].map { l(it, format:) }.uniq.join(' – ')
  end

  def amount = number_to_currency(bonus.amount, precision: 2, unit: Currency.symbol)
end
