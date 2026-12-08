# @label Badge
# @logical_path components/content
#
# A category in its hue, like the category of a payment
class BadgeComponentPreview < ViewComponent::Preview
  # @label All hues
  def hues
    render_with_template(locals: { hues: %i[indigo lime green teal emerald red orange amber gray] })
  end

  # With the x that removes it from a filter
  def removable
    render Ui::Badge::Component.new(color: :indigo, remove_path: '#').with_content('Investment')
  end

  # @label Playground
  # @param text
  # @param color select [indigo, lime, green, teal, emerald, red, orange, amber, gray]
  # @param removable toggle
  # @display max_width 320px
  def playground(text: 'Investment', color: 'indigo', removable: false)
    render Ui::Badge::Component.new(color: color.to_sym, remove_path: ('#' if removable)).with_content(text)
  end
end
