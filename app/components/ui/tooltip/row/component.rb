# A tooltip row that shows a color swatch, a label and the value that belongs
# to it. The value comes from the block. In a calculation, the operator
# (like "+") stands in front of the row. An empty operator keeps its room,
# so the swatches of all rows stand in one column.
#
# The swatch takes a class, a CSS variable (`color_var`), or any CSS color
# (`color`), like the color of a car.
#
# A part splits the row above it, like a price tier of the energy from the
# grid. It keeps the room of the swatch empty, so its label stands below the
# label of that row, and the label is quieter.
class Ui::Tooltip::Row::Component < ViewComponent::Base
  def initialize(label:, color_class: nil, color_var: nil, color: nil, operator: nil, part: false)
    super()
    @label = label
    @color_class = color_class
    @color_var = color_var
    @color = color
    @operator = operator
    @part = part
  end

  attr_reader :label, :color_class, :color_var, :operator, :part

  private

  def swatch_style
    return "background: #{@color}" if @color

    "background: var(#{color_var})" if color_var
  end
end
