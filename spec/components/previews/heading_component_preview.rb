# @label Heading
# @logical_path components/content
#
# The title of a page, of a section, or a label above a group
class HeadingComponentPreview < ViewComponent::Preview
  # @label Levels
  # @display max_width 560px
  def levels
    render_with_template
  end

  # @label Playground
  # @param text
  # @param level select [page, section, subsection, label]
  # @display max_width 560px
  def playground(text: 'Charging sessions', level: 'page')
    render Ui::Heading::Component.new(level: level.to_sym).with_content(text)
  end
end
