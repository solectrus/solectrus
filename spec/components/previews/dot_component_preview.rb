# @label Dot
# @logical_path components/content
#
# A small round mark: amber when something waits for the user, red when
# something is new, in the color of a link for an entry not read yet. On the
# colored bar a ring cuts it free from the icon.
class DotComponentPreview < ViewComponent::Preview
  def default
    render_with_template
  end
end
