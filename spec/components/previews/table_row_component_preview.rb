# @label TableRow
# @logical_path components/content
# @display max_width 100%
#
# A row of a table on the desktop and a cell of a grouped list on a phone. A
# click anywhere in the row opens its entry, and a chevron follows the cells
# on a phone. A row without href opens nothing, like a row that a visitor may
# only read. In the app, the controller of the row opens the entry in the
# modal from lg up.
class TableRowComponentPreview < ViewComponent::Preview
  include PhoneFrames

  VARIANTS = {
    'links' => 'Rows that open their entry',
    'read_only' => 'Rows to read only',
  }.freeze
  private_constant :VARIANTS

  # The width of the breakpoint lg, from which the rows form a table
  DESKTOP = { width: 1024, height: 260 }.freeze
  private_constant :DESKTOP

  # @label Phones
  def phones
    phone_frames(frames, size: { width: 390, height: 300 })
  end

  # @label Desktop
  def desktop
    phone_frames(frames, size: DESKTOP)
  end

  # @hidden
  # @display bare true
  # @display ground canvas
  def list(variant: 'links')
    render_with_template(locals: { links: variant == 'links' })
  end

  private

  def frames = VARIANTS.to_h { |variant, label| [label, phone_frame(:list, variant:)] }
end
