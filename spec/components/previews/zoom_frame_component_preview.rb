# @label ZoomFrame
# @logical_path components/containers
#
# The frame of a chart that a click shows in the whole window, with its zoom
# buttons, its title in the whole window and the overlay while it loads.
# The preview has a box in place of the chart.
class ZoomFrameComponentPreview < ViewComponent::Preview
  # @display max_width 640px
  def default
    render_with_template
  end
end
