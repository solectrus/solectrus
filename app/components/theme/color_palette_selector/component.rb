# The choice of the colors of the sensors: standard or contrast. Each option
# shows four colors of its palette. `cell: true` gives the selector the size of
# a segmented control, for the cell of a grouped list.
class Theme::ColorPaletteSelector::Component < ViewComponent::Base
  PALETTES = %w[standard contrast].freeze
  PREVIEWS = %w[battery house wallbox heatpump].freeze
  private_constant :PALETTES, :PREVIEWS

  def initialize(cell: false)
    super()
    @cell = cell
  end

  def call
    render Theme::Switch::Component.new(name: 'colorPalette', controller: 'theme--color-palette-selector--component', cell: @cell) do |switch|
      PALETTES.each do |palette|
        switch.with_option(value: palette, title: t(".#{palette}")) { swatches(palette) }
      end
    end
  end

  private

  def swatches(palette)
    tag.span(class: ['grid grid-cols-2', @cell ? 'gap-0.5' : 'gap-1'], aria: { hidden: true }) do
      safe_join(
        PREVIEWS.map do |sensor|
          tag.span(class: ['rounded-sm', @cell ? 'w-3.5 h-2' : 'w-5 h-3'], style: "background-color: var(--palette-#{palette}-preview-#{sensor})")
        end,
      )
    end
  end
end
