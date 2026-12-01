# @label SavingsBadge
# @logical_path features/heatpump
#
# The savings of the heat pump against a heating that burns oil or gas, as a
# badge on the desktop and as a compact link on a phone
class HeatpumpSavingsBadgeComponentPreview < ViewComponent::Preview
  # Heatpump::Savings with fixed amounts instead of the comparison from the
  # cache
  Savings = Data.define(:amounts, :heating) do
    def available? = true
  end
  private_constant :Savings

  # The badge on the desktop, beside the costs of the heat pump
  # @label Default
  # @display max_width 12rem
  def default
    badge(heating_cost: 1_840, heatpump_cost: 655)
  end

  # The heat pump cost more than the heating would have
  # @label Loss
  # @display max_width 12rem
  def loss
    badge(heating_cost: 410, heatpump_cost: 532)
  end

  # The link below the costs on a phone: a piggy bank and the amount
  # @label Compact
  # @display ground canvas
  # @display max_width 12rem
  def compact
    badge(heating_cost: 1_840, heatpump_cost: 655, compact: true)
  end

  # @label Compact with a loss
  # @display ground canvas
  # @display max_width 12rem
  def compact_loss
    badge(heating_cost: 410, heatpump_cost: 532, compact: true)
  end

  private

  # A visitor without the admin login sees the badge only with a result, so
  # each scenario has amounts
  def badge(heating_cost:, heatpump_cost:, precision: 0, compact: false, timeframe: Timeframe.new(Date.current.year.to_s))
    amounts = Heatpump::Savings::Amounts.new(precision:, heating_cost:, heatpump_cost:)
    savings = Savings.new(amounts:, heating: Heatpump::Heating.new(fuel_type: 'heating_oil', efficiency: 90))

    render Heatpump::SavingsBadge::Component.new(timeframe:, savings:, compact:, css_class: ('block rounded-tile' unless compact))
  end
end
