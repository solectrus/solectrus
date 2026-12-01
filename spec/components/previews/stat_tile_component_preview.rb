# @label StatTile
# @logical_path components/content
#
# A figure with its label, on a card or on a page of figures
class StatTileComponentPreview < ViewComponent::Preview
  # @label Sizes
  # @display max_width 640px
  def sizes
    render_with_template
  end

  # @label In a card
  # @display ground canvas
  # @display max_width 640px
  def in_card
    render_with_template
  end

  # @label Playground
  # @param label
  # @param figure
  # @param size select [small, medium]
  # @display max_width 240px
  def playground(label: 'COP', figure: '3.4', size: 'medium')
    render Ui::StatTile::Component.new(label:, size: size.to_sym).with_content(figure)
  end
end
