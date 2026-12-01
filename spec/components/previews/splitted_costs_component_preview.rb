# @label SplittedCosts
# @logical_path features/balance
# @display max_width 480px
#
# The share of PV and grid in a consumption, and the costs it causes, in the
# tooltip of a consumer. With a breakdown, the grid costs and the lost feed-in
# revenue add up to the total.
class SplittedCostsComponentPreview < ViewComponent::Preview
  # The house carries the base fee of the tariff, so the grid costs split into
  # the fee and the energy costs
  # @label With a base fee
  def base_fee
    box(power_grid_ratio: 34, costs: 7.15, grid_costs: 5.53, pv_costs: 1.62, base_fee: 1.32)
  end

  # A consumer without prices shows the share alone
  # @label Share alone
  def share_alone
    box(power_grid_ratio: 18)
  end

  # The battery has a grid share but no costs of its own, so a note says
  # where they went
  # @label With a note
  def note
    box(power_grid_ratio: 12, note: I18n.t('splitter.costs_note.battery_charging_power'))
  end

  # The costs of the heat pump on their own card: the parts without the share
  # @label Costs alone
  def costs_alone
    box(power_grid_ratio: nil, grid_costs: 3.94, pv_costs: 0.88, show_power_breakdown: false)
  end

  private

  def box(**)
    render_with_template(template: 'splitted_costs_component_preview/box', locals: { component: SplittedCosts::Component.new(**) })
  end
end
