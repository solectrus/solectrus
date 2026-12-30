class SplittedCosts::Component < ViewComponent::Base
  # costs may be nil: the battery has a grid share worth showing, but no costs
  # of its own -- what it stores is billed to the consumers that take it back
  # out again, through their own grid share. Such a segment passes a note
  # saying so, otherwise the missing amount reads as "free".
  #
  # base_fee is the part of grid_costs that is the base fee of the tariff. Only
  # the house carries one. bonus is the amount that the supplier credits for
  # this consumer (see Bonus), which grid_costs is already lower by. The one of
  # the house is the bonus of the contract, which base_fee is lower by as well,
  # so the row of the fee shows the one of the tariff. fee_reduction is the flat
  # reduction of the grid fee, which base_fee is lower by in the same way. With
  # one of them, the breakdown reads as a calculation: base fee + energy costs -
  # bonus - reduction = grid costs, + opportunity costs = total.
  def initialize( # rubocop:disable Metrics/ParameterLists
    power_grid_ratio:,
    costs: nil,
    grid_costs: nil,
    pv_costs: nil,
    base_fee: nil,
    bonus: nil,
    fee_reduction: nil,
    note: nil,
    show_power_breakdown: true
  )
    super()
    @costs = costs
    @grid_costs = grid_costs
    @base_fee = base_fee
    @bonus = bonus
    @fee_reduction = fee_reduction
    @pv_costs = pv_costs
    @power_grid_ratio = power_grid_ratio
    @note = note
    @show_power_breakdown = show_power_breakdown
  end

  attr_reader :power_grid_ratio, :note

  # With a breakdown, the total is the one the key figures show, and the parts
  # add up to it as shown: 2,323 and 3,504 show as 2,32 + 3,51 = 5,83, not
  # 2,32 + 3,50.
  def costs
    breakdown? ? rounded.sum : @costs
  end

  # The subtotal of the rows of the calculation as shown
  def grid_costs
    rounded.parts.first(4).sum.round(precision) if @grid_costs
  end

  def base_fee
    rounded.parts.first if base_fee?
  end

  def energy_costs
    rounded.parts.second if calculation?
  end

  # Below zero, because it lowers the costs
  def bonus
    rounded.parts.third if bonus?
  end

  # Below zero as well
  def fee_reduction
    rounded.parts.fourth if fee_reduction?
  end

  def pv_costs
    rounded.parts.last if @pv_costs
  end

  def base_fee?
    tariff_fee.nonzero?
  end

  def bonus?
    credit.nonzero?
  end

  def fee_reduction?
    fee_credit.nonzero?
  end

  # Whether the grid costs split into rows of their own
  def calculation? = base_fee? || bonus? || fee_reduction?

  # The sign in front of a row of the calculation. The first row has none, but
  # keeps the space, so all labels start in one column.
  def operator(sign)
    return unless calculation?

    tag.span(sign, class: 'inline-block w-4')
  end

  # All amounts of the breakdown share one precision, so 4,83 + 10,20 = 15,03
  # instead of 4,83 + 10 = 15
  def precision
    rounded.precision if breakdown?
  end

  def breakdown?
    @grid_costs || @pv_costs
  end

  def costs?
    !costs.nil?
  end

  def show_power_breakdown?
    @show_power_breakdown
  end

  private

  # The base fee without the bonus of the contract and the reduction
  def tariff_fee = @grid_costs && @base_fee ? @base_fee + credit + fee_credit : 0.0

  # The bonus as a positive value
  def credit = @grid_costs ? @bonus.to_f : 0.0

  # The reduction as a positive value
  def fee_credit = @grid_costs ? @fee_reduction.to_f : 0.0

  def rounded
    @rounded ||= RoundedSum.new(raw_parts, unit: :money)
  end

  # The grid costs split into the fee, the energy costs, the bonus and the
  # reduction, in the order of GridCosts::Breakdown::Component, so all rows add up
  # to the total as shown. Without a fee and a credit, the energy costs are all of them.
  def raw_parts = [tariff_fee, @grid_costs.to_f - tariff_fee + credit + fee_credit, -credit, -fee_credit, @pv_costs.to_f]
end
