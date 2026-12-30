# The grid costs of #data split into base fee, bonus, reduction of the grid fee
# and energy costs, for the tooltips that show them. The bonuses are a part of
# grid_energy_costs and of grid_base_fee, and the reduction is a part of
# grid_base_fee, so the amounts of the tariff come without them.
module GridCosts::Split
  # Only worth splitting where there is a fee or a credit to split off. An
  # install without a grid meter has no energy costs, and no breakdown either.
  def breakdown?
    (base_fee? || bonus? || fee_reduction?) && raw_energy_costs.present?
  end

  def base_fee? = base_fee.nonzero?

  def bonus? = bonus.nonzero?

  def fee_reduction? = fee_reduction.nonzero?

  private

  # The parts for a RoundedSum: the base fee and the credits keep their value,
  # the energy costs take the rest, so the rows add up to the grid costs as
  # shown.
  def grid_cost_parts = [base_fee, -bonus, -fee_reduction, raw_energy_costs + consumer_bonus]

  def base_fee = data.try(:grid_base_fee).to_f + contract_bonus + fee_reduction

  def bonus = consumer_bonus + contract_bonus

  def consumer_bonus = data.try(:grid_bonus).to_f

  def contract_bonus = data.try(:contract_bonus).to_f

  def fee_reduction = data.try(:grid_fee_reduction).to_f

  def raw_energy_costs
    @raw_energy_costs ||= data.try(:grid_energy_costs)
  end
end
