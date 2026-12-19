# An entry of a menu, like the menu of a Ui::Dropdown::Component or of the
# top navigation: a link with `href`, else a button that `data` gives its
# action. The menu renders it with `call`, which takes the options of the
# menu: an icon column, a check before the current entry, and classes.
#
# `name` is the text, `short_name` the text of a button that names the
# selected entry. `id` names the entry for `selected` of the dropdown, `key`
# names it for the code that builds the menu, like the sensor of a chart.
# `leading` stands before the name, like the icon of a car. `badge_count` and
# `dot` mark an entry that needs attention. A text as `dot` says what the dot
# means, for a screen reader alone. `separator_before` draws a line above it. An entry with the name "-" is a line alone. `component` is a
# component class that the top navigation renders in place of the entry. A
# `disabled` entry is plain text: the current one shows a choice that is
# fixed, and any other one is dimmed.
class Ui::MenuItem::Component < ViewComponent::Base
  def initialize( # rubocop:disable Metrics/ParameterLists
    name: nil,
    short_name: nil,
    href: nil,
    data: {},
    key: nil,
    id: nil,
    separator_before: false,
    icon: nil,
    icon_only: false,
    text: true,
    current: false,
    badge_count: nil,
    badge_data: nil,
    dot: false,
    leading: nil,
    component: nil,
    disabled: false
  )
    super()
    @name = name
    @short_name = short_name
    @href = href
    @data = data
    @key = key
    @id = id
    @separator_before = separator_before

    @icon_name = icon
    @icon_only = icon_only
    @text = text
    @current = current
    @badge_count = badge_count
    @badge_data = badge_data
    @dot = dot
    @leading = leading
    @component = component
    @disabled = disabled
  end

  def target
    href&.start_with?('http') ? '_blank' : nil
  end

  attr_reader :name,
              :short_name,
              :href,
              :icon_name,
              :icon_only,
              :text,
              :current,
              :data,
              :key,
              :id,
              :separator_before,
              :badge_count,
              :badge_data,
              :dot,
              :leading,
              :component,
              :disabled

  CSS_CLASSES = %w[block w-full].freeze
  private_constant :CSS_CLASSES

  # The look of an entry of a menu on a light ground: a light hover, a focus
  # ring inside the entry, as the panel clips what lies outside, and the
  # current entry in bold (see Ui::Dropdown, Ui::Tabs::Menu and the side panel)
  def self.menu_classes(current) = ['hover:bg-fill focus-ring-inset', ('font-bold' if current)]

  # `with_check: true` puts a check before a current item and the same space
  # before any other, so the names stand in one column
  def call(with_icon: false, with_check: false, css_extra: nil)
    if name == '-'
      separator =
        tag.hr(
          class: 'my-2 hidden lg:block border-line',
        )

      return separator
    end

    if disabled
      render_disabled(with_icon:, with_check:, css_extra:)
    elsif href
      render_link(with_icon:, with_check:, css_extra:)
    else
      render_button(with_icon:, with_check:, css_extra:)
    end
  end

  def render_link(with_icon:, with_check:, css_extra:)
    link_to href,
            target:,
            class: [CSS_CLASSES, css_extra],
            title: (icon_only ? name : nil),
            data: data.merge(icon_only ? { controller: 'tooltip' } : {}),
            'aria-current' => current ? 'page' : nil do
      render_inner(with_icon:, with_check:)
    end
  end

  def render_disabled(with_icon:, with_check:, css_extra:)
    tag.span class: [CSS_CLASSES, css_extra, 'pointer-events-none', ('opacity-40' unless current)],
             role: 'link',
             'aria-disabled': true,
             'aria-current': ('true' if current) do
      render_inner(with_icon:, with_check:)
    end
  end

  def render_button(with_icon:, with_check:, css_extra:)
    tag.button class: [CSS_CLASSES, css_extra],
               title: (icon_only ? name : nil),
               data: data.merge(icon_only ? { controller: 'tooltip' } : {}) do
      render_inner(with_icon:, with_check:)
    end
  end

  def render_inner(with_icon:, with_check:)
    tag.span class: 'flex items-center gap-3' do
      safe_join(
        [
          (render_check if with_check),
          (render_icon if with_icon),
          leading,
          (render_text(with_icon:, with_check:) if text),
          (render_badge if badge_count&.positive?),
          (render_dot if dot),
        ].compact,
      )
    end
  end

  def render_check
    tag.span(class: 'flex w-4 shrink-0 justify-center') do
      icon('check', class: 'text-callout') if current
    end
  end

  def render_icon
    if icon_name
      icon(icon_name, class: 'fa-fw fa-xl')
    else
      tag.span(class: 'w-6 block')
    end
  end

  # A phone writes the name of a link of the navigation in capitals, but not
  # a choice, which has a check
  def render_text(with_icon:, with_check:)
    tag.span(
      name,
      class: [
        'flex-1 text-left',
        ('uppercase lg:normal-case' unless with_check),
        ('font-medium' if with_icon),
        ('lg:hidden' if icon_only),
      ],
    )
  end

  def render_badge
    # The dropdown calls this item outside of a render, so it cannot render
    # Ui::CountBadge::Component, only take its look
    tag.span(
      badge_count,
      class: Ui::CountBadge::Component.classes(:medium),
      data: badge_data,
    )
  end

  def render_dot
    mark = tag.span(class: Ui::Dot::Component.classes(tone: :attention), aria: { hidden: true })
    dot.is_a?(String) ? safe_join([mark, tag.span(", #{dot}", class: 'sr-only')]) : mark
  end
end
