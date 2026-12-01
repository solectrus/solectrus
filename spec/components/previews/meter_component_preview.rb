# @label Meter
# @logical_path components/content
#
# A bar that shows a share
class MeterComponentPreview < ViewComponent::Preview
  # @label Sizes and colors
  # @display max_width 420px
  def sizes
    render_with_template
  end

  # @label Playground
  # @param value range { min: 0, max: 1, step: 0.01 }
  # @param size select [medium, large]
  # @param color select [bg-accent, bg-sensor-pv, bg-sensor-grid, bg-signal-negative-mark]
  # @display max_width 480px
  def playground(value: 0.62, size: 'medium', color: 'bg-accent')
    render Ui::Meter::Component.new(value: value.to_f, label: 'Share', size: size.to_sym, color:)
  end
end
