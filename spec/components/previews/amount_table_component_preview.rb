# @label AmountTable
# @logical_path components/content
# @display max_width 100%
#
# A list of amounts with their total: a grid on the desktop and a grouped
# list on a phone, with the total in a group of its own. The total is green
# for a gain and red for a loss. Each row is a Ui::TableRow, and a
# Ui::GroupHeader can divide the rows, like by year.
class AmountTableComponentPreview < ViewComponent::Preview
  include PhoneFrames

  VARIANTS = {
    'gain' => 'Total gain',
    'loss' => 'Total loss',
    'grouped' => 'Grouped by year',
  }.freeze
  private_constant :VARIANTS

  # The width of the breakpoint lg, from which the list is a grid
  DESKTOP = { width: 1024, height: 320 }.freeze
  private_constant :DESKTOP

  # @label Phones
  def phones
    phone_frames(frames, size: { width: 390, height: 460 })
  end

  # @label Desktop
  def desktop
    phone_frames(frames, size: DESKTOP)
  end

  # @hidden
  # @display bare true
  # @display ground canvas
  def table(variant: 'gain')
    render_with_template(locals: { variant: })
  end

  private

  def frames = VARIANTS.to_h { |variant, label| [label, phone_frame(:table, variant:)] }
end
