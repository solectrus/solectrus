# @label WaitingForData
# @logical_path frame
# @display bare true
#
# The page of a new installation before the first measurements arrive: the
# logo pulses, and a hidden frame asks for the page again every 3 seconds
class WaitingForDataComponentPreview < ViewComponent::Preview
  # @label Default
  def default
    render_with_template
  end
end
