# Maps an ISO-4217 currency code (configured via the CURRENCY env var) to the
# symbol shown in the UI. Codes without a common symbol fall back to the code
# itself (e.g. "CHF" stays "CHF", rendered as "CHF/kWh").
module Currency
  SYMBOLS = {
    'EUR' => '€',
    'USD' => '$',
    'GBP' => '£',
    'JPY' => '¥',
    'CNY' => '¥',
    'INR' => '₹',
  }.freeze
  private_constant :SYMBOLS

  # The symbol of the hundredth part, only where it is unambiguous
  SUBUNIT_SYMBOLS = {
    'EUR' => 'ct',
    'USD' => '¢',
    'GBP' => 'p',
  }.freeze
  private_constant :SUBUNIT_SYMBOLS

  # The parts of the currency in one of the part of subunit_symbol
  SUBUNITS = 100
  public_constant :SUBUNITS

  def self.code
    Rails.configuration.x.currency
  end

  def self.eur? = code == 'EUR'

  def self.symbol(currency_code = code)
    SYMBOLS.fetch(currency_code, currency_code)
  end

  # The symbol of the hundredth part, like "ct" of the euro. Nil without one.
  def self.subunit_symbol(currency_code = code)
    SUBUNIT_SYMBOLS[currency_code]
  end

  # An amount in the hundredth part, like 0.1145 EUR as 11.45 ct. It keeps a
  # hundredth of that part, the precision of a price per kWh (see
  # Sensor::Units::MoneyPerKwh), and loses the binary residue of the
  # product, like 11.450000000000001
  def self.to_subunit(amount) = (amount * SUBUNITS).round(2)

  # The value of an input for an amount: at least two decimals, like 13.90,
  # but each decimal of a finer amount, like 0.30912
  def self.input_value(amount)
    return if amount.nil?

    whole, fraction = BigDecimal(amount.to_s).to_s('F').split('.')
    "#{whole}.#{fraction.to_s.ljust(2, '0')}"
  end
end
