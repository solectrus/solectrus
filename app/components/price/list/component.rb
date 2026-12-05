# The prices of one name: a table on the desktop, whose rows open the form in
# the modal, and a grouped list on a phone, whose rows open the
# form on a page of its own (see Ui::TableRow::Component).
class Price::List::Component < ViewComponent::Base
  def initialize(prices:, name:)
    super()
    @prices = prices
    @name = name
  end

  attr_reader :prices, :name

  # Only the electricity tariff can carry a base fee, so only it needs the
  # column. Price enforces the same rule.
  def base_fee_column?
    name.to_s == 'electricity'
  end

  # The per-kWh column means the opposite thing in the two tables: what a kWh
  # drawn costs, or what a kWh fed in pays. The form labels already separate
  # the two, so the header does as well. It also has to tell the reader which
  # of the two electricity columns it is.
  def amount_label
    t("activerecord.attributes.price.amounts_per_kwh.#{name}")
  end

  # The name and the amount of each tier of a price with tiers (see
  # PriceTiers), and whether it is the last
  def tier_amounts(price)
    (1..price.tier_count).map { [price.tier_name(it), amount_text(price.amount_of(it)), it == price.tier_count] }
  end

  # The unit after an amount on a phone. Where it is not shown, it keeps its
  # place, so the amounts above the last one line up.
  def unit(shown: true)
    tag.span(t('.per_kwh'), class: ['lg:hidden', ('invisible' unless shown)], aria: { hidden: (true unless shown) })
  end

  # An amount per kWh with the decimals of the form: two at least, like
  # 0.30, and each one of a finer amount, like 0.2545
  def amount_text(amount)
    precision = Currency.input_value(amount).split('.').last.size
    number_to_currency(amount, precision:, unit: Currency.symbol)
  end

  def grid_columns
    base_fee_column? ? 'grid-cols-[auto_1fr_auto_auto_auto]' : 'grid-cols-[auto_1fr_auto_auto]'
  end
end
