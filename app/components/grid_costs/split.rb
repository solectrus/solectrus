# The grid costs of #data split into base fee, bonus and energy costs, for the
# tooltips that show them. The bonuses are a part of grid_energy_costs and of
# grid_base_fee, so the amounts of the tariff come without them.
module GridCosts::Split
  # Only worth splitting where there is a fee or a bonus to split off. An
  # install without a grid meter has no energy costs, and no breakdown either.
  def breakdown?
    (base_fee? || bonus?) && raw_energy_costs.present?
  end

  def base_fee? = base_fee.nonzero?

  def bonus? = bonus.nonzero?

  private

  # The parts for a RoundedSum: the base fee and the bonus keep their value,
  # the energy costs take the rest, so the rows add up to the grid costs as
  # shown.
  def grid_cost_parts = [base_fee, -bonus, raw_energy_costs + consumer_bonus]

  def base_fee = data.try(:grid_base_fee).to_f + contract_bonus

  def bonus = consumer_bonus + contract_bonus

  def consumer_bonus = data.try(:grid_bonus).to_f

  def contract_bonus = data.try(:contract_bonus).to_f

  def raw_energy_costs
    @raw_energy_costs ||= data.try(:grid_energy_costs)
  end
end
