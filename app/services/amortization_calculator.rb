# Calculates the profitability of the PV system from the signed cash flow
# register (CashFlow) and the measured savings (sensor :savings), month by
# month for the past, projected with an average daily rate for the future
# (see SavingsSeries).
#
# Two perspectives are kept strictly separate:
#
# 1. Nominal: plain cumulative balance without any interest. Yields the
#    amortization degree, the nominal break-even and the nominal surplus.
# 2. Net present value (NPV): every monthly amount is discounted to the
#    simulation start with the calculatory interest rate r; the NPV is the
#    discounted balance at the end of the period (residual value 0).
#    Positive = the system beats an investment yielding r. The internal
#    rate of return (IRR) is the rate at which the NPV is exactly zero.
class AmortizationCalculator
  # Valid parameter ranges, defaults and the clamps every entry point runs user
  # input through.
  include Parameters

  def self.result(
    period_years: DEFAULT_PERIOD_YEARS,
    interest_rate: DEFAULT_INTEREST_RATE
  )
    key = cache_key(period_years:, interest_rate:)
    compute = -> { Summary.cache_fetch(key, dates: Summary.all_days, expires_in: 1.day) { new(period_years:, interest_rate:).result } }
    compute.call
  rescue TypeError
    # A Result cached by an older app version may carry outdated struct
    # members (e.g. a renamed field), which raises on deserialization. Discard
    # the stale entry and recompute rather than failing the request.
    Rails.cache.delete(key)
    compute.call
  end

  # The result if it happens to be cached already, nil otherwise - never
  # computes. Lets a caller render the figures right away when they are cheap
  # to get and defer the work only when it would actually cost something.
  def self.cached_result(period_years:, interest_rate:)
    Rails.cache.read(cache_key(period_years:, interest_rate:))
  rescue TypeError
    # Same as in .result: an entry written by an older app version may no
    # longer deserialize. Treat it as a miss and let the caller recompute.
    nil
  end

  # The result only changes with the calendar day (measured savings roll in
  # once per day), the cash flow register, the price history, or the two
  # parameters. A content-addressed key invalidates immediately on any of these
  # edits without an explicit sweep; the day component keeps a stale entry from
  # surviving past midnight and lets old keys expire on their own.
  #
  # The prices belong in the key even though no summary stores a money value:
  # the savings sensor is computed per day from the price valid on that day and
  # joined fresh on every query, so editing a price changes the measured past
  # retroactively - without this, the page would keep showing yesterday's
  # figures until midnight.
  def self.cache_key(period_years:, interest_rate:)
    inputs_key('amortization_calculator', period_years, interest_rate)
  end

  # The same inputs, for a part of the result that needs fewer parameters. A
  # move of a slider then computes only what depends on it.
  def self.inputs_key(name, *parameters)
    [
      name,
      Date.current,
      CashFlow.all.cache_key_with_version,
      Price.all.cache_key_with_version,
      Bonus.all.cache_key_with_version,
      *parameters,
    ].join('/')
  end

  def self.fetch_part(name, *parameters, &)
    Summary.cache_fetch(inputs_key(name, *parameters), dates: Summary.all_days, expires_in: 1.day, &)
  end

  def initialize(
    period_years: DEFAULT_PERIOD_YEARS,
    interest_rate: DEFAULT_INTEREST_RATE
  )
    @period_years = period_years
    @interest_percent = interest_rate.to_f
    @interest_rate = @interest_percent / 100
  end

  attr_reader :period_years, :interest_rate

  def result
    nominal = monthly.cumulative
    credits, debits = ledger_until_today
    table = yearly_table
    rows = table.to_a

    Result.new(
      degree_percent: categorization.degree_percent,
      break_even_date: break_even_date(nominal),
      installation_date: savings.effective_installation_date,
      net_position: credits - debits,
      gross_investment: categorization.gross_investment,
      investment_reduction: categorization.investment_reduction,
      net_investment: categorization.net_investment,
      operating_cashflow: categorization.operating_cashflow,
      # End-of-period figures come straight from the day-accurate engine, so
      # they match the table's last row and the chart's last point exactly.
      profit_nominal: table.profit_nominal,
      npv: table.npv,
      irr_percent: table.irr_percent,
      required_annual_savings: table.required_annual_savings,
      savings_per_day: savings.savings_per_day,
      savings_per_year: savings.savings_per_year,
      projection_uncertain: savings.projection_uncertain?,
      yearly_series: yearly_series(nominal, rows),
      yearly_table: rows,
      irr_history: irr_history,
      period_years:,
      interest_rate: @interest_percent,
    )
  end

  private

  def today
    @today ||= Date.current
  end

  def current_month
    @current_month ||= today.beginning_of_month
  end

  def savings
    @savings ||= SavingsSeries.new(today:)
  end

  def cash_flows
    @cash_flows ||=
      CashFlow
        .order(:date)
        .pluck(:date, :amount, :category)
        .map { |date, amount, category| [date, amount.to_f, category] }
  end

  # Classified figures (investment base, operating cash flow, degree) from the
  # flows booked up to today.
  def categorization
    @categorization ||= Categorization.new(cash_flows:, savings:, today:)
  end

  # Last day of the operating period: exactly period_years * 12 whole months
  # from the installation month. Anchoring on the month (not the day) keeps
  # the monthly bucket count exact - a day-based end floored to the month start
  # counted one bucket too many, stretching the period to 20.08 instead of an
  # even 20.0 years.
  def period_end_date
    @period_end_date ||=
      savings.installation_month + (period_years * 12).months - 1.day
  end

  def monthly
    @monthly ||= MonthlyAmounts.new(savings:, cash_flows:, period_end_date:)
  end

  # Plain nominal ledger up to today: measured savings and positive flows as
  # credits, negative flows as debits. Future-dated flows are excluded.
  def ledger_until_today
    credits = savings.total_measured.to_f
    debits = 0.0

    cash_flows.each do |date, amount|
      next if date > today

      if amount.negative?
        debits += -amount
      else
        credits += amount
      end
    end

    [credits, debits]
  end

  # First month whose end balance reaches zero again after the balance has
  # been negative, linearly interpolated within the month. Months before the
  # first debit (e.g. savings accrued before the invoice was paid) are
  # skipped, so an initially positive balance does not count as break-even.
  def break_even_date(series)
    first_negative = series.index { |_month, balance| balance.negative? }
    return series.first&.first unless first_negative

    series[first_negative..].each_cons(2) do |(_, previous_balance), (month, balance)|
      next if balance.negative?

      fraction = previous_balance.abs / (balance - previous_balance)
      return month + (fraction * month.end_of_month.day).floor
    end

    nil
  end

  def yearly_series(nominal, rows)
    YearlySeries.new(
      nominal:,
      monthly:,
      savings:,
      current_month:,
      yearly_table: rows,
    ).to_a
  end

  # How the internal rate of return has moved over time: the same figure
  # recomputed for a series of past evaluation dates, so the headline rate can
  # be read as the current end of a curve instead of a number without history.
  #
  # It does not depend on the interest rate, so it is cached on its own.
  def irr_history
    self.class.fetch_part('amortization_irr_history', period_years) do
      IrrHistory.new(savings:, cash_flows:, period_years:, today:).to_a
    end
  end

  # The day-accurate engine, memoized: the single source of the per-year figures
  # for the table (yearly_table.to_a), the chart (yearly_series) and the
  # discounting KPIs (npv, irr, required_annual_savings), so no view can diverge.
  def yearly_table
    @yearly_table ||=
      YearlyTable.new(
        savings:,
        cash_flows:,
        period_years:,
        today:,
        interest_rate:,
      )
  end
end
