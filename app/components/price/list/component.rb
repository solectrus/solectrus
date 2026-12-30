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

  # The amount beside the one per kWh: the base fee of the electricity price, or
  # the flat reduction of the grid fee. Price enforces the same rule.
  FIXED_AMOUNTS = { 'electricity' => :amount_per_month, 'grid_fee' => :reduction_per_year }.freeze
  private_constant :FIXED_AMOUNTS

  def fixed_amount = FIXED_AMOUNTS[name.to_s]

  def fixed_amount_text(price)
    amount = price.public_send(fixed_amount)
    number_to_currency(amount, precision: 2, unit: Currency.symbol) if amount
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
    fixed_amount ? 'grid-cols-[auto_1fr_auto_auto_auto]' : 'grid-cols-[auto_1fr_auto_auto]'
  end
end
