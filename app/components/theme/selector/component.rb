# The choice of the color scheme: dark, automatic or light. `cell: true` gives
# the selector the size of a segmented control, for the cell of a grouped list.
class Theme::Selector::Component < ViewComponent::Base
  # The icons of the schemes (Heroicons, outline)
  ICONS = {
    dark: 'M21.752 15.002A9.72 9.72 0 0 1 18 15.75c-5.385 0-9.75-4.365-9.75-9.75 0-1.33.266-2.597.748-3.752A9.753 9.753 0 0 0 3 11.25C3 16.635 7.365 21 12.75 21a9.753 9.753 0 0 0 9.002-5.998Z',
    auto: 'M9 17.25v1.007a3 3 0 0 1-.879 2.122L7.5 21h9l-.621-.621A3 3 0 0 1 15 18.257V17.25m6-12V15a2.25 2.25 0 0 1-2.25 2.25H5.25A2.25 2.25 0 0 1 3 15V5.25m18 0A2.25 2.25 0 0 0 18.75 3H5.25A2.25 2.25 0 0 0 3 5.25m18 0V12a2.25 2.25 0 0 1-2.25 2.25H5.25A2.25 2.25 0 0 1 3 12V5.25',
    light: 'M12 3v2.25m6.364.386-1.591 1.591M21 12h-2.25m-.386 6.364-1.591-1.591M12 18.75V21m-4.773-4.227-1.591 1.591M5.25 12H3m4.227-4.773L5.636 5.636M15.75 12a3.75 3.75 0 1 1-7.5 0 3.75 3.75 0 0 1 7.5 0Z',
  }.freeze
  private_constant :ICONS

  def initialize(cell: false)
    super()
    @cell = cell
  end

  def call
    render Theme::Switch::Component.new(name: 'theme', controller: 'theme--selector--component', cell: @cell) do |switch|
      ICONS.each do |value, path|
        switch.with_option(value:, title: t(".#{value}")) { icon_svg(path) }
      end
    end
  end

  private

  def icon_svg(path)
    tag.svg(
      tag.path('stroke-linecap': 'round', 'stroke-linejoin': 'round', d: path),
      class: @cell ? 'size-5' : 'size-6',
      viewBox: '0 0 24 24',
      fill: 'none',
      'stroke-width': 2,
      stroke: 'currentColor',
      aria: { hidden: true },
    )
  end
end
