# @label Tooltip
# @logical_path components/content
#
# The parts of the content of a tooltip: Ui::Tooltip::Header with the title
# and the main value, Ui::Tooltip::Row with a color swatch, and
# Ui::Tooltip::CalcRow for a step of a calculation. The tooltip controller
# shows the content in a floating box beside its target, and on a phone in a
# sheet. The first scenarios show the box in place, without the controller.
class TooltipComponentPreview < ViewComponent::Preview
  include PhoneFrames

  KINDS = {
    'values' => 'Values',
    'sum' => 'Rows of a sum',
    'calculation' => 'Calculation',
  }.freeze
  private_constant :KINDS

  # A header with an icon and a total, and rows with their swatches
  # @label Values
  # @display max_width 640px
  def default
    box('values')
  end

  # An operator stands in front of each row. An empty one keeps its room, so
  # the swatches stand in one column.
  # @label Rows of a sum
  # @display max_width 640px
  def sum
    box('sum')
  end

  # Each step is a group of rows, and the row with "=" is its result. The
  # last result is the total, which stands out.
  # @label Calculation
  # @display max_width 640px
  def calculation
    box('calculation')
  end

  # The live tooltip: hover the figure. A long press on a touch screen
  # below md opens it in the sheet.
  # @label On hover
  # @display max_width 640px
  def hover
    render_with_template
  end

  # The sheet of a phone puts the icon beside the title and the value, and
  # shows the rows as a grouped list
  # @label In the sheet of a phone
  # @display max_width 100%
  def phones
    phone_frames(KINDS.to_h { |kind, label| [label, phone_frame(:sheet, kind:)] }, size: { width: 390, height: 640 })
  end

  # @hidden
  # @display bare true
  # @display ground canvas
  def sheet(kind: 'values')
    render_with_template(locals: { kind: })
  end

  private

  def box(kind)
    render_with_template(template: 'tooltip_component_preview/box', locals: { kind: })
  end
end
