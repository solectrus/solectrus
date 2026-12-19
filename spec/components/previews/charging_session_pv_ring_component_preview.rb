# @label PvRing
# @logical_path features/car
# @display max_width 640px
#
# The PV share of a wallbox session as a small ring at the start of its row,
# on a phone and in a list of each kind. It is smaller on the desktop.
class ChargingSessionPvRingComponentPreview < ViewComponent::Preview
  # From all grid to all PV, without the power splitter (the color of the
  # wallbox and no percent), and an offsite session
  # @label Shares
  def shares
    render_with_template(locals: { percents: [100, 85, 50, 15, 0, nil] })
  end
end
