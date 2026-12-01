# @label Foundations
# @logical_path foundations
# @display max_width 100%
# @hidden
#
# The tokens of the design system: colors, type, space and shape. The pages of
# Lookbook (spec/components/docs) embed these scenarios. The contrast values
# come from app/frontend/entrypoints/lookbook.ts and follow the switches for
# theme and palette.
class FoundationsPreview < ViewComponent::Preview
  # @label Grounds
  def grounds
    render_with_template(locals: { tokens: FoundationTokens::GROUNDS })
  end

  # @label Text
  def text
    render_with_template(locals: { tokens: FoundationTokens::TEXT })
  end

  # @label Text on a ground
  def pairs
    render_with_template(locals: { pairs: FoundationTokens::PAIRS })
  end

  # @label Marks
  def marks
    render_with_template(locals: { tokens: FoundationTokens::MARKS })
  end

  # @label Signals
  def signals
    render_with_template(locals: { tokens: FoundationTokens::SIGNALS })
  end

  # @label Sensors
  def sensors
    render_with_template(locals: { tokens: FoundationTokens::SENSORS })
  end

  # @label Type scale
  def typography
    render_with_template(locals: { styles: FoundationTokens::TYPE })
  end

  # @label Corners, cards and tiles
  def shapes
    render_with_template(locals: { radii: FoundationTokens::RADII })
  end

  # @label Spacing
  def spacing
    render_with_template(locals: { steps: FoundationTokens::SPACING })
  end

  # @label Icons
  def icons
    render_with_template(locals: { names: IconSet::ALL.keys.sort })
  end

  # @label Motion
  #
  # The reactions to a tap, the slide of a marking and the delayed spinner
  def motion
    render_with_template
  end
end
