# @label PvRing
# @logical_path features/car
# @display max_width 640px
#
# The PV share of a wallbox session as a small ring at the start of its row
# on a phone
class ChargingSessionPvRingComponentPreview < ViewComponent::Preview
  # From all grid to all PV, and without the power splitter: the color of
  # the wallbox and no percent
  # @label Shares
  def shares
    render_with_template(locals: { percents: [100, 85, 50, 15, 0, nil] })
  end
end
