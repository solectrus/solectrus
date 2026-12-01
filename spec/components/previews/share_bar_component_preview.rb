# @label ShareBar
# @logical_path components/content
#
# A bar of the parts of a whole, like PV and grid in a charge. Each part has
# its share of the width. A large bar has labels inside its parts, and each
# part shows the longest form of its label that fits (see the controller).
class ShareBarComponentPreview < ViewComponent::Preview
  # @label Sizes
  # @display max_width 640px
  def default
    render_with_template
  end

  # The labels shorten as the parts get narrow
  # @label Labels in a large bar
  # @display max_width 640px
  def labels
    render_with_template
  end

  # Without parts, the bar is an empty track. While the figures load, it
  # pulses.
  # @label Empty and loading
  # @display max_width 640px
  def empty
    render_with_template
  end

  # @label Playground
  # @param pv_share range { min: 0, max: 100, step: 1 }
  # @param size select [small, medium, large]
  # @display max_width 480px
  def playground(pv_share: 62, size: 'medium')
    pv = pv_share.to_i
    render Ui::ShareBar::Component.new(size: size.to_sym, label: "#{pv} % PV", segments: Ui::ShareBar::Component.segments('bg-sensor-pv' => pv, 'bg-sensor-grid' => 100 - pv))
  end
end
