# @label ColorPaletteSelector
# @logical_path frame
#
# The choice of the color palette: standard or contrast, each shown by four
# swatches of its colors
class ThemeColorPaletteSelectorComponentPreview < ViewComponent::Preview
  # Below the menu of the side panel on the desktop
  # @label Default
  # @display max_width 640px
  def default
    render Theme::ColorPaletteSelector::Component.new
  end

  # In a cell of the page More on a phone, in the size of a segmented control
  # @label In a cell
  # @display ground canvas
  # @display max_width 480px
  def cell
    render_with_template
  end
end
