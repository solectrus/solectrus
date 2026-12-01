# @label OriginNote
# @logical_path features/settings
# @display max_width 480px
#
# The note of an entry that an AI agent wrote, until the admin saves it: a
# robot with its text in the color of secondary text. An entry of the admin
# shows nothing.
class OriginNoteComponentPreview < ViewComponent::Preview
  # In a form, as a line of its own above the fields
  # @label Default
  def default
    render OriginNote::Component.new(record: record)
  end

  # In the head of a modal, beside the title
  # @label Beside the title
  def inline
    render_with_template(locals: { record: })
  end

  private

  def record = Price.new(name: 'electricity', starts_at: Date.new(2025, 1, 1), amount_per_kwh: 0.3105, origin: 'mcp')
end
